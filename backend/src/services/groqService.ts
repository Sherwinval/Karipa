// Public compatibility boundary for AI operations.
export type {
  ActivitySummary,
  RouteRecommendationRequest,
  RouteCandidateForRanking,
  RoutePreferenceInterpretation,
  RouteCandidateEvaluation,
  RouteCandidateAdjustment,
  RouteRecommendationResult,
  FitnessInsightsResult,
  UnavailableDistanceExplanation,
  RoutePreferencesForEvaluation,
} from './groqTypes.js';
export { GroqServiceError, getGroqUsageMetrics, isGroqEnabled } from './groqClient.js';

import type {
  ActivitySummary,
  RouteRecommendationRequest,
  RouteCandidateForRanking,
  RoutePreferenceInterpretation,
  RouteCandidateEvaluation,
  RouteCandidateAdjustment,
  RouteRecommendationResult,
  FitnessInsightsResult,
  UnavailableDistanceExplanation,
  RoutePreferencesForEvaluation,
} from './groqTypes.js';
import { GroqServiceError, generateJson, MODEL, usageMetrics } from './groqClient.js';
import {
  routeRecommendationJsonSchema,
  routeRecommendationResultValidator,
  routePreferenceInterpretationSchema,
  routePreferenceInterpretationValidator,
  routeCandidateEvaluationSchema,
  routeCandidateEvaluationValidator,
  candidateAdjustmentSchema,
  candidateAdjustmentValidator,
  unavailableDistanceSchema,
  unavailableDistanceValidator,
  fitnessInsightsJsonSchema,
  fitnessInsightsResultValidator,
  parseModelResponse,
} from './groqSchemas.js';
import {
  SYSTEM_INSTRUCTION,
  buildRouteRecommendationPrompt,
  buildFitnessInsightsPrompt,
  calculateWeeklyStats,
  sanitizeString,
} from './groqPrompts.js';

/**
 * Generate an AI-powered route recommendation.
 */
export async function getRouteRecommendation(
  request: RouteRecommendationRequest,
  activities: ActivitySummary[],
): Promise<RouteRecommendationResult> {
  // Sanitize any free-text input
  if (request.additionalNotes) {
    request.additionalNotes = sanitizeString(request.additionalNotes);
  }
  if (request.routePreferences?.preferredTerrain) {
    request.routePreferences.preferredTerrain = sanitizeString(request.routePreferences.preferredTerrain, 100);
  }

  const prompt = buildRouteRecommendationPrompt(request, activities);

  const { text } = await generateJson(prompt, {
    systemInstruction: SYSTEM_INSTRUCTION,
    temperature: 0.7,
    maxTokens: 2048,
  }, 'route_recommendation', 'route_recommendation', routeRecommendationJsonSchema);
  return parseModelResponse(text, routeRecommendationResultValidator);
}

/**
 * Interpret free-text into a bounded set of routing controls. Valhalla and
 * backend validation remain authoritative.
 */
export async function interpretRoutePreferences(
  additionalNotes: string,
): Promise<RoutePreferenceInterpretation> {
  const prompt = [
    'Translate the user notes into supported routing constraints only.',
    'Supported fields: avoidMajorRoads, preferSidewalks, preferLoop, preferCyclingInfrastructure, avoidHills.',
    'Set a field true or false only when clearly requested; use null when the user did not address it.',
    'List requests that cannot be reliably represented in unsupportedPreferences.',
    'Never generate coordinates, roads, place names, or claims about safety, lighting, or scenery.',
    `User notes: ${sanitizeString(additionalNotes, 500)}`,
  ].join('\n');
  const { text } = await generateJson(prompt, {
    systemInstruction: 'Interpret the user intent conservatively. Return only the required JSON object.',
    temperature: 0,
    maxTokens: 400,
    timeoutMs: 1500,
    maxRetries: 0,
  }, 'route_preference_interpretation', 'route_preference_interpretation', routePreferenceInterpretationSchema);
  return parseModelResponse(text, routePreferenceInterpretationValidator);
}

/**
 * Compare already-validated ORS and Valhalla routes. Geometry and sensitive
 * location data are deliberately excluded from the prompt.
 */
