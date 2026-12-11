import { beforeEach, afterEach, describe, expect, it, vi } from 'vitest';
import { rankCandidateRoutes, type RouteCandidateRanker } from '../services/routeRankingService.js';
import {
  getMaximumDistanceDeviationKm,
  validateAndDeduplicateCandidateRoutes,
  type CandidateRoute,
} from '../services/routingService.js';
import type {
  RouteCandidateEvaluation,
  RouteCandidateForRanking,
  RoutePreferencesForEvaluation,
} from '../services/groqService.js';

let geometryCounter = 0;
const originalMaximumDeviation = process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
const originalAiRankingEnabled = process.env.AI_ROUTE_RANKING_ENABLED;
const originalValhallaBaseUrl = process.env.VALHALLA_BASE_URL;

beforeEach(() => { vi.stubEnv('ROUTING_PROVIDER', 'valhalla'); });

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.useRealTimers();
  if (originalMaximumDeviation === undefined) {
    delete process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
  } else {
    process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = originalMaximumDeviation;
  }
  if (originalAiRankingEnabled === undefined) {
    delete process.env.AI_ROUTE_RANKING_ENABLED;
  } else {
    process.env.AI_ROUTE_RANKING_ENABLED = originalAiRankingEnabled;
  }
  if (originalValhallaBaseUrl === undefined) {
    delete process.env.VALHALLA_BASE_URL;
  } else {
    process.env.VALHALLA_BASE_URL = originalValhallaBaseUrl;
  }
});

function route(
  id: string,
  distanceKm: number,
  options: { isLoop?: boolean; majorRoadRatio?: number; coordinates?: [number, number][] } = {}
): CandidateRoute {
  const longitudeOffset = geometryCounter++ / 1000;

  return {
    id,
    name: id,
    activityType: 'running',
    distanceKm,
    distanceMeters: distanceKm * 1000,
    durationSeconds: Math.round(distanceKm * 360),
    geometry: {
      type: 'LineString',
      coordinates: options.coordinates ?? [
        [120 + longitudeOffset, 14.5],
        [120.01 + longitudeOffset, 14.51],
        [120.02 + longitudeOffset, 14.52],
      ],
    },
    features: {
      distanceDeltaKm: 0,
      isLoop: options.isLoop ?? false,
      sidewalkRatio: 0.8,
      majorRoadRatio: options.majorRoadRatio ?? 0.1,
      cyclingLaneRatio: 0.5,
      roadTypes: ['Residential'],
    },
  };
}

function candidateEvaluation(ids: string[]): RouteCandidateEvaluation {
  return {
    rankedRouteIds: ids,
    candidateReasons: ids.map((routeId) => ({ routeId, reason: `Reason for ${routeId}.` })),
    distanceInsight: 'Candidates are compared by their routed distances.',
  };
}

