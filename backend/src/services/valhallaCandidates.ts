import { callValhalla } from './valhallaService.js';
import { withinDeadline } from './deadline.js';
import { backtrackingRatio, loopWaypoints } from './routeAccuracy.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';

/** One parallel supporting pass, no retries; includes body parsing in its deadline. */
export async function generateValhallaCandidateRoutes(
  activity: string, target: number, preferences: RoutePreferences, start: StartLocation,
  { deadlineAt = Date.now() + 3800 }: { deadlineAt?: number } = {},
): Promise<CandidateRoute[]> {
  const results = await Promise.allSettled([45, 135, 225, 315].map(async (bearing): Promise<CandidateRoute | null> => {
    const remaining = Math.min(3800, deadlineAt - Date.now());
    if (remaining <= 0) return null;
    const points = loopWaypoints(start, target / (2 * Math.PI * 1.3), bearing)
      .map(([lon, lat]): [number, number] => [lat, lon]);
    const raw = await withinDeadline(callValhalla(activity, points, preferences, remaining), remaining);
    if (!raw) return null;
    const distanceKm = raw.distanceMeters / 1000;
    const retraced = backtrackingRatio(raw.coordinates);
    return { id: `valhalla-${bearing}`, provider: 'valhalla', name: 'Preference-costed loop', activityType: activity,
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
  }));
  const routes = results.flatMap(result => result.status === 'fulfilled' && result.value ? [result.value] : []);
  if (results.some(result => result.status === 'rejected')) console.warn('Some Valhalla supporting requests failed; retaining ORS baseline.');
  return routes;
}
