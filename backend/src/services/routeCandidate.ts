import type { CandidateRoute } from './routingService.js';

/** Common comparison boundary; legacy geometry/features remain for API clients. */
export interface RouteCandidate extends CandidateRoute {
  provider: 'ors' | 'valhalla';
  targetDistanceKm: number;
  distanceDeviationKm: number;
  isLoop: boolean;
  coordinates: CandidateRoute['geometry'];
  preferenceMetadata: NonNullable<CandidateRoute['preferenceMetadata']>;
}

export function normalizeCandidate(route: CandidateRoute, target: number): RouteCandidate {
  if (route.provider !== 'ors' && route.provider !== 'valhalla') throw new Error('Unsupported routing engine');
  return { ...route, provider: route.provider, targetDistanceKm: target,
    distanceDeviationKm: Math.abs(route.distanceKm - target), isLoop: route.features.isLoop,
    coordinates: route.geometry,
    preferenceMetadata: { dynamicCosting: false, isLoop: route.features.isLoop, backtrackingRatio: route.features.backtrackingRatio ?? 0,
      ...route.preferenceMetadata },
  };
}
