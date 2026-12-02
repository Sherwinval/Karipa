import { generateOsrmCandidateRoutes } from './osrmService.js';
import { preferredAccuracyKm, selectAccurateRoutes } from './routeAccuracy.js';
import { getRoutingConfig } from '../config/routing.js';
import { generateOrsCandidateRoutes } from './openRouteService.js';
import { RoutingServiceError } from './routingErrors.js';
import { checkRoutingRateLimit, recordRoutingRateLimit } from './routingRateLimit.js';
import { haversineDistanceKm, isValidGeometry, geometryDistanceKm, geometryFingerprint } from './routingGeometry.js';
import { withinDeadline } from './deadline.js';
import { isGroqEnabled, suggestCandidateAdjustments } from './groqService.js';

export interface StartLocation {
  latitude: number;
  longitude: number;
}

export interface RoutePreferences {
  avoidMajorRoads?: boolean;
  preferSidewalks?: boolean;
  preferLoop?: boolean;
  preferCyclingInfrastructure?: boolean;
  avoidHills?: boolean;
}

export interface CandidateRoute {
  id: string;
  name: string;
  activityType: string;
  provider?: 'ors' | 'valhalla' | 'osrm';
  generationNote?: string;
  distanceKm: number;
  distanceMeters: number;
  durationSeconds: number;
  geometry: {
    type: 'LineString';
    coordinates: [number, number][]; // [lon, lat]
  };
  features: {
    distanceDeltaKm: number;
    backtrackingRatio?: number;
    calibrated?: boolean;
    distanceMethod?: 'provider' | 'trimmed_geometry';
    durationEstimated?: boolean;
    isLoop: boolean;
    sidewalkRatio?: number;
    majorRoadRatio?: number;
    cyclingLaneRatio?: number;
    roadTypes: string[];
    elevationGainM?: number;
  };
}

const CANDIDATE_SCALES = [0.85, 1, 1.15];
const APPROVED_ADJUSTMENT_SCALES = new Set([0.5, 0.75, 0.9, 1.1, 1.25, 1.5]);
const VALHALLA_CONCURRENCY = 3;
const VALHALLA_REQUEST_TIMEOUT_MS = 6000;
const MAX_REQUESTS_PER_PASS = 24;
const MAX_SUMMARY_GEOMETRY_DRIFT_RATIO = 0.15;

export interface CandidateGenerationOptions {
  additionalScales?: number[];
  onlyAdditionalScales?: boolean;
  deadlineAt?: number;
  relaxedPass?: boolean;
  bearings?: number[];
  passId?: string;
  generationNote?: string;
  networkWaypoints?: [number, number][];
}

export { RoutingServiceError } from './routingErrors.js';

export function getMaximumDistanceDeviationKm(targetDistanceKm = 0, relaxed = false): number {
  const configuredValue = process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM?.trim();
  if (!configuredValue) {
    return relaxed ? Math.max(1.5, targetDistanceKm * 0.30) : preferredAccuracyKm(targetDistanceKm || 7.5);
  }

  const maximumDeviationKm = Number(configuredValue);
  if (!Number.isFinite(maximumDeviationKm) || maximumDeviationKm <= 0) {
    throw new Error('ROUTE_MAX_DISTANCE_DEVIATION_KM must be a positive number');
  }
  return relaxed ? maximumDeviationKm : Math.min(maximumDeviationKm, preferredAccuracyKm(targetDistanceKm || 7.5));
}

/**
 * Treat the routing engine's distance as authoritative; never qualify a route
 * from its requested waypoints or its rounded display distance.
 */
