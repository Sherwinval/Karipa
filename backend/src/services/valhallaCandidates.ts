import { callValhalla } from './valhallaService.js';
import { withinDeadline } from './deadline.js';
import { backtrackingRatio, loopWaypoints } from './routeAccuracy.js';
import { RoutingServiceError } from './routingErrors.js';
import { accessDistanceWindowKm } from './routeAccess.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';

/** Try alternate bearings after an access rejection within the supporting deadline. */
export async function generateValhallaCandidateRoutes(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  { deadlineAt = Date.now() + 3800, includeAccessFallback = false }:
    { deadlineAt?: number; includeAccessFallback?: boolean } = {},
): Promise<CandidateRoute[]> {
  const generate = async (bearing: number): Promise<CandidateRoute | null> => {
    const remaining = Math.min(3800, deadlineAt - Date.now());
    if (remaining <= 0) return null;
    const points = loopWaypoints(start, target / (2 * Math.PI * 1.3), bearing)
      .map(([lon, lat]): [number, number] => [lat, lon]);
    const raw = await withinDeadline(callValhalla(activity, points, preferences, remaining, includeAccessFallback), remaining);
    if (!raw) return null;
    const distanceKm = raw.distanceMeters / 1000;
    const retraced = backtrackingRatio(raw.coordinates);
    return { id: `valhalla-${bearing}`, provider: 'valhalla', name: 'Preference-costed loop', activityType: activity,
      access: raw.access,
      distanceKm, distanceMeters: raw.distanceMeters, durationSeconds: raw.durationSeconds,
      geometry: { type: 'LineString', coordinates: raw.coordinates },
      features: { distanceDeltaKm: Math.abs(distanceKm - target), isLoop: true, roadTypes: [], backtrackingRatio: retraced },
      preferenceMetadata: { dynamicCosting: true, isLoop: true, costingModel: activity === 'cycling' ? 'bicycle' : 'pedestrian', backtrackingRatio: retraced,
        avoidHills: Boolean(preferences.avoidHills),
        preferSidewalks: activity !== 'cycling' && Boolean(preferences.preferSidewalks),
        avoidMajorRoads: activity === 'cycling' && Boolean(preferences.avoidMajorRoads),
        preferCyclingInfrastructure: activity === 'cycling' && Boolean(preferences.preferCyclingInfrastructure) },
      generationNote: 'Valhalla applied dynamic preference costing; road and terrain properties are not measured guarantees.',
    };
  };
  const results = await Promise.allSettled([45, 135, 225, 315].map(generate));
  const window = accessDistanceWindowKm();
  const nearTarget = results.filter(result => result.status === 'fulfilled' && result.value &&
    !result.value.access?.externalKm && result.value.features.distanceDeltaKm <= window);
  const accessBlocked = results.some(result => result.status === 'fulfilled'
    ? Boolean(result.value?.access?.externalKm)
    : result.reason instanceof RoutingServiceError && result.reason.providerStatus === 'UNSAFE_ROAD');
  if (accessBlocked && nearTarget.length < 3 && Date.now() < deadlineAt) {
    results.push(...await Promise.allSettled([0, 90, 180, 270].map(generate)));
  }
  const routes = results.flatMap(result => result.status === 'fulfilled' && result.value ? [result.value] : []);
  if (results.some(result => result.status === 'rejected')) console.warn('Some Valhalla supporting requests failed; retaining ORS baseline.');
  return routes;
}
