import { getRoutingConfig } from '../config/routing.js';
import { withinDeadline } from './deadline.js';
import { RoutingServiceError } from './routingErrors.js';
import { checkRoutingRateLimit, recordRoutingRateLimit } from './routingRateLimit.js';
import { geometryDistanceKm, geometryFingerprint, haversineDistanceKm, isValidGeometry } from './routingGeometry.js';
import { backtrackingRatio, calibrationAccuracyKm, destinationCoordinate, loopWaypoints, preferredAccuracyKm,
  selectAccurateRoutes, trimOutAndBack, type Coordinate } from './routeAccuracy.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';

interface RoutedLeg { coordinates: Coordinate[]; distanceKm: number; durationSeconds: number }

export function osrmEndpoint(activity: string): { baseUrl: string; profile: string } {
  const config = getRoutingConfig();
  const cycling = activity.toLowerCase() === 'cycling';
  const baseUrl = cycling ? config.osrmBicycleBaseUrl : config.osrmFootBaseUrl;
  const profile = cycling ? config.osrmBicycleProfile : config.osrmFootProfile;
  const allowed = cycling ? ['bicycle', 'cycling'] : ['foot', 'walking'];
  if (!baseUrl || !allowed.includes(profile)) {
    throw new RoutingServiceError(`Configure an OSRM ${cycling ? 'bicycle' : 'foot'} server built with the matching transport profile.`,
      503, 'MISSING_ACTIVITY_PROFILE', 'osrm');
  }
  return { baseUrl: baseUrl.replace(/\/+$/, ''), profile };
}

async function route(activity: string, points: Coordinate[], deadlineAt: number): Promise<RoutedLeg> {
  const { baseUrl, profile } = osrmEndpoint(activity);
  checkRoutingRateLimit('osrm', baseUrl);
  const timeoutMs = Math.min(3500, deadlineAt - Date.now());
  if (timeoutMs <= 0) throw new RoutingServiceError('Routing took too long to respond.', 504, 'TIMEOUT', 'osrm');
  const path = points.map((point) => point.join(',')).join(';');
  const url = `${baseUrl}/route/v1/${profile}/${path}?overview=full&geometries=geojson&steps=false&continue_straight=false`;
  try {
    return await withinDeadline((async () => {
      const response = await fetch(url, { signal: AbortSignal.timeout(timeoutMs) });
      if (response.status === 429) {
        recordRoutingRateLimit('osrm', baseUrl, response.headers.get('retry-after'));
        throw new RoutingServiceError('The routing provider is busy. Please try again shortly.', 429, 'RATE_LIMITED', 'osrm');
      }
      if (!response.ok) throw new RoutingServiceError('OSRM could not route these waypoints.', response.status, 'OSRM_HTTP_ERROR', 'osrm');
      const payload = await response.json() as { code?: string; routes?: {
        distance?: number; duration?: number; geometry?: { type?: string; coordinates?: unknown };
      }[] };
      if (payload.code !== 'Ok') throw new RoutingServiceError('No route is available on this activity network.', 404, 'ROUTE_NOT_FOUND', 'osrm');
      const result = payload.routes?.[0];
      const coordinates = result?.geometry?.coordinates;
      if (result?.geometry?.type !== 'LineString' || !isValidGeometry(coordinates) ||
          typeof result.distance !== 'number' || !Number.isFinite(result.distance) || result.distance <= 0 ||
          typeof result.duration !== 'number' || !Number.isFinite(result.duration) || result.duration <= 0 ||
          Math.abs(geometryDistanceKm(coordinates) - result.distance / 1000) / (result.distance / 1000) > 0.15 ||
          haversineDistanceKm(points[0], coordinates[0]) > 0.5 ||
          haversineDistanceKm(points[points.length - 1], coordinates[coordinates.length - 1]) > 0.5) {
        throw new RoutingServiceError('OSRM returned invalid geometry or measurements.', 502, 'INVALID_GEOMETRY', 'osrm');
      }
      return { coordinates, distanceKm: result.distance / 1000, durationSeconds: result.duration };
    })(), timeoutMs);
  } catch (error) {
    if (error instanceof RoutingServiceError) throw error;
    const timedOut = error instanceof Error && ['AbortError', 'TimeoutError'].includes(error.name);
    throw new RoutingServiceError(timedOut ? 'Routing took too long to respond.' : 'OSRM is unavailable.',
      timedOut ? 504 : 503, timedOut ? 'TIMEOUT' : 'NETWORK_ERROR', 'osrm');
  }
}

function candidate(raw: RoutedLeg, activity: string, target: number, id: string, isLoop: boolean, note?: string): CandidateRoute {
  return { id, provider: 'osrm', name: isLoop ? 'Loop route' : 'Out-and-back route', activityType: activity,
    generationNote: note, distanceKm: raw.distanceKm, distanceMeters: raw.distanceKm * 1000,
    durationSeconds: Math.round(raw.durationSeconds), geometry: { type: 'LineString', coordinates: raw.coordinates },
    features: { distanceDeltaKm: Math.abs(raw.distanceKm - target), isLoop, roadTypes: [],
      backtrackingRatio: isLoop ? backtrackingRatio(raw.coordinates) : 0 },
  };
}

