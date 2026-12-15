import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
import { evaluateRouteCandidates } from '../services/groqService.js';
import type { CandidateRoute } from '../services/routingService.js';
import * as fallback from '../services/routeRankingFallback.js';

function candidate(id: string, distanceKm: number, isLoop = true): CandidateRoute {
  const offset = id.charCodeAt(0) / 100;
  return {
    id, name: id, activityType: 'running', provider: id === 'a' ? 'ors' : 'valhalla',
    distanceKm, distanceMeters: distanceKm * 1000, durationSeconds: 1800,
    geometry: { type: 'LineString', coordinates: [[offset, 0], [offset + .01, 0],
      [offset + .01, .01], [offset, .01], [offset, 0]] },
    features: { isLoop, distanceDeltaKm: Math.abs(distanceKm - 5), roadTypes: [] },
    preferenceMetadata: { dynamicCosting: true, backtrackingRatio: 0, avoidHills: true, avoidedFeatures: ['steps'] },
  };
}

const candidates = [candidate('a', 5), candidate('b', 5.02), candidate('c', 5.1)];
const comparison = {
  rankedIds: ['c', 'b', 'a'],
  overallInsight: 'C applies hill avoidance; A is closest to target.',
  routeReasons: ['a', 'b', 'c'].map(routeId => ({ routeId, reason: `${routeId} comparative trade-off.` })),
};
function reply(value = comparison): Response {
  return new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify(value) } }] }));
}

beforeEach(() => {
  vi.stubEnv('GROQ_API_KEY', 'test-key');
  vi.stubEnv('GROQ_ENABLED', 'true');
  vi.stubEnv('AI_ROUTE_RANKING_ENABLED', 'true');
});
afterEach(() => { vi.restoreAllMocks(); vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.useRealTimers(); });

