import { backtrackingRatio, calibrationAccuracyKm, preferredAccuracyKm, selectAccurateRoutes } from './routeAccuracy.js';
import { getRoutingConfig } from '../config/routing.js';
import { withinDeadline } from './deadline.js';
import { RoutingServiceError } from './routingErrors.js';
import { checkRoutingRateLimit, recordRoutingRateLimit } from './routingRateLimit.js';
import { geometryDistanceKm, geometryFingerprint, haversineDistanceKm, isValidGeometry } from './routingGeometry.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';

type Coordinate = [number, number]; // [longitude, latitude]
type Profile = 'foot-walking' | 'cycling-regular';
interface OrsOptions {
  round_trip?: { length: number; points: number; seed: number };
  avoid_features?: string[];
  profile_params?: { weightings: { steepness_difficulty: number } };
}
export interface OrsDirectionsRequest {
  coordinates: Coordinate[];
  instructions: false;
  units: 'm';
  options: OrsOptions;
}

export function orsProfile(activity: string): Profile {
  return activity.toLowerCase() === 'cycling' ? 'cycling-regular' : 'foot-walking';
}

export function buildOrsDirectionsRequest(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  start: StartLocation,
  seed: number,
  destination?: Coordinate,
): OrsDirectionsRequest {
  const origin: Coordinate = [start.longitude, start.latitude];
  const options: OrsOptions = {};
  if (preferences.preferLoop && !destination) {
    options.round_trip = { length: Math.round(targetDistanceKm * 1000), points: 3, seed };
  }
  // ORS highways avoidance is driving-only. "hills" is not a supported
  // avoid_features value; steps and novice cycling gradients are supported.
  if (preferences.avoidHills) {
    options.avoid_features = ['steps'];
    if (orsProfile(activity) === 'cycling-regular') {
      options.profile_params = { weightings: { steepness_difficulty: 0 } };
    }
  }
  return {
    coordinates: destination ? [origin, destination, origin] : [origin],
    instructions: false,
    units: 'm',
    options,
  };
}

function directionalPoint(start: StartLocation, radiusKm: number, bearing: number): Coordinate {
  const radians = Math.PI / 180;
  const lat = start.latitude * radians;
  const lon = start.longitude * radians;
  const angle = bearing * radians;
  const distance = radiusKm / 6371;
  const destinationLat = Math.asin(Math.sin(lat) * Math.cos(distance) + Math.cos(lat) * Math.sin(distance) * Math.cos(angle));
  const destinationLon = lon + Math.atan2(Math.sin(angle) * Math.sin(distance) * Math.cos(lat),
    Math.cos(distance) - Math.sin(lat) * Math.sin(destinationLat));
  return [((destinationLon / radians + 540) % 360) - 180, destinationLat / radians];
}

async function requestDirections(activity: string, body: OrsDirectionsRequest, timeoutMs: number): Promise<unknown> {
  const config = getRoutingConfig();
  if (!config.orsApiKey) {
    throw new RoutingServiceError('OpenRouteService is not configured. Set ORS_API_KEY.', 503, 'MISSING_CONFIGURATION', 'ors');
  }
  const identity = `${config.orsBaseUrl}:${config.orsApiKey}`;
  checkRoutingRateLimit('ors', identity);
  try {
    return await withinDeadline((async () => {
      const response = await fetch(`${config.orsBaseUrl}/v2/directions/${orsProfile(activity)}/geojson`, {
        method: 'POST',
        headers: { Authorization: config.orsApiKey!, 'Content-Type': 'application/json', Accept: 'application/geo+json' },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(Math.max(1, timeoutMs)),
      });
      // Do not parse or log provider error bodies: they can contain locations.
      if (response.status === 429) {
        recordRoutingRateLimit('ors', identity, response.headers.get('retry-after'));
        throw new RoutingServiceError('The routing provider is busy. Please try again shortly.', 429, 'RATE_LIMITED', 'ors');
      }
      if (!response.ok) {
        throw new RoutingServiceError('OpenRouteService could not generate this route.',
          [401, 403].includes(response.status) ? 503 : response.status,
          `ORS_HTTP_${response.status}`, 'ors');
      }
      return response.json();
    })(), timeoutMs);
  } catch (error) {
    if (error instanceof RoutingServiceError) throw error;
    if (error instanceof SyntaxError) {
      throw new RoutingServiceError('OpenRouteService returned an unreadable response.', 502, 'INVALID_RESPONSE', 'ors');
    }
    if (error instanceof Error && ['AbortError', 'TimeoutError'].includes(error.name)) {
      throw new RoutingServiceError('OpenRouteService took too long to respond.', 504, 'TIMEOUT', 'ors');
    }
    throw new RoutingServiceError('OpenRouteService is unavailable.', 503, 'NETWORK_ERROR', 'ors');
  }
}