export async function evaluateRouteCandidates(
  activityType: string,
  targetDistanceKm: number,
  preferences: RoutePreferencesForEvaluation,
  candidates: RouteCandidateForRanking[],
): Promise<RouteCandidateEvaluation> {
  const candidateData = candidates.map((candidate) => ({
    id: candidate.id,
    provider: candidate.provider,
    targetDistanceKm: candidate.targetDistanceKm,
    distanceDeviationKm: candidate.distanceDeviationKm,
    preferenceMetadata: candidate.preferenceMetadata,
    baselineScore: candidate.baselineScore,
    distanceKm: candidate.distanceKm,
    absoluteDeviationKm: candidate.absoluteDeviationKm,
    isLoop: candidate.isLoop,
    generationNote: candidate.generationNote ?? null,
    calibrated: candidate.calibrated ?? false,
    distanceMethod: candidate.distanceMethod ?? 'provider',
    backtrackingRatio: candidate.backtrackingRatio ?? null,
    majorRoadRatio: candidate.majorRoadRatio ?? null,
    sidewalkRatio: candidate.sidewalkRatio ?? null,
    cyclingLaneRatio: candidate.cyclingLaneRatio ?? null,
  }));
  const prompt = [
    `Evaluate these already-validated ${activityType} route candidates.`,
    `Requested target: ${targetDistanceKm} km.`,
    `Preferences: ${JSON.stringify(preferences)}.`,
    'Compare ORS and Valhalla head-to-head against all selected criteria and notes. Balance distance accuracy with preference alignment, using baselineScore as a starting point. Rank every candidate exactly once. Explain per-route trade-offs and summarize the top options in comparisonInsight. Return the final order in rankedIds. When all options are ORS, compare their distance and loop differences, distinguishing applied routing preferences from unverified road and terrain properties. Applied costing is a routing bias, not measured terrain or sidewalk coverage.',
    'Give every candidate a clear, encouraging evidence-based reason and an overall distance insight. State the actual distance and deviation from the target. Mention calibrated loops, trimmed out-and-back distances, supplied backtracking and generationNote relaxations when present. Exact-distance geometry does not imply an exact duration.',
    'Do not infer road quality, safety, scenery, shade, accessibility, or a feature absent from the supplied facts.',
    JSON.stringify(candidateData),
  ].join('\n');

  const { text } = await generateJson(prompt, {
    systemInstruction: 'Rank and explain only the supplied valid candidates. Return the required JSON object.',
    temperature: 0,
    maxTokens: 1600,
    timeoutMs: 2700,
    maxRetries: 0,
  }, 'route_candidate_evaluation', 'route_candidate_evaluation', routeCandidateEvaluationSchema);
  const comparison = parseModelResponse(text, routeCandidateEvaluationValidator);
  const parsed = { ...comparison, rankedRouteIds: comparison.rankedIds, distanceInsight: comparison.comparisonInsight };
  const expectedIds = new Set(candidates.map((candidate) => candidate.id));
  const returnedIds = new Set(parsed.rankedRouteIds);
  if (
    parsed.rankedRouteIds.length !== candidates.length ||
    returnedIds.size !== candidates.length ||
    parsed.rankedRouteIds.some((id) => !expectedIds.has(id))
  ) {
    throw new GroqServiceError(
      'Groq returned missing, duplicate, or unknown route identifiers',
      'INVALID_RESPONSE',
      502,
    );
  }
  const reasonIds = new Set(parsed.candidateReasons.map((item) => item.routeId));
  if (
    parsed.candidateReasons.length !== candidates.length ||
    reasonIds.size !== candidates.length ||
    parsed.candidateReasons.some((item) => !expectedIds.has(item.routeId))
  ) {
    usageMetrics.failedRequests++;
    throw new GroqServiceError(
      'Groq returned missing, duplicate, or unknown route explanations',
      'INVALID_RESPONSE',
      502,
    );
  }
  return parsed;
}