describe('primary Groq route comparison', () => {
  it('uses the complete AI order, summary, and reasons without deterministic prescoring', async () => {
    const fallbackSpy = vi.spyOn(fallback, 'rankDeterministically');
    const fetchMock = vi.fn(async (_url: unknown, init?: RequestInit) => {
      const body = JSON.parse(String(init?.body));
      expect(body.response_format.json_schema.name).toBe('route_candidate_evaluation');
      expect(body.max_tokens).toBeGreaterThanOrEqual(3000);
      const prompt = body.messages.at(-1).content;
      const facts = JSON.parse(prompt.split('\n').at(-1));
      expect(facts.map((route: { id: string }) => route.id)).toEqual(['a', 'b', 'c']);
      expect(facts.every((route: object) => !('baselineScore' in route))).toBe(true);
      expect(facts[0]).toMatchObject({ provider: 'ors', durationSeconds: 1800,
        distanceKm: 5, targetDistanceKm: 5, distanceDeviationKm: 0, isLoop: true, retraceRatio: 0 });
      expect(prompt).toContain('quiet shaded streets');
      expect(prompt).toContain('"preferLoop":true');
      expect(prompt).toContain('"avoidHills":true');
      expect(prompt).not.toContain('"coordinates"');
      expect(prompt).not.toContain('"avoidedFeatures"');
      expect(prompt).toContain('at most 180 characters');
      expect(prompt).toContain('overallInsight to 240 characters');
      return reply();
    });
    vi.stubGlobal('fetch', fetchMock);
    const result = await rankCandidateRoutes('running', 5, { preferLoop: true, avoidHills: true },
      candidates, undefined, 'quiet shaded streets');
    expect(result.map(route => route.id)).toEqual(comparison.rankedIds);
    expect(result[0]).toMatchObject({ rank: 1, isTopRecommendation: true,
      rankingSource: 'groq', overallInsight: comparison.overallInsight, reasoning: 'c comparative trade-off.' });
    expect(result[0].geometry).toEqual(candidates[2].geometry);
    expect(result[0].durationSeconds).toBe(1800);
    expect(fallbackSpy).not.toHaveBeenCalled();
  });

  it.each([
    { finishReason: 'length', content: '{"rankedIds":["a"', outputTokens: 3000, error: 'Groq returned invalid JSON' },
    { finishReason: 'stop', content: '{"rankedIds":[]}', outputTokens: 125,
      error: 'Groq returned data that does not match the expected response format' },
    { finishReason: 'length', content: null, outputTokens: 3000,
      error: 'Groq reached its completion token limit before returning JSON' },
  ])('logs $finishReason and the validation error for $content', async ({ finishReason, content, outputTokens, error }) => {
    const warnings = vi.spyOn(console, 'warn').mockImplementation(() => {});
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({
      choices: [{ finish_reason: finishReason, message: { content } }],
      usage: { prompt_tokens: 300, completion_tokens: outputTokens },
    }))));
    const result = await rankCandidateRoutes('running', 5, {}, candidates);
    expect(result[0].rankingSource).toBe('deterministic_fallback');
    const diagnostic = warnings.mock.calls.map(([line]) => line).find(line => line.startsWith('{'));
    expect(JSON.parse(diagnostic ?? '{}')).toMatchObject({
      operation: 'route_candidate_evaluation', errorCode: 'INVALID_RESPONSE', finish_reason: finishReason, error,
      ...(content !== null ? { outputTokens } : {}),
      ...(finishReason === 'stop' ? { issues: expect.arrayContaining([expect.objectContaining({ path: ['overallInsight'] })]) } : {}),
    });
  });

  it('enables comparison by default when both flags are absent', async () => {
    delete process.env.GROQ_ENABLED;
    delete process.env.AI_ROUTE_RANKING_ENABLED;
    vi.stubGlobal('fetch', vi.fn(async () => reply()));
    expect((await rankCandidateRoutes('running', 5, {}, candidates))[0].rankingSource).toBe('groq');
  });

  it('compares all five validated candidates, including a wider-distance alternative', async () => {
    const pool = [...candidates, candidate('d', 5.15), candidate('e', 6)];
    vi.stubGlobal('fetch', vi.fn(async () => reply({ ...comparison,
      rankedIds: ['e', 'd', 'c', 'b', 'a'],
      routeReasons: pool.map(({ id }) => ({ routeId: id, reason: `${id} trade-off` })),
    })));
    expect((await rankCandidateRoutes('running', 5, {}, pool)).map(route => route.id))
      .toEqual(['e', 'd', 'c', 'b', 'a']);
  });

  it.each([
    { ...comparison, rankedIds: ['unknown', 'b', 'a'] },
    { ...comparison, rankedIds: ['a', 'a', 'b'] },
    { ...comparison, rankedIds: ['a', 'b'] },
    { ...comparison, routeReasons: comparison.routeReasons.slice(1) },
    { ...comparison, coordinates: [[0, 0]] },
  ])('rejects malformed comparison output and uses fallback', async invalid => {
    vi.stubGlobal('fetch', vi.fn(async () => reply(invalid)));
    const result = await rankCandidateRoutes('running', 5, {}, candidates);
    expect(result.every(route => route.rankingSource === 'deterministic_fallback')).toBe(true);
    expect(result[0].id).toBe('a');
  });

  it('rejects any non-loop ahead of a valid loop, including below the top position', async () => {
    const pool = [candidates[0], candidate('b', 5.02, false), candidates[2]];
    vi.stubGlobal('fetch', vi.fn(async () => reply({ ...comparison, rankedIds: ['a', 'b', 'c'] })));
    const result = await rankCandidateRoutes('running', 5, { preferLoop: true }, pool);
    expect(result.map(route => route.id)).toEqual(['a', 'c', 'b']);
    expect(result[0].rankingSource).toBe('deterministic_fallback');
  });

  it('enforces the loop invariant inside the Groq service too', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => reply()));
    await expect(evaluateRouteCandidates('running', 5, { preferLoop: true }, candidates.map(route => ({
      id: route.id, distanceKm: route.distanceKm, absoluteDeviationKm: 0,
      isLoop: route.id !== 'c',
    })))).rejects.toMatchObject({ code: 'INVALID_RESPONSE' });
  });

  it.each(['GROQ_ENABLED', 'AI_ROUTE_RANKING_ENABLED', 'GROQ_API_KEY'])('falls back when %s is disabled or missing', async key => {
    vi.stubEnv(key, key === 'GROQ_API_KEY' ? '' : 'false');
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    const result = await rankCandidateRoutes('running', 5, {}, candidates);
    expect(result[0].rankingSource).toBe('deterministic_fallback');
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it.each(['network', '5xx'])('retries one transient %s error after 200ms', async error => {
    vi.useFakeTimers();
    const fetchMock = vi.fn().mockImplementationOnce(async () => {
      if (error === 'network') throw new TypeError('fetch failed');
      return new Response('{}', { status: 503 });
    }).mockImplementationOnce(async () => reply());
    vi.stubGlobal('fetch', fetchMock);
    const pending = rankCandidateRoutes('running', 5, {}, candidates);
    await vi.advanceTimersByTimeAsync(199);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(1);
    expect((await pending)[0].rankingSource).toBe('groq');
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it.each(['fetch', 'body'])('falls back at 4500ms for a stalled %s', async stage => {
    vi.useFakeTimers();
    vi.stubGlobal('fetch', vi.fn(() => stage === 'fetch' ? new Promise(() => {}) :
      Promise.resolve({ ok: true, json: () => new Promise(() => {}) })));
    let finished = false;
    const pending = rankCandidateRoutes('running', 5, {}, candidates).then(result => {
      finished = true;
      return result;
    });
    await vi.advanceTimersByTimeAsync(4499);
    expect(finished).toBe(false);
    await vi.advanceTimersByTimeAsync(1);
    expect((await pending)[0].rankingSource).toBe('deterministic_fallback');
    expect(vi.getTimerCount()).toBe(0);
  });

  it.each([401, 429, 503])('bounds failed HTTP %s comparisons and falls back', async status => {
    const fetchMock = vi.fn(async () => new Response('{}', { status }));
    vi.stubGlobal('fetch', fetchMock);
    expect((await rankCandidateRoutes('running', 5, {}, candidates))[0].rankingSource)
      .toBe('deterministic_fallback');
    expect(fetchMock).toHaveBeenCalledTimes(status === 503 ? 2 : 1);
  });

  it('includes retry delay in the total budget and leaves no pending retry', async () => {
    vi.useFakeTimers();
    const fetchMock = vi.fn(() => new Promise<Response>((_resolve, reject) => {
      setTimeout(() => reject(new TypeError('fetch failed')), 4400);
    }));
    vi.stubGlobal('fetch', fetchMock);
    const pending = rankCandidateRoutes('running', 5, {}, candidates);
    await vi.advanceTimersByTimeAsync(4500);
    expect((await pending)[0].rankingSource).toBe('deterministic_fallback');
    expect(fetchMock).toHaveBeenCalledOnce();
    expect(vi.getTimerCount()).toBe(0);
  });
});
