import type { RankedRoute } from './routeRankingService.js';
import type { CandidateRoute, RoutePreferences } from './routingService.js';

interface ScoredRoute {
  route: CandidateRoute;
  distanceDeltaKm: number;
  preferenceScore: number;
  score: number;
}

function ratio(value: number | undefined): number {
  return Number.isFinite(value) ? Math.min(1, Math.max(0, value!)) : 0;
}

function preferenceScore(route: CandidateRoute, preferences: RoutePreferences, activity: string): number {
  let score = 0;
  let criteria = 0;

  if (preferences.preferLoop) {
    criteria++;
    if (route.features.isLoop) score++;
  }
  if (preferences.avoidMajorRoads) {
    if (route.features.majorRoadRatio !== undefined) {
      criteria++;
      score += 1 - ratio(route.features.majorRoadRatio);
    }
  }
  if (preferences.preferSidewalks) {
    if (route.features.sidewalkRatio !== undefined) {
      criteria++;
      score += ratio(route.features.sidewalkRatio);
    }
  }
  if (preferences.preferCyclingInfrastructure) {
    if (route.features.cyclingLaneRatio !== undefined) {
      criteria++;
      score += ratio(route.features.cyclingLaneRatio);
    }
  }
  for (const key of ['avoidHills', 'avoidMajorRoads', 'preferSidewalks', 'preferCyclingInfrastructure'] as const) {
    if (preferences[key] && route.preferenceMetadata?.[key]) { criteria++; score += 0.75; }
  }
  return criteria === 0 ? 0.5 : score / criteria;
}

export function rankDeterministically(
  activity: string, targetDistanceKm: number, preferences: RoutePreferences, validatedRoutes: CandidateRoute[],
): RankedRoute[] {
  const scored: ScoredRoute[] = validatedRoutes.map((route) => {
    const distanceDeltaKm = Math.abs(route.distanceKm - targetDistanceKm);
    const distanceScore = Math.max(0, 100 - (distanceDeltaKm / targetDistanceKm) * 100);
    const preferencesScore = preferenceScore(route, preferences, activity.toLowerCase());

    return {
      route,
      distanceDeltaKm,
      preferenceScore: preferencesScore,
      score: Number(Math.max(0, distanceScore * 0.85 + preferencesScore * 15 - (route.features.isLoop ? Math.min(50, (route.features.backtrackingRatio ?? 0) * 100) : 0)).toFixed(1)),
    };
  });

  scored.sort((a, b) => (preferences.preferLoop ? Number(b.route.features.isLoop) - Number(a.route.features.isLoop) : 0) || b.score - a.score || a.distanceDeltaKm - b.distanceDeltaKm ||
    b.preferenceScore - a.preferenceScore || a.route.id.localeCompare(b.route.id));
  const nearest = scored.reduce((best, item) => item.distanceDeltaKm < best.distanceDeltaKm ? item : best);
  const distanceInsight = `Closest available option: ${nearest.route.distanceKm.toFixed(2)} km, ${nearest.distanceDeltaKm.toFixed(2)} km from your ${targetDistanceKm} km target.`;
  return scored.slice(0, 5).map((item, index) => {
    const reasons: string[] = [`${item.route.distanceKm.toFixed(2)} km; ${item.distanceDeltaKm.toFixed(2)} km from target`];
    if (item.distanceDeltaKm === nearest.distanceDeltaKm) reasons.push(`Closest to your ${targetDistanceKm} km target`);
    if (preferences.preferLoop && item.route.features.isLoop) reasons.push('Preferred loop route');
    if (preferences.avoidMajorRoads && item.route.features.majorRoadRatio !== undefined) {
      if (item.route.features.majorRoadRatio < 0.15) reasons.push('Low major-road exposure');
    }
    if (preferences.preferSidewalks && item.route.features.sidewalkRatio !== undefined &&
      item.route.features.sidewalkRatio >= 0.7) reasons.push('Sidewalk preference matched in available data');
    if (preferences.preferCyclingInfrastructure &&
      item.route.features.cyclingLaneRatio !== undefined &&
      item.route.features.cyclingLaneRatio >= 0.5) {
      reasons.push('Cycling infrastructure available');
    }
    if (item.route.generationNote) reasons.push(item.route.generationNote);
    if (item.route.fallbackNote) reasons.push(item.route.fallbackNote);
    if (index === 0 && distanceInsight) reasons.push(distanceInsight);

    const suitability = item.score >= 85
      ? 'Excellent match'
      : item.score >= 70
        ? 'Good match'
        : 'Fair match';

    return {
      ...item.route,
      targetDistanceKm,
      score: item.score,
      rank: index + 1,
      isTopRecommendation: index === 0,
      suitability,
      matchLabel: index === 0 ? 'Best Match' : item.score >= 70 ? 'Recommended' : 'Alternative',
      reasoning: reasons.join(' • '),
      absoluteDistanceDeviationKm: Number(item.distanceDeltaKm.toFixed(2)),
      percentageDistanceDeviation: Number(((item.distanceDeltaKm / targetDistanceKm) * 100).toFixed(1)),
      distanceInsight,
      comparisonInsight: distanceInsight,
      overallInsight: distanceInsight,
      rankingSource: 'deterministic_fallback',
    };
  });
}
