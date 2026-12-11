import { backtrackingRatio, calibrationAccuracyKm, destinationCoordinate, preferredAccuracyKm, selectAccurateRoutes, trimOutAndBack } from './routeAccuracy.js';
import { buildOrsDirectionsRequest, parseRoute, requestDirections, type Coordinate } from './orsDirections.js';
import { geometriesOverlap, geometryDistanceKm } from './routingGeometry.js';
import { RoutingServiceError } from './routingErrors.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';
export { buildOrsDirectionsRequest, orsProfile } from './orsDirections.js';

interface GenerationOptions { deadlineAt?: number; seedOffset?: number; passId?: string; calibrate?: boolean }

async function directionalCandidate(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  seed: number, id: string, deadlineAt: number,
): Promise<CandidateRoute | null> {
  const origin: Coordinate = [start.longitude, start.latitude];
  const bearing = seed > 8 ? (seed - 1) * 137.508 : (seed - 1) * 90 + (seed > 4 ? 45 : 0);
  const destination = destinationCoordinate(origin, target * 0.65, bearing);
  const body = buildOrsDirectionsRequest(activity, target, preferences, start, seed, destination);
  body.coordinates = [origin, destination];
  body.radiuses = body.radiuses.slice(0, 2);
  const timeout = () => Math.min(3500, Math.max(1, deadlineAt - Date.now()));
  const outbound = parseRoute(await requestDirections(activity, body, timeout()), activity, target, preferences,
    start, `${id}-outbound`, false, undefined, destination);
  const trimmed = trimOutAndBack(outbound.geometry.coordinates, outbound.durationSeconds, target);
  if (!trimmed || Date.now() >= deadlineAt) return null;
  // Confirm legal traversal of the return path before mirroring a routed edge.
  body.coordinates = [trimmed.turnaround, outbound.geometry.coordinates[0]];
  const reverseStart = { longitude: trimmed.turnaround[0], latitude: trimmed.turnaround[1] };
  const back = parseRoute(await requestDirections(activity, body, timeout()), activity, target, preferences,
    reverseStart, `${id}-return`, false, undefined, outbound.geometry.coordinates[0]);
  const expected = trimmed.coordinates.slice(0, (trimmed.coordinates.length + 1) / 2).reverse();
  if (!geometriesOverlap(back.geometry.coordinates, expected) ||
      Math.abs(geometryDistanceKm(back.geometry.coordinates) - target / 2) > 0.025) return null;
  return { ...outbound, id, name: 'Exact-distance out-and-back', distanceKm: trimmed.distanceKm,
    distanceMeters: trimmed.distanceKm * 1000, durationSeconds: trimmed.durationSeconds,
    geometry: { type: 'LineString', coordinates: trimmed.coordinates },
    features: { ...outbound.features, distanceDeltaKm: Math.abs(trimmed.distanceKm - target),
      distanceMethod: 'trimmed_geometry', durationEstimated: true },
    generationNote: [outbound.generationNote, 'Turnaround trimmed to your target distance; duration is estimated.'].filter(Boolean).join(' '),
  };
}

/** Four native seeds in parallel, followed by one measured calibration/recovery pass. */
export async function generateOrsCandidateRoutes(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  { deadlineAt = Date.now() + 6500, seedOffset = 0, passId = 'primary', calibrate = true }: GenerationOptions = {},
): Promise<CandidateRoute[]> {
  const pool: CandidateRoute[] = [];
  const observations: { seed: number; constructionKm: number; route: CandidateRoute }[] = [];
  let lastError: unknown;
  let unavailable = false;
  let unsafeRejected = false;
  const isLoop = preferences.preferLoop === true;
  const accurateCount = () => pool.filter(route => route.features.distanceDeltaKm <= preferredAccuracyKm(target) + 1e-9 &&
    (!route.features.isLoop || backtrackingRatio(route.geometry.coordinates) <= 0.04)).length;
  for (let pass = 0; pass < (calibrate ? 2 : 1) && accurateCount() < 3 && !unavailable; pass++) {
    if (Date.now() >= deadlineAt) break;
    const misses = observations.filter(({ route }) => Math.abs(route.distanceKm - target) > calibrationAccuracyKm(target));
    const configs = pass === 1 && isLoop && misses.length && !unsafeRejected
      ? misses.map(item => ({ seed: item.seed, constructionKm: item.constructionKm * target / item.route.distanceKm, calibrated: true }))
      : Array.from({ length: 4 }, (_, index) => ({ seed: seedOffset + pass * 4 + index + 1,
        constructionKm: target, calibrated: false }));
    const results = await Promise.allSettled(configs.map(async ({ seed, constructionKm, calibrated }) => {
      const id = `ors-${passId}-${pass}-${seed}`;
      if (!isLoop) return directionalCandidate(activity, target, preferences, start, seed, id, deadlineAt);
      const body = buildOrsDirectionsRequest(activity, constructionKm, preferences, start, seed);
      const raw = await requestDirections(activity, body, Math.min(6000, Math.max(1, deadlineAt - Date.now())));
      const item = parseRoute(raw, activity, target, preferences, start, id, true,
        calibrated ? 'ORS loop calibrated using the measured target/actual distance ratio.' : undefined);
      if (pass === 0) observations.push({ seed, constructionKm, route: item });
      return { ...item, features: { ...item.features, calibrated } };
    }));
    for (const result of results) {
      if (result.status === 'fulfilled' && result.value) {
        if (!pool.some(route => geometriesOverlap(route.geometry.coordinates, result.value!.geometry.coordinates))) pool.push(result.value);
      } else if (result.status === 'rejected') {
        lastError = result.reason;
        if (lastError instanceof RoutingServiceError && lastError.providerStatus === 'UNSAFE_ROAD') unsafeRejected = true;
        if (lastError instanceof RoutingServiceError && (lastError.statusCode === 429 || lastError.statusCode >= 500)) unavailable = true;
      }
    }
  }
  if (!pool.length && lastError) throw lastError;
  return selectAccurateRoutes(pool, target);
}