describe('route distance validation', () => {
  it.each([true, false])('rejects forbidden road types before deduplication for loops=%s', isLoop => {
    const safe = route('safe', 5, { isLoop });
    const unsafe = ['motorway', 'motorway_link', 'Expressway', 'Tollway', 'Skyway'].map((roadType, index) => ({
      ...safe, id: `unsafe-${index}`, features: { ...safe.features, roadTypes: [roadType] },
    }));
    expect(validateAndDeduplicateCandidateRoutes([...unsafe, safe], 5).map(item => item.id)).toEqual(['safe']);
  });

  it('keeps regular arterial, primary and secondary roads eligible', () => {
    const safe = route('city', 5);
    safe.features.roadTypes = ['primary', 'secondary', 'arterial'];
    expect(validateAndDeduplicateCandidateRoutes([safe], 5)).toHaveLength(1);
  });

  it('never sends unsafe candidates to AI ranking when avoidance is disabled', async () => {
    const unsafe = route('unsafe', 5);
    unsafe.features.roadTypes = ['motorway_link'];
    const aiRanker = vi.fn();
    expect(await rankCandidateRoutes('cycling', 5, { avoidMajorRoads: false }, [unsafe], aiRanker)).toEqual([]);
    expect(aiRanker).not.toHaveBeenCalled();
    vi.stubEnv('AI_ROUTE_RANKING_ENABLED', 'false');
    expect(await rankCandidateRoutes('running', 5, { avoidMajorRoads: false }, [unsafe])).toEqual([]);
  });

  it('scales preferred and fallback distance ranges with the target', () => {
    delete process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
    expect(getMaximumDistanceDeviationKm(7.5)).toBe(0.30);
    expect(getMaximumDistanceDeviationKm(7.5, true)).toBe(2.25);
    expect(getMaximumDistanceDeviationKm(1)).toBe(0.04);
  });
  it('applies the documented default distance tolerance', () => {
    delete process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
    const candidates = [route('near', 10.1), route('far', 17)];

    expect(validateAndDeduplicateCandidateRoutes(candidates, 10, { enforceDistanceTolerance: true }).map((item) => item.id))
      .toEqual(['near']);
  });

  it('allows an explicitly tighter distance tolerance', () => {
    process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = '0.2';
    const candidates = [route('within', 10.2), route('outside', 10.21)];

    expect(validateAndDeduplicateCandidateRoutes(candidates, 10, { enforceDistanceTolerance: true }).map((item) => item.id))
      .toEqual(['within']);
  });

  it('uses the routing-engine distance instead of the supplied display distance', () => {
    process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = '6';
    const candidate = { ...route('authoritative', 8), distanceKm: 13 };

    expect(validateAndDeduplicateCandidateRoutes([candidate], 10)[0].distanceKm).toBe(8);
    expect(validateAndDeduplicateCandidateRoutes([candidate], 14)[0].distanceKm).toBe(8);
  });

  it('rejects malformed, discontinuous, and substantially duplicate route geometries', () => {
    const valid = route('valid', 5);
    const duplicate = {
      ...route('duplicate', 5),
      geometry: valid.geometry,
    };
    const malformed = {
      ...route('malformed', 5),
      geometry: { type: 'LineString' as const, coordinates: [[181, 14], [182, 14]] as [number, number][] },
    };
    const stationary = {
      ...route('stationary', 5),
      geometry: { type: 'LineString' as const, coordinates: [[120, 14], [120, 14]] as [number, number][] },
    };
    const duplicatePoint = {
      ...route('duplicate-point', 5),
      geometry: {
        type: 'LineString' as const,
        coordinates: [[120, 14], [120, 14], [120.02, 14]] as [number, number][],
      },
    };
    const largeJump = {
      ...route('large-jump', 5),
      geometry: { type: 'LineString' as const, coordinates: [[120, 14], [121, 14]] as [number, number][] },
    };

    expect(validateAndDeduplicateCandidateRoutes([
      valid,
      duplicate,
      malformed,
      stationary,
      duplicatePoint,
      largeJump,
    ], 5).map((item) => item.id))
      .toEqual(['valid']);
  });

  it('handles short targets and filters routes using the configured tolerance', () => {
    delete process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
    expect(validateAndDeduplicateCandidateRoutes([route('short', 0.4)], 0.5)).toHaveLength(1);
    expect(validateAndDeduplicateCandidateRoutes([route('far', 17.99)], 20, { enforceDistanceTolerance: true })).toHaveLength(0);

    process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = '1';
    expect(validateAndDeduplicateCandidateRoutes([route('outside', 17.99)], 20, { enforceDistanceTolerance: true })).toEqual([]);
  });

  it('rejects duplicate candidate identifiers', () => {
    const first = route('same-id', 5);
    const duplicate = { ...route('same-id', 5), name: 'duplicate identifier' };

    expect(validateAndDeduplicateCandidateRoutes([first, duplicate], 5).map((item) => item.name))
      .toEqual(['same-id']);
  });
});

