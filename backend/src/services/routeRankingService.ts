import { backtrackingRatio } from './routeAccuracy.js';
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
  type RoutePreferenceInterpretation,
} from './groqService.js';
import { ROUTE_COMPARISON_TIMEOUT_MS, validateRouteComparison } from './groqComparison.js';
import { rankDeterministically } from './routeRankingFallback.js';
import { accessDistanceWindowKm } from './routeAccess.js';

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
  overallInsight?: string;
  rankingSource: 'groq' | 'deterministic_fallback';
}

export type RouteCandidateRanker = (
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferencesForEvaluation,
  candidates: RouteCandidateForRanking[],
) => Promise<RouteCandidateEvaluation>;

export async function rankCandidateRoutes(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  routes: CandidateRoute[],
  aiRanker: RouteCandidateRanker = evaluateRouteCandidates,
  additionalNotes?: string,
  intent?: { userPreferences: RoutePreferences; parsedPreferences?: RoutePreferenceInterpretation['constraints']; deadlineAt?: number },
): Promise<RankedRoute[]> {
  if (!Number.isFinite(targetDistanceKm) || targetDistanceKm <= 0) return [];
  // Safety validation always precedes both AI and deterministic ranking, independent of preferences.
  const cleanRoutes = validateAndDeduplicateCandidateRoutes(
    routes.filter(route => !route?.access?.externalKm), targetDistanceKm,
  );
  const validatedFallbacks = cleanRoutes.some(route => route.access?.startsInHome ||
    route.features.distanceDeltaKm <= accessDistanceWindowKm() + 1e-9) ? [] : validateAndDeduplicateCandidateRoutes(
    routes.filter(route => route?.access?.externalKm), targetDistanceKm,
  );
  const validatedRoutes = (validatedFallbacks.length ? validatedFallbacks.slice(0, 1) : cleanRoutes).slice(0, 5);
  if (validatedRoutes.length === 0) return [];

  const rankingEnabled = process.env.AI_ROUTE_RANKING_ENABLED?.trim().toLowerCase() !== 'false';
  if (!validatedFallbacks.length && rankingEnabled && (aiRanker !== evaluateRouteCandidates || isGroqEnabled())) {
    try {
      const candidates = validatedRoutes.map(route => ({
        id: route.id,
        viaPopularCorridor: route.viaPopularCorridor,
        corridorCoveragePercent: route.corridorCoveragePercent,
        provider: route.provider,
        targetDistanceKm,
        distanceKm: route.distanceKm,
        distanceDeviationKm: Math.abs(route.distanceKm - targetDistanceKm),
        absoluteDeviationKm: Math.abs(route.distanceKm - targetDistanceKm),
        durationSeconds: route.durationSeconds,
        isLoop: route.features.isLoop,
        retraceRatio: route.features.retraceRatio ?? backtrackingRatio(route.geometry.coordinates),
        preferenceMetadata: route.preferenceMetadata,
        generationNote: route.generationNote,
        calibrated: route.features.calibrated,
        distanceMethod: route.features.distanceMethod,
        majorRoadRatio: route.features.majorRoadRatio,
        sidewalkRatio: route.features.sidewalkRatio,
        cyclingLaneRatio: route.features.cyclingLaneRatio,
      }));
      const evaluation = await withinDeadline(aiRanker(activity, targetDistanceKm, {
        ...preferences,
        additionalNotes,
        notes: additionalNotes,
        userPreferences: intent?.userPreferences ?? preferences,
        parsedPreferences: intent?.parsedPreferences,
      }, candidates), Math.max(1, Math.min(ROUTE_COMPARISON_TIMEOUT_MS, (intent?.deadlineAt ?? Infinity) - Date.now())));
      // Compatibility aliases are accepted at this internal injection boundary.
      const comparison = validateRouteComparison({
        rankedIds: evaluation.rankedIds ?? evaluation.rankedRouteIds,
        routeReasons: evaluation.routeReasons ?? evaluation.candidateReasons,
        overallInsight: evaluation.overallInsight ?? evaluation.comparisonInsight ?? evaluation.distanceInsight,
      }, candidates, preferences.preferLoop);
      const byId = new Map(validatedRoutes.map(route => [route.id, route]));
      const reasons = new Map(comparison.routeReasons.map(item => [item.routeId, item.reason]));
      return comparison.rankedIds.map((id, index) => {
        const route = byId.get(id)!;
        const deviation = Math.abs(route.distanceKm - targetDistanceKm);
        return {
          ...route,
          targetDistanceKm,
          // Retain the legacy numeric field; Groq returns an order, not a score.
          score: 0,
          rank: index + 1,
          isTopRecommendation: index === 0,
          suitability: index === 0 ? 'Recommended' : 'Alternative',
          matchLabel: index === 0 ? '#1 Recommended' : `#${index + 1} Alternative`,
          reasoning: reasons.get(id)!,
          absoluteDistanceDeviationKm: Number(deviation.toFixed(2)),
          percentageDistanceDeviation: Number((deviation / targetDistanceKm * 100).toFixed(1)),
          overallInsight: comparison.overallInsight,
          comparisonInsight: comparison.overallInsight,
          distanceInsight: comparison.overallInsight,
          rankingSource: 'groq',
        };
      });
    } catch (error) {
      const code = typeof error === 'object' && error !== null && 'code' in error ? error.code : 'INVALID_RANKING';
      console.warn(`Groq comparison unavailable (${code}); using deterministic fallback`);
    }
  }
  return rankDeterministically(activity, targetDistanceKm, preferences, validatedRoutes);
}