export async function generateOsrmCandidateRoutes(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  { deadlineAt = Date.now() + 12000 }: { deadlineAt?: number } = {},
): Promise<CandidateRoute[]> {
  osrmEndpoint(activity); // Fail before any request if the matching dataset is unconfigured.
  const origin: Coordinate = [start.longitude, start.latitude];
  const bearings = [0, 90, 180, 270];
  const radius = target / (2 * Math.PI * 1.3);
  const pool: CandidateRoute[] = [];
  let lastError: unknown;
  let unavailable = false;
  const collect = <T>(results: PromiseSettledResult<T>[]): T[] => results.flatMap((result) => {
    if (result.status === 'fulfilled') return [result.value];
    lastError = result.reason;
    if (lastError instanceof RoutingServiceError && [429, 503, 504].includes(lastError.statusCode)) unavailable = true;
    return [];
  });
  // Probe the actual road network, then correct each direction independently.
  const probes = collect(await Promise.allSettled(bearings.map(async (bearing) => ({ bearing,
    raw: await route(activity, loopWaypoints(start, radius, bearing), deadlineAt),
  }))));
  for (const probe of probes) pool.push(candidate(probe.raw, activity, target, `osrm-probe-${probe.bearing}`, true));
  if (!unavailable && Date.now() < deadlineAt) {
    const corrections = probes.filter(({ raw }) => Math.abs(raw.distanceKm - target) > calibrationAccuracyKm(target));
    const calibrated = collect(await Promise.allSettled(corrections.map(async ({ bearing, raw }) => {
      const scale = target / raw.distanceKm;
      const adjusted = await route(activity, loopWaypoints(start, radius * scale, bearing), deadlineAt);
      return candidate(adjusted, activity, target, `osrm-calibrated-${bearing}`, true,
        'Loop distance adjusted using the measured road-network distance.');
    })));
    pool.push(...calibrated.map((item) => ({ ...item, features: { ...item.features, calibrated: true } })));
  }
  const closeCleanLoops = pool.filter((item) => item.features.backtrackingRatio! <= 0.04 &&
    item.features.distanceDeltaKm <= preferredAccuracyKm(target));
  if (!unavailable && Date.now() < deadlineAt) {
    const directions = closeCleanLoops.length >= 3 ? [0, 180] : bearings;
    const exact = collect(await Promise.allSettled(directions.map(async (bearing) => {
      const destination = destinationCoordinate(origin, target * 0.65, bearing);
      const outbound = await route(activity, [origin, destination], deadlineAt);
      const trimmed = trimOutAndBack(outbound.coordinates, outbound.durationSeconds, target);
      if (!trimmed) return null;
      // Never assume a bicycle/foot edge is legal in reverse. Confirm the same
      // path can actually be routed back before mirroring its geometry.
      const back = await route(activity, [trimmed.turnaround, outbound.coordinates[0]], deadlineAt);
      const expected = trimmed.coordinates.slice(0, (trimmed.coordinates.length + 1) / 2).reverse();
      if (back.coordinates.length !== expected.length ||
          back.coordinates.some((point, index) => haversineDistanceKm(point, expected[index]) > 0.001)) return null;
      const note = [preferences.preferLoop ? 'Loop preference relaxed to offer an exact-distance out-and-back alternative.' : undefined,
        'Turnaround adjusted to match your target distance; duration is estimated.'].filter(Boolean).join(' ');
      const item = candidate(trimmed, activity, target, `osrm-exact-${bearing}`, false, note);
      return { ...item, features: { ...item.features, distanceMethod: 'trimmed_geometry' as const, durationEstimated: true } };
    })));
    pool.push(...exact.filter((item): item is NonNullable<typeof item> => item !== null));
  }
  const seen = new Set<string>();
  const unique = pool.filter((item) => {
    const fingerprint = geometryFingerprint(item.geometry.coordinates);
    if (seen.has(fingerprint)) return false;
    seen.add(fingerprint);
    return true;
  });
  if (unique.length === 0) {
    if (lastError) throw lastError;
    throw new RoutingServiceError('No route is available on this activity network.', 404, 'ROUTE_NOT_FOUND', 'osrm');
  }
  const unverified = [
    preferences.avoidMajorRoads || preferences.preferSidewalks || preferences.preferCyclingInfrastructure
      ? 'Road and path preferences could not be verified from this routing profile.' : undefined,
    preferences.avoidHills ? 'Hill avoidance could not be verified from this routing profile.' : undefined,
  ].filter(Boolean).join(' ');
  return selectAccurateRoutes(unique, target).map((item) => ({ ...item,
    generationNote: [item.generationNote, unverified].filter(Boolean).join(' ') || undefined,
  }));
}
