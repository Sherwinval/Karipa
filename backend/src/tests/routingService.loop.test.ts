import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../services/openRouteService.js', () => ({ generateOrsCandidateRoutes: vi.fn() }));
vi.mock('../services/valhallaCandidates.js', () => ({ generateValhallaCandidateRoutes: vi.fn(async () => []) }));
vi.mock('../config/routing.js', () => ({ getRoutingConfig: () => ({}) }));

import { generateOrsCandidateRoutes } from '../services/openRouteService.js';
import { generateCandidateRoutes, type CandidateRoute } from '../services/routingService.js';
import { RoutingServiceError } from '../services/routingErrors.js';

const LAT0 = 14.2;
const LON0 = 121.15;
const DLAT_1KM = 0.009;
const DLON_1KM = 0.009 / Math.cos((LAT0 * Math.PI) / 180);
const start = { latitude: LAT0, longitude: LON0 };

function candidate(id: string, coordinates: [number, number][], distanceMeters: number): CandidateRoute {
  return {
    id,
    name: id,
    activityType: 'running',
    provider: 'ors',
    distanceKm: distanceMeters / 1000,
    distanceMeters,
    durationSeconds: 1800,
    geometry: { type: 'LineString', coordinates },
    // Providers often report isLoop: true for any route that ends where it began.
    features: { distanceDeltaKm: 0, isLoop: true, roadTypes: [] },
  };
}

// About 5 km each.
const outAndBack = candidate(
  'ors-out-and-back',
  [[LON0, LAT0], [LON0 + 2.5 * DLON_1KM, LAT0], [LON0, LAT0]],
  5000,
);
const squareLoop = candidate(
  'ors-square-loop',
  [
    [LON0, LAT0],
    [LON0 + 1.25 * DLON_1KM, LAT0],
    [LON0 + 1.25 * DLON_1KM, LAT0 + 1.25 * DLAT_1KM],
    [LON0, LAT0 + 1.25 * DLAT_1KM],
    [LON0, LAT0],
  ],
  5000,
);

const ors = vi.mocked(generateOrsCandidateRoutes);

describe('generateCandidateRoutes loop handling', () => {
  beforeEach(() => ors.mockReset());

  it.each([true, false])('tries fresh seeds after all primary routes fail safety with preferLoop=%s', async preferLoop => {
    ors.mockRejectedValueOnce(new RoutingServiceError('Forbidden road', 422, 'UNSAFE_ROAD', 'ors'))
      .mockResolvedValue([squareLoop]);
    const routes = await generateCandidateRoutes('running', 5, { preferLoop, avoidMajorRoads: false }, start);
    expect(routes.map(route => route.id)).toEqual(['ors-square-loop']);
    expect(ors.mock.calls[1][4]?.seedOffset).toBe(8);
  });

  it('drops an out-and-back route when a real loop is available', async () => {
    ors.mockResolvedValue([outAndBack, squareLoop]);
    const routes = await generateCandidateRoutes('running', 5, { preferLoop: true }, start);
    expect(routes.map(route => route.id)).toEqual(['ors-square-loop']);
    expect(routes[0].features.isClosedLoop).toBe(true);
    expect(routes[0].features.retraceRatio).toBeLessThan(0.05);
  });

  it('keeps the requested distance for the loops it returns', async () => {
    ors.mockResolvedValue([outAndBack, squareLoop]);
    const [route] = await generateCandidateRoutes('running', 5, { preferLoop: true }, start);
    expect(Math.abs(route.distanceKm - 5)).toBeLessThanOrEqual(0.3);
  });

  it('never presents an out-and-back route as a loop when no real loop exists', async () => {
    ors.mockResolvedValue([outAndBack]);
    const routes = await generateCandidateRoutes('running', 5, { preferLoop: true }, start);
    expect(routes).toHaveLength(1);
    expect(routes[0].features.isClosedLoop).toBe(false);
    expect(routes[0].features.isLoop).toBe(false);
    expect(routes[0].features.retraceRatio).toBeGreaterThan(0.9);
    expect(routes[0].generationNote).toContain('No closed loop was found nearby');
  });

  it('retries ORS with loop preference still on before giving up', async () => {
    ors.mockResolvedValue([outAndBack]);
    await generateCandidateRoutes('running', 5, { preferLoop: true }, start);
    const retry = ors.mock.calls.find(call => call[4]?.passId === 'loop-retry');
    expect(retry?.[2].preferLoop).toBe(true);
  });

  it('leaves behavior alone when loop preference is off', async () => {
    ors.mockResolvedValue([outAndBack]);
    const routes = await generateCandidateRoutes('running', 5, { preferLoop: false }, start);
    expect(routes[0].features.isClosedLoop).toBeUndefined();
    expect(routes[0].generationNote).not.toContain('No closed loop was found nearby');
  });
});
