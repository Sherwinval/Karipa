import { backtrackingRatio, calibrationAccuracyKm, destinationCoordinate, preferredAccuracyKm, selectAccurateRoutes, trimOutAndBack } from './routeAccuracy.js';
import { buildOrsDirectionsRequest, parseRoute, requestDirections, type Coordinate } from './orsDirections.js';
import { geometriesOverlap, geometryDistanceKm, haversineDistanceKm } from './routingGeometry.js';
import { RoutingServiceError } from './routingErrors.js';
import { assessRouteAccess, rejectAccess } from './routeAccess.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';
export { buildOrsDirectionsRequest, orsProfile } from './orsDirections.js';

interface GenerationOptions {
  deadlineAt?: number;
  seedOffset?: number;
  passId?: string;
  calibrate?: boolean;
  includeAccessFallback?: boolean;
}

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
  const { accessIntervals: outboundIntervals, ...outbound } = parseRoute(
    await requestDirections(activity, body, timeout()), activity, target, preferences,
    start, `${id}-outbound`, false, undefined, destination, 'leg',
  );
  const trimmed = trimOutAndBack(outbound.geometry.coordinates, outbound.durationSeconds, target);
  if (!trimmed || Date.now() >= deadlineAt) return null;
  // Obtain the return path and access metadata in the reverse direction.
  body.coordinates = [trimmed.turnaround, outbound.geometry.coordinates[0]];
  const reverseStart = { longitude: trimmed.turnaround[0], latitude: trimmed.turnaround[1] };
  const back = parseRoute(await requestDirections(activity, body, timeout()), activity, target, preferences,
    reverseStart, `${id}-return`, false, undefined, outbound.geometry.coordinates[0], 'leg');
  const expected = trimmed.coordinates.slice(0, (trimmed.coordinates.length + 1) / 2).reverse();
  const inbound = back.geometry.coordinates;
  if (!geometriesOverlap(inbound, expected) || haversineDistanceKm(inbound[0], trimmed.turnaround) > 0.005 ||
      Math.abs(geometryDistanceKm(inbound) - target / 2) > 0.025) return null;
  const turnaroundIndex = expected.length - 1;
  const coordinates = [...expected.slice().reverse(), ...inbound.slice(1)];
  const access = assessRouteAccess(coordinates, [
    ...outboundIntervals.filter(interval => interval.from < turnaroundIndex)
      .map(interval => ({ ...interval, to: Math.min(interval.to, turnaroundIndex) })),
    ...back.accessIntervals.map(interval => ({ ...interval,
      from: interval.from + turnaroundIndex, to: interval.to + turnaroundIndex })),
  ], 'ors');
  const distanceKm = geometryDistanceKm(coordinates);
  return { ...outbound, id, name: 'Exact-distance out-and-back', access, distanceKm,
    distanceMeters: distanceKm * 1000, durationSeconds: trimmed.durationSeconds,
    geometry: { type: 'LineString', coordinates },
    features: { ...outbound.features, distanceDeltaKm: Math.abs(distanceKm - target),
      distanceMethod: 'trimmed_geometry', durationEstimated: true },
    generationNote: [outbound.generationNote, 'Turnaround trimmed to your target distance; duration is estimated.'].filter(Boolean).join(' '),
  };
}

/** Four native seeds in parallel, followed by one measured calibration/recovery pass. */
export async function generateOrsCandidateRoutes(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  { deadlineAt = Date.now() + 6500, seedOffset = 0, passId = 'primary', calibrate = true,
    includeAccessFallback = false }: GenerationOptions = {},
): Promise<CandidateRoute[]> {
  const pool: CandidateRoute[] = [];
  const accessFallbacks: CandidateRoute[] = [];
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
      const { accessIntervals: _intervals, ...item } = parseRoute(raw, activity, target, preferences, start, id, true,
        calibrated ? 'ORS loop calibrated using the measured target/actual distance ratio.' : undefined, undefined,
        includeAccessFallback ? 'fallback' : undefined);
      if (pass === 0 && !item.access?.externalKm) observations.push({ seed, constructionKm, route: item });
      return { ...item, features: { ...item.features, calibrated } };
    }));
    for (const result of results) {
      if (result.status === 'fulfilled' && result.value) {
        if (result.value.access?.externalKm) {
          unsafeRejected = true;
          if (includeAccessFallback) accessFallbacks.push(result.value);
          continue;
        }
        if (!pool.some(route => geometriesOverlap(route.geometry.coordinates, result.value!.geometry.coordinates))) pool.push(result.value);
      } else if (result.status === 'rejected') {
        lastError = result.reason;
        if (lastError instanceof RoutingServiceError && lastError.providerStatus === 'UNSAFE_ROAD') unsafeRejected = true;
        if (lastError instanceof RoutingServiceError && (lastError.statusCode === 429 || lastError.statusCode >= 500)) unavailable = true;
      }
    }
  }
  if (!pool.length && !accessFallbacks.length && lastError) throw lastError;
  if (!pool.length && unsafeRejected && !includeAccessFallback) rejectAccess('ors');
  return [...selectAccurateRoutes(pool, target), ...accessFallbacks];
}