export function validateAndDeduplicateCandidateRoutes(
  routes: CandidateRoute[],
  targetDistanceKm: number,
  options: { enforceDistanceTolerance?: boolean } = {},
): CandidateRoute[] {
  if (!Number.isFinite(targetDistanceKm) || targetDistanceKm <= 0) return [];

  const maximumDistanceDeviationKm = getMaximumDistanceDeviationKm(targetDistanceKm);
  const seenGeometries = new Set<string>();
  const seenIds = new Set<string>();
  const validRoutes: CandidateRoute[] = [];

  for (const route of routes) {
    if (
      !route ||
      typeof route !== 'object' ||
      typeof route.id !== 'string' ||
      !/^[A-Za-z0-9_-]{1,100}$/.test(route.id) ||
      seenIds.has(route.id)
    ) continue;
    const distanceMeters = route.distanceMeters;
    if (
      !Number.isFinite(distanceMeters) ||
      distanceMeters <= 0 ||
      !route.geometry ||
      route.geometry.type !== 'LineString' ||
      !isValidGeometry(route.geometry.coordinates)
    ) {
      continue;
    }

    const distanceKm = distanceMeters / 1000;
    const distanceDeltaKm = Math.abs(distanceKm - targetDistanceKm);
    if (
      options.enforceDistanceTolerance === true &&
      maximumDistanceDeviationKm !== undefined &&
      distanceDeltaKm > maximumDistanceDeviationKm + 1e-9
    ) continue;

    const fingerprint = geometryFingerprint(route.geometry.coordinates);
    if (seenGeometries.has(fingerprint)) continue;
    seenGeometries.add(fingerprint);
    seenIds.add(route.id);
    const features = route.features ?? {} as CandidateRoute['features'];

    validRoutes.push({
      ...route,
      distanceKm,
      features: {
        ...features,
        distanceDeltaKm,
        isLoop: Boolean(features.isLoop),
        roadTypes: Array.isArray(features.roadTypes) ? features.roadTypes : [],
        sidewalkRatio: typeof features.sidewalkRatio === 'number' && Number.isFinite(features.sidewalkRatio)
          ? features.sidewalkRatio
          : undefined,
        majorRoadRatio: typeof features.majorRoadRatio === 'number' && Number.isFinite(features.majorRoadRatio)
          ? features.majorRoadRatio
          : undefined,
        cyclingLaneRatio: typeof features.cyclingLaneRatio === 'number' && Number.isFinite(features.cyclingLaneRatio)
          ? features.cyclingLaneRatio
          : undefined,
        elevationGainM: typeof features.elevationGainM === 'number' && Number.isFinite(features.elevationGainM)
          ? features.elevationGainM
          : undefined,
      },
    });
  }

  return validRoutes;
}

/**
 * Calculates a destination coordinate given start point, distance (km), and bearing (degrees).
 */
function destinationPoint(lat: number, lon: number, distanceKm: number, bearingDeg: number): [number, number] {
  const R = 6371; // Earth radius in km
  const rad = Math.PI / 180;
  const lat1 = lat * rad;
  const lon1 = lon * rad;
  const brng = bearingDeg * rad;

  const lat2 = Math.asin(
    Math.sin(lat1) * Math.cos(distanceKm / R) +
    Math.cos(lat1) * Math.sin(distanceKm / R) * Math.cos(brng)
  );

  const lon2 = lon1 + Math.atan2(
    Math.sin(brng) * Math.sin(distanceKm / R) * Math.cos(lat1),
    Math.cos(distanceKm / R) - Math.sin(lat1) * Math.sin(lat2)
  );

  return [lat2 / rad, lon2 / rad];
}

// ── Valhalla integration ────────────────────────────────────────────────────

/**
 * Maps Karipa activity types to Valhalla costing models.
 * Pedestrian costing is used for walking, jogging, and running.
 * Bicycle costing is used for cycling.
 */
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
}

function toValhallaLocation(
  [latitude, longitude]: [number, number],
  type: 'break' | 'through' = 'break',
): ValhallaLocation {
  return { lat: latitude, lon: longitude, type, radius: 150 };
}

