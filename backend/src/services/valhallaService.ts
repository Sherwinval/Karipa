import type { RoutePreferences } from './routingService.js';
import { RoutingServiceError } from './routingErrors.js';
import { checkRoutingRateLimit, recordRoutingRateLimit } from './routingRateLimit.js';
import { haversineDistanceKm, isValidGeometry, geometryDistanceKm } from './routingGeometry.js';
import { assertSafeRoadMetadata } from './routeSafety.js';
import { assessRouteAccess, rejectAccess, type AccessInterval, type RouteAccess } from './routeAccess.js';
import { readValhallaAccess } from './valhallaAccess.js';
const MAX_SUMMARY_GEOMETRY_DRIFT_RATIO = 0.15;

function valhallaCosting(activity: string): 'pedestrian' | 'bicycle' {
  return activity.toLowerCase() === 'cycling' ? 'bicycle' : 'pedestrian';
}

/**
 * Decodes a Valhalla encoded polyline (precision 6) into GeoJSON [lon, lat] coordinates.
 * Valhalla uses the standard Google polyline algorithm with 10^6 precision.
 */
function decodeValhallaPolyline(encoded: string): [number, number][] {
  const coordinates: [number, number][] = [];
  let index = 0;
  let latitude = 0;
  let longitude = 0;

  while (index < encoded.length) {
    const deltas: number[] = [];
    for (let axis = 0; axis < 2; axis++) {
      let result = 0;
      let shift = 0;
      let byte: number;
      do {
        if (index >= encoded.length || shift > 30) {
          throw new Error('Valhalla returned malformed route geometry');
        }
        byte = encoded.charCodeAt(index++) - 63;
        if (byte < 0 || byte > 0x3f) {
          throw new Error('Valhalla returned malformed route geometry');
        }
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      deltas.push((result & 1) ? ~(result >> 1) : result >> 1);
    }
    latitude += deltas[0];
    longitude += deltas[1];
    // Output as [lon, lat] for GeoJSON format
    coordinates.push([longitude / 1e6, latitude / 1e6]);
  }
  return coordinates;
}

interface ValhallaLocation {
  lat: number;
  lon: number;
  type: 'break' | 'through';
  radius: number;
  search_cutoff: number;
  search_filter: { max_road_class: 'trunk'; exclude_toll: true; exclude_ramp: true };
}

function toValhallaLocation(
  [latitude, longitude]: [number, number],
  type: 'break' | 'through' = 'break',
): ValhallaLocation {
  return { lat: latitude, lon: longitude, type, radius: 45, search_cutoff: 45,
    search_filter: { max_road_class: 'trunk', exclude_toll: true, exclude_ramp: true } };
}

interface ValhallaResponse {
  trip?: {
    legs?: Array<{
      shape?: string;
      maneuvers?: unknown[];
      summary?: {
        length?: number;
        time?: number;
      };
    }>;
    summary?: {
      length?: number;
      time?: number;
    };
    status?: number;
    status_message?: string;
  };
  error_code?: number;
  error?: string;
}

export async function callValhalla(
  activity: string,
  coordinates: [number, number][], // [lat, lon] pairs
  preferences: RoutePreferences,
  timeoutMs: number,
  includeAccessFallback = false,
): Promise<{ distanceMeters: number; durationSeconds: number; coordinates: [number, number][]; access: RouteAccess } | null> {
  const baseUrl = process.env.VALHALLA_BASE_URL?.trim();
  if (!baseUrl) {
    throw new RoutingServiceError(
      'Valhalla routing service is not configured. Add VALHALLA_BASE_URL to the backend environment.',
      503,
      'MISSING_CONFIGURATION',
    );
  }

  checkRoutingRateLimit('valhalla', baseUrl);
  const costing = valhallaCosting(activity);

  // First and last locations are "break" (stop/leg boundary);
  // intermediate locations are "through" (pass-through waypoints).
  const locations = coordinates.map((coord, index) => {
    const isEndpoint = index === 0 || index === coordinates.length - 1;
    return toValhallaLocation(coord, isEndpoint ? 'break' : 'through');
  });

  const costingOptions: Record<string, number> = { use_highways: 0, use_tolls: 0,
    destination_only_penalty: 2800, alley_factor: 0.4, alley_penalty: 30, use_living_streets: 0.4 };
  if (preferences.avoidHills) costingOptions.use_hills = 0.2;
  if (costing === 'pedestrian' && preferences.preferSidewalks) {
    costingOptions.sidewalk_factor = 0.5;
  }
  if (costing === 'bicycle' && preferences.avoidMajorRoads) {
    costingOptions.use_roads = 0.2;
  }
  if (costing === 'bicycle' && preferences.preferCyclingInfrastructure) {
    costingOptions.use_roads = Math.min(costingOptions.use_roads ?? 1, 0.3);
  }

  const requestBody = {
    locations,
    costing,
    costing_options: { [costing]: costingOptions },
    units: 'kilometers',
    directions_type: 'maneuvers', // Highway/toll flags must be available for safety validation.
  };

  let response: Response;
  try {
    response = await fetch(`${baseUrl.replace(/\/+$/, '')}/route`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(requestBody),
      signal: AbortSignal.timeout(Math.max(1, timeoutMs)),
    });
  } catch (error) {
    if (
      error instanceof Error &&
      (error.name === 'AbortError' || error.name === 'TimeoutError')
    ) {
      throw new RoutingServiceError(
        'The routing server is taking too long to respond. Please try again shortly.',
        504,
        'TIMEOUT',
      );
    }
    throw new RoutingServiceError(
      'Could not connect to Valhalla routing service.',
      503,
      'NETWORK_ERROR',
    );
  }

  if (response.status === 429) {
    recordRoutingRateLimit('valhalla', baseUrl, response.headers.get('retry-after'));
    throw new RoutingServiceError('The routing provider is busy. Please try again shortly.', 429, 'RATE_LIMITED', 'valhalla');
  }

  let rawPayload: unknown;
  try {
    rawPayload = await response.json();
  } catch {
    throw new RoutingServiceError(
      'Valhalla returned an unreadable response.',
      502,
      'INVALID_RESPONSE',
    );
  }
  if (!rawPayload || typeof rawPayload !== 'object') {
    throw new RoutingServiceError(
      'Valhalla returned an invalid response.',
      502,
      'INVALID_RESPONSE',
    );
  }
  const payload = rawPayload as ValhallaResponse;

  if (!response.ok) {
    const errorCode = payload.error_code;
    const errorMessage = payload.error ?? 'Unknown routing error';

    // Error codes 170/171: No path could be found for the input
    if (errorCode === 170 || errorCode === 171 || errorCode === 442) {
      const activityLabel = costing === 'bicycle' ? 'cycling' : 'walking';
      throw new RoutingServiceError(
        `No ${activityLabel} route is available for this area.`,
        404,
        'ROUTE_NOT_FOUND',
      );
    }

    // Error code 154: Path distance exceeds max limit
    if (errorCode === 154) {
      throw new RoutingServiceError(
        'The requested route distance exceeds the routing service limit. Try a shorter distance.',
        400,
        'DISTANCE_EXCEEDED',
      );
    }

    throw new RoutingServiceError(
      `Valhalla routing service error: ${errorMessage}`,
      response.status >= 400 && response.status < 600 ? response.status : 502,
      `VALHALLA_${errorCode ?? 'ERROR'}`,
    );
  }

  const trip = payload.trip;
  assertSafeRoadMetadata(trip, 'valhalla');
  if (
    !trip?.legs ||
    trip.legs.length === 0 ||
    trip.legs.some((leg) => !leg || typeof leg !== 'object' ||
      (leg.shape !== undefined && typeof leg.shape !== 'string'))
  ) {
    throw new RoutingServiceError(
      'Valhalla returned no route geometry for this request.',
      502,
      'INVALID_RESPONSE',
    );
  }

  if (trip.legs.some(leg => !Array.isArray(leg.maneuvers) || leg.maneuvers.length === 0)) {
    throw new RoutingServiceError('Valhalla did not provide road safety maneuvers.', 502, 'INVALID_SAFETY_METADATA', 'valhalla');
  }

  // Combine decoded shape from all legs (handles multi-leg responses)
  let allCoordinates: [number, number][] = [];
  const intervals: AccessInterval[] = [];
  for (const leg of trip.legs) {
    if (!leg.shape) {
      throw new RoutingServiceError('Valhalla returned a leg without geometry.', 502, 'INVALID_GEOMETRY', 'valhalla');
    }
    const legCoords = decodeValhallaPolyline(leg.shape);
    intervals.push(...readValhallaAccess(leg, activity, Math.max(0, allCoordinates.length - 1), legCoords.length - 1));
    if (allCoordinates.length > 0 && legCoords.length > 0) {
      if (haversineDistanceKm(allCoordinates[allCoordinates.length - 1], legCoords[0]) > 0.02) {
        throw new RoutingServiceError('Valhalla returned disconnected route legs.', 502, 'INVALID_GEOMETRY');
      }
      // Skip the shared junction after checking leg continuity.
      allCoordinates = allCoordinates.concat(legCoords.slice(1));
    } else {
      allCoordinates = allCoordinates.concat(legCoords);
    }
  }

  const distanceKm = trip.summary?.length;
  const durationSeconds = trip.summary?.time;

  if (!Number.isFinite(distanceKm) || !distanceKm || distanceKm <= 0) {
    throw new RoutingServiceError(
      'Valhalla returned an invalid route distance.',
      502,
      'INVALID_RESPONSE',
    );
  }
  if (!Number.isFinite(durationSeconds) || !durationSeconds || durationSeconds <= 0) {
    throw new RoutingServiceError(
      'Valhalla returned an invalid route duration.',
      502,
      'INVALID_RESPONSE',
    );
  }
  if (!isValidGeometry(allCoordinates)) {
    throw new RoutingServiceError(
      'Valhalla returned invalid or discontinuous route geometry.',
      502,
      'INVALID_GEOMETRY',
    );
  }
  const shapeDistanceKm = geometryDistanceKm(allCoordinates);
  const distanceDriftRatio = Math.abs(shapeDistanceKm - distanceKm) / distanceKm;
  if (distanceDriftRatio > MAX_SUMMARY_GEOMETRY_DRIFT_RATIO) {
    throw new RoutingServiceError(
      'Valhalla route geometry does not match its reported distance closely enough to be considered factual.',
      502,
      'DISTANCE_GEOMETRY_MISMATCH',
    );
  }
  const start = coordinates[0];
  if (
    haversineDistanceKm([start[1], start[0]], allCoordinates[0]) > 0.045 ||
    haversineDistanceKm([start[1], start[0]], allCoordinates[allCoordinates.length - 1]) > 0.045
  ) {
    throw new RoutingServiceError(
      'Valhalla could not snap both route endpoints near the requested start location.',
      422,
      'ENDPOINT_SNAP_FAILED',
    );
  }

  const access = assessRouteAccess(allCoordinates, intervals, 'valhalla');
  if (access.externalKm && !includeAccessFallback) rejectAccess('valhalla');
  return {
    distanceMeters: Math.round(distanceKm * 1000),
    durationSeconds: Math.round(durationSeconds),
    coordinates: allCoordinates,
    access,
  };
}