export async function suggestCandidateAdjustments(
  activityType: string,
  targetDistanceKm: number,
  maximumDeviationKm: number,
  candidateDistancesKm: number[],
): Promise<RouteCandidateAdjustment> {
  const prompt = [
    `The Valhalla-backed ${activityType} generator needs at least three distinct candidates within ${maximumDeviationKm} km of the ${targetDistanceKm} km target.`,
    `Actual returned candidate distances in km: ${JSON.stringify(candidateDistancesKm.slice(0, 8))}.`,
    'Choose zero, one, or two additional route construction scale factors from exactly 0.5, 0.75, 0.9, 1.1, 1.25, and 1.5.',
    'Select scales that may produce a closer network-routed route. These are only waypoint-generation hints; Valhalla will calculate and validate every route.',
    'Explain the mismatch without claiming what caused it, and suggest practical alternatives if the target remains unavailable.',
  ].join('\n');
  const { text } = await generateJson(prompt, {
    systemInstruction: 'Choose only from allowed scale values. Never create coordinates or claim a route exists. Return concise JSON.',
    temperature: 0,
    maxTokens: 500,
    timeoutMs: 1100,
    maxRetries: 0,
  }, 'candidate_adjustment', 'candidate_adjustment', candidateAdjustmentSchema);
  return parseModelResponse(text, candidateAdjustmentValidator);
}

export async function explainUnavailableDistance(
  activityType: string,
  targetDistanceKm: number,
  maximumDeviationKm: number,
  candidateDistancesKm: number[],
): Promise<UnavailableDistanceExplanation> {
  const prompt = [
    `The Valhalla-backed ${activityType} generator found no candidate within ${maximumDeviationKm} km of the ${targetDistanceKm} km target.`,
    `Actual returned candidate distances in km: ${JSON.stringify(candidateDistancesKm.slice(0, 8))}.`,
    'Explain why no candidate satisfied the target distance tolerance using only the actual candidate distances provided.',
    'Do not invent geographic facts, road names, or locations.',
    'Provide concise practical suggestions for the user (e.g. adjust target distance or loop preference).',
  ].join('\n');

  const { text } = await generateJson(
    prompt,
    {
      systemInstruction: 'Explain distance unavailability concisely based only on measured distances. Return JSON.',
      temperature: 0,
      maxTokens: 400,
    },
    'unavailable_distance_explanation',
    'unavailable_distance_explanation',
    unavailableDistanceSchema,
  );

  return parseModelResponse(text, unavailableDistanceValidator);
}

/**
 * Compatibility helper for callers that need only route IDs.
 */
export async function rankRouteCandidateIds(
  activityType: string,
  targetDistanceKm: number,
  preferLoop: boolean,
  candidates: RouteCandidateForRanking[],
): Promise<string[]> {
  const evaluation = await evaluateRouteCandidates(
    activityType,
    targetDistanceKm,
    { preferLoop },
    candidates,
  );
  return evaluation.rankedRouteIds;
}

/**
 * Generate AI-powered fitness insights from the user's activity history.
 */
export async function getFitnessInsights(
  activities: ActivitySummary[],
): Promise<FitnessInsightsResult> {
  const prompt = buildFitnessInsightsPrompt(activities);
  const { text } = await generateJson(prompt, {
    systemInstruction: SYSTEM_INSTRUCTION,
    temperature: 0.7,
    maxTokens: 2048,
  }, 'fitness_insights', 'fitness_insights', fitnessInsightsJsonSchema);
  const parsed = parseModelResponse(text, fitnessInsightsResultValidator);
  return {
    ...parsed,
    weeklyStats: calculateWeeklyStats(activities),
  };
}

/**
 * Quick connectivity check — returns true if Groq responds to a trivial prompt.
 */
export async function checkHealth(): Promise<{ ok: boolean; model: string; error?: string }> {
  try {
    await generateJson('Respond with a JSON object containing {"status":"ok"}.', {
      systemInstruction: 'Return only valid JSON.',
      temperature: 0,
      maxTokens: 16,
    }, 'health_check', 'health_check', {
      type: 'object',
      properties: { status: { type: 'string', enum: ['ok'] } },
      required: ['status'],
      additionalProperties: false,
    });
    return { ok: true, model: MODEL };
  } catch (error) {
    const msg = error instanceof GroqServiceError ? error.message : 'Groq request failed';
    return { ok: false, model: MODEL, error: msg };
  }
}
