import { selectAccurateRoutes } from './routeAccuracy.js';
import { withinDeadline } from './deadline.js';
import {
  validateAndDeduplicateCandidateRoutes,
  type CandidateRoute,
  type RoutePreferences,
} from './routingService.js';
import {
  evaluateRouteCandidates,
  isGroqEnabled,
  type RouteCandidateEvaluation,
  type RoutePreferencesForEvaluation,
  type RouteCandidateForRanking,
} from './groqService.js';

export interface RankedRoute extends CandidateRoute {
  targetDistanceKm: number;
  score: number;
  rank: number;
  isTopRecommendation: boolean;
  suitability: string;
  matchLabel: string;
  reasoning: string;
  absoluteDistanceDeviationKm: number;
  percentageDistanceDeviation: number;
  distanceInsight?: string;
  comparisonInsight?: string;
  rankingSource: 'ai_assisted' | 'deterministic_fallback';
}

export type RouteCandidateRanker = (
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferencesForEvaluation,
  candidates: RouteCandidateForRanking[],
) => Promise<RouteCandidateEvaluation>;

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

export async function rankCandidateRoutes(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  routes: CandidateRoute[],
  aiRanker: RouteCandidateRanker = evaluateRouteCandidates,
  additionalNotes?: string,
): Promise<RankedRoute[]> {
  if (!Number.isFinite(targetDistanceKm) || targetDistanceKm <= 0) return [];
  const validatedRoutes = selectAccurateRoutes(validateAndDeduplicateCandidateRoutes(routes, targetDistanceKm), targetDistanceKm);
  if (validatedRoutes.length === 0) return [];

  let scored: ScoredRoute[] = validatedRoutes.map((route) => {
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

  scored.sort((a, b) => b.score - a.score || a.distanceDeltaKm - b.distanceDeltaKm ||
    b.preferenceScore - a.preferenceScore || a.route.id.localeCompare(b.route.id));
  scored = scored.slice(0, 5);

  let aiOrder: Map<string, number> | undefined;
  let aiReasons: Map<string, string> | undefined;
  const nearest = scored.reduce((best, item) => item.distanceDeltaKm < best.distanceDeltaKm ? item : best);
  let distanceInsight = `Closest available option: ${nearest.route.distanceKm.toFixed(2)} km, ${nearest.distanceDeltaKm.toFixed(2)} km from your ${targetDistanceKm} km target.`;
  if (aiRanker !== evaluateRouteCandidates || isGroqEnabled()) {
    try {
      const candidates = scored.map(({ route, distanceDeltaKm }) => ({
        id: route.id,
        provider: route.provider,
        targetDistanceKm,
        distanceDeviationKm: distanceDeltaKm,
        preferenceMetadata: route.preferenceMetadata,
        baselineScore: scored.find(item => item.route.id === route.id)!.score,
        distanceKm: route.distanceKm,
        absoluteDeviationKm: distanceDeltaKm,
        isLoop: route.features.isLoop,
        generationNote: route.generationNote,
        calibrated: route.features.calibrated,
        distanceMethod: route.features.distanceMethod,
        backtrackingRatio: route.features.backtrackingRatio,
        majorRoadRatio: route.features.majorRoadRatio,
        sidewalkRatio: route.features.sidewalkRatio,
        cyclingLaneRatio: route.features.cyclingLaneRatio,
      }));
      const evaluation = await withinDeadline(aiRanker(
        activity,
        targetDistanceKm,
        { ...preferences, additionalNotes },
        candidates,
      ), 2800);
      const validIds = new Set(candidates.map(({ id }) => id));
      const returnedIds = new Set(evaluation.rankedRouteIds);
      if (
        evaluation.rankedRouteIds.length !== validIds.size ||
        returnedIds.size !== validIds.size ||
        evaluation.rankedRouteIds.some((id) => !validIds.has(id)) ||
        evaluation.candidateReasons.length !== validIds.size ||
        new Set(evaluation.candidateReasons.map(({ routeId }) => routeId)).size !== validIds.size ||
        evaluation.candidateReasons.some(({ routeId, reason }) =>
          !validIds.has(routeId) || typeof reason !== 'string' || reason.length === 0
        ) ||
        typeof evaluation.distanceInsight !== 'string' ||
        evaluation.distanceInsight.length === 0
      ) {
        throw new Error('AI returned missing, duplicate, or unknown route identifiers');
      }
      aiOrder = new Map(evaluation.rankedRouteIds.map((id, index) => [id, index]));
      aiReasons = new Map(evaluation.candidateReasons.map(({ routeId, reason }) => [routeId, reason]));
      distanceInsight = evaluation.distanceInsight;
    } catch (error) {
      const errorCode = typeof error === 'object' && error !== null && 'code' in error
        ? String(error.code)
        : 'INVALID_RANKING';
      console.warn(`AI route ranking unavailable (${errorCode}); using deterministic fallback`);
    }
  }

  if (aiOrder && scored.length > 1) {
    scored.sort((a, b) => aiOrder!.get(a.route.id)! - aiOrder!.get(b.route.id)!);
  }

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
    if (aiReasons?.has(item.route.id)) reasons.push(aiReasons.get(item.route.id)!);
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
      rankingSource: aiOrder ? 'ai_assisted' : 'deterministic_fallback',
    };
  });
}