describe('route ranking', () => {
  it('balances distance and preference evidence without excluding valid routes', async () => {
    process.env.AI_ROUTE_RANKING_ENABLED = 'false';
    const closest = route('closest', 9.9, { isLoop: false, majorRoadRatio: 0.9 });
    const preferredButFarther = route('preferred', 10.4, { isLoop: true, majorRoadRatio: 0 });
    const outOfRange = route('excluded', 12.01);

    const ranked = await rankCandidateRoutes(
      'running',
      10,
      { preferLoop: true, avoidMajorRoads: true },
      [preferredButFarther, outOfRange, closest]
    );

    expect(ranked.map((item) => item.id)).toEqual(['preferred', 'closest', 'excluded']);
    expect(ranked[0].distanceKm).toBeCloseTo(10.4);
    expect(ranked[0].absoluteDistanceDeviationKm).toBeCloseTo(0.4);
    expect(ranked[0].percentageDistanceDeviation).toBeCloseTo(4);
    expect(ranked[0].rank).toBe(1);
    expect(ranked[0].isTopRecommendation).toBe(true);
  });

  it('changes preference ordering when selected preferences change', async () => {
    process.env.AI_ROUTE_RANKING_ENABLED = 'false';
    const loop = route('loop', 5, { isLoop: true });
    const direct = route('direct', 5, { isLoop: false });

    const loopPreferred = await rankCandidateRoutes('running', 5, { preferLoop: true }, [direct, loop]);
    const noLoopPreference = await rankCandidateRoutes('running', 5, { preferLoop: false }, [direct, loop]);

    expect(loopPreferred[0].id).toBe('loop');
    expect(noLoopPreference[0].id).toBe('direct');
  });

  it('uses AI to rank all validated routes and labels the ranking source', async () => {
    process.env.AI_ROUTE_RANKING_ENABLED = 'true';
    const routes = [route('alpha', 5), route('beta', 5.02)];
    const aiRanker = vi.fn(async (
      _activity: string,
      _targetDistance: number,
      _preferences: RoutePreferencesForEvaluation,
      _candidates: RouteCandidateForRanking[],
    ) => candidateEvaluation(['beta', 'alpha']));
    const ranked = await rankCandidateRoutes(
      'running',
      5,
      {},
      routes,
      aiRanker,
    );

    expect(aiRanker).toHaveBeenCalledTimes(1);
    expect(aiRanker.mock.calls[0][3].map(({ id }) => id)).toEqual(['alpha', 'beta']);
    expect(ranked.map(({ id }) => id)).toEqual(['beta', 'alpha']);
    expect(ranked.every(({ rankingSource }) => rankingSource === 'groq')).toBe(true);
  });

  it('uses the AI ranker when the setting is omitted', async () => {
    delete process.env.AI_ROUTE_RANKING_ENABLED;
    const ranked = await rankCandidateRoutes(
      'running',
      5,
      {},
      [route('alpha', 5), route('beta', 5.02)],
      async () => candidateEvaluation(['beta', 'alpha']),
    );

    expect(ranked.map(({ id }) => id)).toEqual(['beta', 'alpha']);
    expect(ranked.every(({ rankingSource }) => rankingSource === 'groq')).toBe(true);
  });

  it('honors a valid AI comparison order across different distances', async () => {
    delete process.env.AI_ROUTE_RANKING_ENABLED;
    const aiRanker = vi.fn(async (
      _activity: string,
      _targetDistance: number,
      _preferences: RoutePreferencesForEvaluation,
      _candidates: RouteCandidateForRanking[],
    ) => candidateEvaluation(['farther', 'nearby', 'nearest']));
    const ranked = await rankCandidateRoutes(
      'running',
      5,
      {},
      [route('nearest', 5), route('nearby', 5.02), route('farther', 5.2)],
      aiRanker,
    );

    expect(aiRanker).toHaveBeenCalledTimes(1);
    expect(aiRanker.mock.calls[0][3].map(({ id }) => id)).toEqual(['nearest', 'nearby', 'farther']);
    expect(ranked.map(({ id }) => id)).toEqual(['farther', 'nearby', 'nearest']);
    expect(ranked.every(({ rankingSource }) => rankingSource === 'groq')).toBe(true);
  });

  it('uses deterministic fallback when the ranking toggle is explicitly disabled', async () => {
    process.env.AI_ROUTE_RANKING_ENABLED = 'false';
    let aiCalled = false;
    const ranked = await rankCandidateRoutes(
      'running',
      5,
      {},
      [route('alpha', 5), route('beta', 5)],
      async () => {
        aiCalled = true;
        return candidateEvaluation(['beta', 'alpha']);
      },
    );

    expect(aiCalled).toBe(false);
    expect(ranked.map(({ id }) => id)).toEqual(['alpha', 'beta']);
    expect(ranked.every(({ rankingSource }) => rankingSource === 'deterministic_fallback')).toBe(true);
  });

  it('uses deterministic ranking when Groq is unavailable', async () => {
    process.env.AI_ROUTE_RANKING_ENABLED = 'true';
    delete process.env.GROQ_API_KEY;
    const ranked = await rankCandidateRoutes(
      'running',
      5,
      {},
      [route('alpha', 5), route('beta', 5.02)],
    );

    expect(ranked.map(({ id }) => id)).toEqual(['alpha', 'beta']);
    expect(ranked.every(({ rankingSource }) => rankingSource === 'deterministic_fallback')).toBe(true);
  });

  const failingRankers: [string, RouteCandidateRanker][] = [
    ['throws', async () => { throw new Error('service unavailable'); }],
    ['returns an unknown identifier', async () => candidateEvaluation(['missing', 'alpha'])],
    ['returns duplicate identifiers', async () => candidateEvaluation(['alpha', 'alpha'])],
    ['omits a candidate', async () => candidateEvaluation(['alpha'])],
  ];

  it.each(failingRankers)('uses deterministic fallback when AI %s', async (_scenario, aiRanker) => {
    process.env.AI_ROUTE_RANKING_ENABLED = 'true';
    const routes = [route('alpha', 5), route('beta', 5)];
    const ranked = await rankCandidateRoutes('running', 5, {}, routes, aiRanker);

    expect(ranked.map(({ id }) => id)).toEqual(['alpha', 'beta']);
    expect(ranked.every(({ rankingSource }) => rankingSource === 'deterministic_fallback')).toBe(true);
  });
});
