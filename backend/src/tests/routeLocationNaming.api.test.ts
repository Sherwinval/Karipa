import express from 'express';
import request from 'supertest';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({ generate: vi.fn(), rank: vi.fn() }));
vi.mock('../lib/prisma.js', () => ({ prisma: {} }));
vi.mock('../services/routingService.js', async importOriginal => ({
  ...await importOriginal<typeof import('../services/routingService.js')>(),
  generateCandidateRoutes: mocks.generate,
}));
vi.mock('../services/routeRankingService.js', () => ({ rankCandidateRoutes: mocks.rank }));
import { routeRouter } from '../routes/routes.js';
const app = express(); app.use(express.json()); app.use('/api/routes', routeRouter);

beforeEach(() => {
  vi.stubEnv('ORS_API_KEY', 'test-ors-key');
  vi.stubEnv('ORS_BASE_URL', 'https://api.heigit.org/openrouteservice');
  vi.stubEnv('GROQ_ENABLED', 'false');
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.resetAllMocks(); });

it('returns verified location names through generation without changing ranked metadata or geometry', async () => {
  const ranked = ['b', 'a'].map((id, index) => ({
    id, name: 'Loop route', rank: index + 1, isTopRecommendation: index === 0,
    provider: 'ors', activityType: 'running', score: 95 - index,
    distanceKm: 5, distanceMeters: 5000, durationSeconds: 1800, targetDistanceKm: 5,
    absoluteDistanceDeviationKm: 0, rankingSource: 'deterministic_fallback',
    geometry: { type: 'LineString', coordinates: [[121.148, 14.082],
      [121.15 + index / 100, 14.09], [121.17, 14.08], [121.148, 14.082]] },
    features: { isLoop: true, isClosedLoop: true, distanceDeltaKm: 0, roadTypes: [] },
  }));
  mocks.generate.mockResolvedValue(ranked);
  mocks.rank.mockResolvedValue(ranked);
  const fetchMock = vi.fn(async () => new Response(JSON.stringify({ features: [
    { properties: { layer: 'street', name: 'Sample Avenue', distance: 0.067 } },
  ] })));
  vi.stubGlobal('fetch', fetchMock);

  const result = await request(app).post('/api/routes/generate').send({
    activity: 'running', targetDistanceKm: 5, preferences: {},
    startLocation: { latitude: 14.082, longitude: 121.148 },
  });
  expect(result.status).toBe(200);
  expect(result.body.routes.map((r: { name: string }) => r.name).sort())
    .toEqual(['Near Sample Avenue Loop A', 'Near Sample Avenue Loop B']);
  expect(result.body.routes.map(({ name, ...r }: { name: string }) => r))
    .toEqual(ranked.map(({ name, ...r }) => r));
  expect(result.body.meta.rankedIds).toEqual(['b', 'a']);
  expect(ranked.every(r => r.name === 'Loop route')).toBe(true);
  expect(fetchMock).toHaveBeenCalledTimes(1);
});