function parseRoute(
  payload: unknown, activity: string, target: number, preferences: RoutePreferences,
  start: StartLocation, id: string, isLoop: boolean, note?: string,
): CandidateRoute {
  const feature = (payload as { features?: { geometry?: { type?: string; coordinates?: unknown }; properties?: { summary?: { distance?: number; duration?: number } } }[] })?.features?.[0];
  const coordinates = feature?.geometry?.coordinates;
  const distance = feature?.properties?.summary?.distance;
  const duration = feature?.properties?.summary?.duration;
  if (feature?.geometry?.type !== 'LineString' || !isValidGeometry(coordinates) ||
      typeof distance !== 'number' || !Number.isFinite(distance) || distance <= 0 ||
      typeof duration !== 'number' || !Number.isFinite(duration) || duration <= 0) {
    throw new RoutingServiceError('OpenRouteService returned invalid route geometry or measurements.', 502, 'INVALID_GEOMETRY', 'ors');
  }
  const origin: Coordinate = [start.longitude, start.latitude];
  if (haversineDistanceKm(origin, coordinates[0]) > 0.5 ||
      haversineDistanceKm(origin, coordinates[coordinates.length - 1]) > 0.5 ||
      Math.abs(geometryDistanceKm(coordinates) - distance / 1000) / (distance / 1000) > 0.15) {
    throw new RoutingServiceError('OpenRouteService geometry does not match the requested start or reported distance.', 502, 'INVALID_GEOMETRY', 'ors');
  }
  const notes = [note];
  if (preferences.avoidMajorRoads) notes.push('Major-road avoidance cannot be guaranteed for this activity profile.');
  if (preferences.preferSidewalks) notes.push('Sidewalk availability could not be verified.');
  if (preferences.avoidHills) notes.push('Steps were avoided; a flat route cannot be guaranteed.');
  if (preferences.preferCyclingInfrastructure) notes.push('Cycling infrastructure availability could not be verified.');
  return {
    id, name: isLoop ? 'Loop route' : 'Out-and-back route',
    provider: 'ors', activityType: activity, generationNote: notes.filter(Boolean).join(' ') || undefined,
    distanceKm: distance / 1000, distanceMeters: distance, durationSeconds: Math.round(duration),
    geometry: { type: 'LineString', coordinates },
    features: { distanceDeltaKm: Math.abs(distance / 1000 - target), isLoop, roadTypes: [] },
  };
}

export async function generateOrsCandidateRoutes(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  { deadlineAt = Date.now() + 6500 }: { deadlineAt?: number } = {},
): Promise<CandidateRoute[]> {
  const pool: CandidateRoute[] = [];
  const seen = new Set<string>();
  const observations: { seed: number; constructionKm: number; route: CandidateRoute }[] = [];
  let lastError: unknown;
  let providerUnavailable = false;
  // Five requests normally yield 3-5 routes. At most one smaller recovery batch
  // follows duplicate/unroutable seeds; never retry a 429 or authorization error.
  for (let pass = 0; pass < 2 && pool.filter((route) => route.features.distanceDeltaKm <= preferredAccuracyKm(target) + 1e-9 && (!route.features.isLoop || backtrackingRatio(route.geometry.coordinates) <= 0.04)).length < 3 && !providerUnavailable; pass++) {
    const timeoutMs = Math.min(6000, deadlineAt - Date.now());
    if (timeoutMs <= 0) break;
    const isLoop = preferences.preferLoop === true;
    const misses = observations.filter(({ route }) => Math.abs(route.distanceKm - target) > calibrationAccuracyKm(target));
    const configurations = pass === 1 && misses.length > 0
      ? misses.slice(0, 5).map((item) => ({ seed: item.seed,
        constructionKm: item.constructionKm * target / item.route.distanceKm, calibrated: true }))
      : Array.from({ length: pass === 0 ? 5 : 3 }, (_, index) => ({ seed: 1 + pass * 5 + index,
        constructionKm: target * (pass === 0 ? 1 : [0.85, 1, 1.15][index]), calibrated: false }));
    const results = await Promise.allSettled(configurations.map(async ({ seed, constructionKm, calibrated }) => {
      const destination = isLoop ? undefined : directionalPoint(start, constructionKm * 0.45, (seed - 1) * 72);
      const body = buildOrsDirectionsRequest(activity, constructionKm, preferences, start, seed, destination);
      const payload = await requestDirections(activity, body, timeoutMs);
      const item = parseRoute(payload, activity, target, preferences, start, `ors-${pass}-${seed}`, isLoop,
        calibrated ? 'Route distance adjusted using the measured road-network distance.'
          : pass === 1 ? 'Additional distance options were tried to find more routes.' : undefined);
      if (pass === 0) observations.push({ seed, constructionKm, route: item });
      return { ...item, features: { ...item.features, calibrated } };
    }));
    for (const result of results) {
      if (result.status === 'fulfilled') {
        const fingerprint = geometryFingerprint(result.value.geometry.coordinates);
        if (!seen.has(fingerprint)) { seen.add(fingerprint); pool.push(result.value); }
      } else {
        lastError = result.reason;
        if (lastError instanceof RoutingServiceError &&
            ([401, 403, 429].includes(lastError.statusCode) || lastError.statusCode >= 500)) providerUnavailable = true;
      }
    }
  }
  if (pool.length === 0 && lastError) throw lastError;
  return selectAccurateRoutes(pool, target);
}