interface ValhallaResponse {
  trip?: {
    legs?: Array<{
      shape?: string;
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

async function callValhalla(
  activity: string,
  coordinates: [number, number][], // [lat, lon] pairs
  preferences: RoutePreferences,
  timeoutMs: number,
): Promise<{ distanceMeters: number; durationSeconds: number; coordinates: [number, number][] } | null> {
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

  const costingOptions: Record<string, number> = {};
  if (preferences.avoidHills) costingOptions.use_hills = 0.2;
  if (costing === 'pedestrian' && preferences.preferSidewalks) {
    costingOptions.sidewalk_factor = 0.5;
  }
  if (costing === 'bicycle' && preferences.avoidMajorRoads) {
    costingOptions.use_roads = 0.2;
  }
  if (costing === 'bicycle' && preferences.preferCyclingInfrastructure) {
    costingOptions.use_roads = Math.min(costingOptions.use_roads ?? 1, 0.3);
    costingOptions.use_trails = 0.7;
  }

  const requestBody = {
    locations,
    costing,
    ...(Object.keys(costingOptions).length > 0 && {
      costing_options: { [costing]: costingOptions },
    }),
    units: 'kilometers',
    directions_type: 'none', // Only need shape and summary, not turn-by-turn
  };

  let response: Response;
  try {
    response = await fetch(`${baseUrl}/route`, {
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

  // Combine decoded shape from all legs (handles multi-leg responses)
  let allCoordinates: [number, number][] = [];
  for (const leg of trip.legs) {
    if (!leg.shape) continue;
    const legCoords = decodeValhallaPolyline(leg.shape);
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
    haversineDistanceKm([start[1], start[0]], allCoordinates[0]) > 0.5 ||
    haversineDistanceKm([start[1], start[0]], allCoordinates[allCoordinates.length - 1]) > 0.5
  ) {
    throw new RoutingServiceError(
      'Valhalla could not snap both route endpoints near the requested start location.',
      422,
      'ENDPOINT_SNAP_FAILED',
    );
  }

  return {
    distanceMeters: Math.round(distanceKm * 1000),
    durationSeconds: Math.round(durationSeconds),
    coordinates: allCoordinates,
  };
}

function isProviderUnavailable(error: unknown): boolean {
  return error instanceof RoutingServiceError && (
    ['TIMEOUT', 'NETWORK_ERROR', 'MISSING_CONFIGURATION'].includes(error.providerStatus ?? '') ||
    error.statusCode === 429 || error.statusCode === 503
  );
}

async function generateCandidatePass(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  startLocation: StartLocation,
  options: CandidateGenerationOptions = {},
): Promise<CandidateRoute[]> {
  const deadlineAt = Math.min(options.deadlineAt ?? Infinity, Date.now() + VALHALLA_REQUEST_TIMEOUT_MS);
  if (deadlineAt <= Date.now()) return [];
  const startedAt = Date.now();
  const start: [number, number] = [startLocation.latitude, startLocation.longitude];
  const additionalScales = [...new Set(
    (options.additionalScales ?? [])
      .filter((scale) => APPROVED_ADJUSTMENT_SCALES.has(scale)),
  )].slice(0, 6);
  const constructionScales = options.onlyAdditionalScales
    ? additionalScales
    : [...CANDIDATE_SCALES, ...additionalScales];
  const candidateConfigs = options.networkWaypoints
    ? options.networkWaypoints.map((point) => ({
      name: 'Valhalla Generated out-and-back alternative',
      coords: [start, point, start], isLoop: false,
    }))
    : constructionScales.flatMap((scale) => {
      const constructionDistanceKm = targetDistanceKm * scale;
      const loopRadiusKm = Math.max(0.1, constructionDistanceKm / 3.5);
      const outAndBackRadiusKm = Math.max(0.15, (constructionDistanceKm / 2) * 0.9);
      return (options.bearings ?? [0, 90, 180, 270]).flatMap((bearing) => {
        const loopPoints = [-45, 0, 45].map((offset) =>
          destinationPoint(...start, loopRadiusKm, bearing + offset));
        const outAndBackPoint = destinationPoint(...start, outAndBackRadiusKm, bearing);
        const shapes = [
          { name: 'loop', coords: [start, ...loopPoints, start], isLoop: true },
          ...(!preferences.preferLoop ? [{ name: 'out-and-back', coords: [start, outAndBackPoint, start], isLoop: false }] : []),
        ];
        return shapes.map((candidate) => ({ ...candidate,
          name: `Valhalla Generated ${candidate.name} (${scale}x, ${bearing} degrees)`,
        }));
      });
    });

  type Config = typeof candidateConfigs[number];
  type ProviderRoute = Awaited<ReturnType<typeof callValhalla>>;
  const successfulResults: { config: Config; route: ProviderRoute }[] = [];
  const failures: PromiseRejectedResult[] = [];
  for (let offset = 0; offset < Math.min(candidateConfigs.length, MAX_REQUESTS_PER_PASS); offset += VALHALLA_CONCURRENCY) {
    const remainingMs = deadlineAt - Date.now();
    if (remainingMs <= 0) break;
    const batch = candidateConfigs.slice(offset, offset + VALHALLA_CONCURRENCY);
    const results = await Promise.allSettled(batch.map(async (config) => ({
      config,
      route: await withinDeadline(callValhalla(activity, config.coords, preferences, remainingMs), remainingMs)
        .catch((error) => {
          if (error instanceof Error && error.name === 'TimeoutError') {
            throw new RoutingServiceError('The routing server is taking too long to respond. Please try again shortly.', 504, 'TIMEOUT');
          }
          throw error;
        }),
    })));
    for (const result of results) {
      if (result.status === 'fulfilled' && result.value.route) successfulResults.push(result.value);
      else if (result.status === 'rejected') failures.push(result);
    }
    const geometries = new Set(successfulResults.flatMap(({ route }) =>
      route ? [geometryFingerprint(route.coordinates)] : []));
    // Stop once there are enough options. Do not queue every compass/scale
    // combination on a shared public server while the user waits.
    if (geometries.size >= 3) break;
    if (successfulResults.length === 0 && results.every((result) =>
      result.status === 'rejected' && isProviderUnavailable(result.reason))) break;
  }
  if (successfulResults.length > 0 && failures.length > 0) {
    console.warn(`Valhalla returned ${successfulResults.length} candidates; ${failures.length} candidate requests failed.`);
  }

  const candidates: CandidateRoute[] = [];
  for (const { config, route } of successfulResults) {
    if (route && route.coordinates.length >= 2) {
      const distanceMeters = route.distanceMeters;
      const distanceKm = distanceMeters / 1000;
      const durationSeconds = Math.round(route.durationSeconds);

      candidates.push({
        id: `${options.passId ?? "primary"}-${candidates.length + 1}`,
        generationNote: options.generationNote,
        name: config.name,
        activityType: activity,
        provider: 'valhalla',
        distanceKm,
        distanceMeters,
        durationSeconds,
        geometry: {
          type: 'LineString',
          coordinates: route.coordinates,
        },
        features: {
          distanceDeltaKm: Number(Math.abs(distanceKm - targetDistanceKm).toFixed(2)),
          isLoop: config.isLoop,
          roadTypes: [],
        },
      });
    }
  }

  const validated = validateAndDeduplicateCandidateRoutes(candidates, targetDistanceKm, {
    enforceDistanceTolerance: false,
  });
  console.info(JSON.stringify({ event: 'valhalla_candidates', pass: options.relaxedPass ? 'relaxed' : 'primary', durationMs: Date.now() - startedAt, successful: validated.length, failed: failures.length }));
  if (validated.length === 0 && failures.length > 0) throw failures[0].reason;
  return validated;
}

/** Progressively broaden construction and preferences, retaining every usable geometry. */
async function generateValhallaCandidateRoutes(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  startLocation: StartLocation,
  options: CandidateGenerationOptions = {},
): Promise<CandidateRoute[]> {
  const deadlineAt = options.deadlineAt ?? Date.now() + 12000;
  let pool: CandidateRoute[] = [];
  let lastError: unknown;
  const run = async (prefs: RoutePreferences, pass: CandidateGenerationOptions) => {
    if (Date.now() >= deadlineAt) return;
    try {
      const candidates = await generateCandidatePass(activity, targetDistanceKm, prefs, startLocation,
        { ...options, ...pass, deadlineAt });
      pool = validateAndDeduplicateCandidateRoutes([...pool, ...candidates], targetDistanceKm);
    } catch (error) {
      lastError = error;
      // Changing waypoints or preferences cannot repair an unreachable server.
      if (pool.length === 0 && isProviderUnavailable(error)) throw error;
    }
  };
  await run(preferences, { passId: 'primary' });
  if (pool.length < 3) {
    let scales = [0.75, 0.9, 1.1, 1.25];
    let adjustmentNote: string | undefined;
    if (isGroqEnabled() && deadlineAt - Date.now() > 1500) {
      try {
        const adjustment = await withinDeadline(suggestCandidateAdjustments(activity, targetDistanceKm,
          getMaximumDistanceDeviationKm(targetDistanceKm), pool.map((route) => route.distanceKm)), 1200);
        scales = [...new Set([...scales, ...adjustment.additionalScales])];
        adjustmentNote = `Construction scales adjusted using measured distances. ${adjustment.explanation}`;
      } catch { /* Routing proceeds with bounded deterministic scales. */ }
    }
    await run(preferences, { passId: 'adjusted', onlyAdditionalScales: true,
      additionalScales: scales, bearings: [45, 135, 225, 315], generationNote: adjustmentNote });
  }
  const relaxed = { ...preferences, preferSidewalks: false, avoidMajorRoads: false };
  if (pool.length < 3) {
    await run(relaxed, { passId: 'softened', relaxedPass: true,
      additionalScales: [0.75, 1.25], bearings: [22.5, 112.5, 202.5, 292.5],
      generationNote: 'Sidewalk and major-road preferences were relaxed to offer more route options.' });
  }
  if (pool.length < 3) {
    await run({ ...relaxed, preferLoop: false }, { passId: 'alternatives', relaxedPass: true,
      onlyAdditionalScales: true, additionalScales: [0.5, 0.75, 0.9, 1.1, 1.25, 1.5],
      bearings: [0, 45, 90, 135, 180, 225, 270, 315],
      generationNote: preferences.preferLoop
        ? 'Loop constraint relaxed to offer an alternative; sidewalk and major-road preferences could not be guaranteed.'
        : 'Sidewalk and major-road preferences were relaxed to offer more route options.' });
  }
  if (pool.length > 0 && pool.length < 3) {
    // Compass waypoints may fall outside a narrow mapped corridor. Seed the
    // final attempt from a known route; Valhalla still calculates every path.
    const source = [...pool].sort((a, b) => a.features.distanceDeltaKm - b.features.distanceDeltaKm)[0];
    const coordinates = source.geometry.coordinates;
    const total = geometryDistanceKm(coordinates);
    const networkWaypoints = [0.08, 0.15, 0.23, 0.30, 0.40].map((fraction): [number, number] => {
      let remaining = total * fraction;
      for (let index = 1; index < coordinates.length; index++) {
        const previous = coordinates[index - 1];
        const current = coordinates[index];
        const segment = haversineDistanceKm(previous, current);
        if (remaining <= segment) {
          const ratio = remaining / segment;
          return [previous[1] + (current[1] - previous[1]) * ratio,
            previous[0] + (current[0] - previous[0]) * ratio];
        }
        remaining -= segment;
      }
      return [coordinates[1][1], coordinates[1][0]];
    });
    await run({ ...relaxed, preferLoop: false }, { passId: 'network', relaxedPass: true,
      networkWaypoints,
      generationNote: 'Distance and route preferences were relaxed to offer an out-and-back option on the available road network.' });
  }
  if (pool.length === 0) {
    if (lastError) throw lastError;
    throw new RoutingServiceError('No routable geometry is available near this starting point.', 404, 'ROUTE_NOT_FOUND');
  }
  const primaryTolerance = getMaximumDistanceDeviationKm(targetDistanceKm);
  const fallbackTolerance = getMaximumDistanceDeviationKm(targetDistanceKm, true);
  return pool.map((route) => ({
    ...route,
    generationNote: [route.generationNote,
      route.features.distanceDeltaKm > primaryTolerance
        ? route.features.distanceDeltaKm <= fallbackTolerance
          ? 'Distance range widened to include this available option.'
          : 'This route is farther from your target; it is included as an available alternative.'
        : undefined,
    ].filter(Boolean).join(' ') || undefined,
  }));
}


/** ORS is preferred when configured; retain partial results if fallback fails. */
export async function generateCandidateRoutes(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  startLocation: StartLocation,
  options: CandidateGenerationOptions = {},
): Promise<CandidateRoute[]> {
  const config = getRoutingConfig();
  const deadlineAt = options.deadlineAt ?? Date.now() + 12000;
  if (config.provider === 'osrm') {
    return generateOsrmCandidateRoutes(activity, targetDistanceKm, preferences, startLocation, { deadlineAt });
  }
  if (config.provider === 'valhalla') {
    return selectAccurateRoutes(await generateValhallaCandidateRoutes(activity, targetDistanceKm, preferences, startLocation, { ...options, deadlineAt }), targetDistanceKm);
  }
  let primary: CandidateRoute[] = [];
  let primaryError: unknown;
  try {
    primary = await generateOrsCandidateRoutes(activity, targetDistanceKm, preferences, startLocation,
      { deadlineAt: Math.min(deadlineAt, Date.now() + 6500) });
  } catch (error) { primaryError = error; }
  if (primary.filter((route) => route.features.distanceDeltaKm <= preferredAccuracyKm(targetDistanceKm) + 1e-9).length >= 3) return selectAccurateRoutes(primary, targetDistanceKm);
  if (config.valhallaBaseUrl && Date.now() < deadlineAt) {
    console.warn(JSON.stringify({ event: 'routing_provider_fallback', from: 'ors', to: 'valhalla',
      primaryCandidates: primary.length,
      reason: primaryError instanceof RoutingServiceError ? primaryError.providerStatus : 'INSUFFICIENT_CANDIDATES' }));
    try {
      const fallback = await generateValhallaCandidateRoutes(activity, targetDistanceKm, preferences, startLocation,
        { ...options, deadlineAt });
      const combined = validateAndDeduplicateCandidateRoutes([...primary, ...fallback.map((route) => ({
        ...route, generationNote: ['Used the backup routing provider.', route.generationNote].filter(Boolean).join(' '),
      }))], targetDistanceKm);
      return selectAccurateRoutes(combined, targetDistanceKm);
    } catch (error) {
      if (primary.length === 0) throw error;
    }
  }
  if (primary.length > 0) return selectAccurateRoutes(primary, targetDistanceKm);
  if (primaryError) throw primaryError;
  throw new RoutingServiceError('No routable geometry is available near this starting point.', 404, 'ROUTE_NOT_FOUND', 'ors');
}
