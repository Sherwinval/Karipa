import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import request from 'supertest';
import { generateCandidateRoutes } from '../services/routingService.js';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
import { destinationCoordinate, type Coordinate } from '../services/routeAccuracy.js';
import { geometryDistanceKm, geometriesOverlap } from '../services/routingGeometry.js';
import { getRoutingConfig, validateRoutingConfig } from '../config/routing.js';
import { routeRouter } from '../routes/routes.js';

const origin: Coordinate = [0, 0];
const start = { longitude: 0, latitude: 0 };
let instance = 0;
beforeEach(() => {
  vi.stubEnv('ORS_BASE_URL', 'http://ors.test');
  vi.stubEnv('ORS_API_KEY', `test-ors-${instance}`);
  vi.stubEnv('VALHALLA_BASE_URL', `http://valhalla.test/${++instance}`);
  vi.stubEnv('GROQ_ENABLED', 'true');
  vi.stubEnv('GROQ_API_KEY', 'test-key');
  vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '');
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.useRealTimers(); });

function loop(distance: number, bearing: number): Coordinate[] {
  const side = distance / 4;
  const a = destinationCoordinate(origin, side, bearing);
  const b = destinationCoordinate(a, side, bearing + 90);
  const c = destinationCoordinate(b, side, bearing + 180);
  return [origin, a, b, c, origin];
}
function encode(points: Coordinate[]): string {
  let lat = 0, lon = 0, result = '';
  for (const point of points) {
    const nextLat = Math.round(point[1] * 1e6), nextLon = Math.round(point[0] * 1e6);
    for (const delta of [nextLat - lat, nextLon - lon]) {
      let value = delta < 0 ? ~(delta << 1) : delta << 1;
      while (value >= 32) { result += String.fromCharCode((32 | (value & 31)) + 63); value >>= 5; }
      result += String.fromCharCode(value + 63);
    }
    lat = nextLat; lon = nextLon;
  }
  return result;
}

function network(mode: 'ok' | 'offline' | 'timeout' | 'body-timeout' | 'empty' | number = 'ok', duplicatePrimary = false) {
  const calls = { ors: 0, valhalla: 0, groq: 0, compared: [] as any[], preferences: {} as any };
  vi.stubGlobal('fetch', vi.fn(async (input: unknown, init?: RequestInit): Promise<Response> => {
    const url = String(input);
    if (url.includes('ors.test')) {
      calls.ors++;
      const body = JSON.parse(String(init?.body));
      expect(url).toContain('/v2/directions/foot-walking/geojson');
      expect((init?.headers as Record<string, string>).Authorization).toBeTruthy();
      let coordinates: Coordinate[];
      if (body.options.round_trip) {
        const seed = body.options.round_trip.seed;
        coordinates = loop(5, duplicatePrimary && seed <= 8 ? 0 : (seed - 1) * 90);
      } else {
        coordinates = body.coordinates;
      }
      return new Response(JSON.stringify({ type: 'FeatureCollection', features: [{
        type: 'Feature', properties: { summary: { distance: geometryDistanceKm(coordinates) * 1000, duration: 3600 },
          extras: { waycategory: { values: [[0, coordinates.length - 1, 0]] } } },
        geometry: { type: 'LineString', coordinates },
      }] }));
    }
    if (url.includes('valhalla.test')) {
      calls.valhalla++;
      if (mode === 'offline') throw new TypeError('offline');
      if (mode === 'timeout') return new Promise(() => {});
      if (mode === 'body-timeout') return { ok: true, status: 200, json: () => new Promise(() => {}) } as Response;
      if (typeof mode === 'number') return new Response('busy', { status: mode });
      if (mode === 'empty') return new Response(JSON.stringify({ trip: { legs: [] } }));
      const body = JSON.parse(String(init?.body));
      expect(body.costing_options.pedestrian).toMatchObject({ use_highways: 0, use_tolls: 0, use_hills: 0.2, sidewalk_factor: 0.5 });
      const coordinates = loop(5.1, 45 + calls.valhalla * 20);
      return new Response(JSON.stringify({ trip: { legs: [{ shape: encode(coordinates), maneuvers: [{ toll: false, highway: false }] }],
        summary: { length: geometryDistanceKm(coordinates), time: 3700 } } }));
    }
    calls.groq++;
    const body = JSON.parse(String(init?.body));
    if (body.response_format.json_schema.name === 'route_preference_interpretation') {
      return new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify({
        constraints: { preferLoop: true, avoidMajorRoads: null, preferSidewalks: null,
          preferCyclingInfrastructure: null, avoidHills: true }, unsupportedPreferences: [],
      }) } }] }));
    }
    const prompt = body.messages.at(-1).content as string;
    calls.compared = JSON.parse(prompt.split('\n').at(-1)!);
    calls.preferences = JSON.parse(prompt.split('\n').find(line => line.startsWith('Preferences: '))!.slice(13, -1));
    const ranked = [...calls.compared].sort((a, b) => Number(b.provider === 'valhalla') - Number(a.provider === 'valhalla'));
    return new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify({
      rankedIds: ranked.map(route => route.id), routeReasons: ranked.map(route => ({ routeId: route.id,
        reason: route.provider === 'valhalla' ? 'Preference costing offsets the small distance difference.' : 'ORS offers a closer target distance.' })),
      overallInsight: 'ORS offers distance accuracy; Valhalla applies sidewalk and hill preferences.',
    }) } }] }));
  }));
  return calls;
}
const preferences = { preferLoop: true, preferSidewalks: true, avoidHills: true };

describe('dual-engine route generation and comparison', () => {
  it.each([false, true])('uses the warned access fallback only when all searched directions are gated (%s)', async allGated => {
    vi.stubEnv('VALHALLA_BASE_URL', '');
    vi.stubEnv('AI_ROUTE_RANKING_ENABLED', 'false');
    vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '0.5');
    const seeds: number[] = [];
    vi.stubGlobal('fetch', vi.fn(async (_input: unknown, init?: RequestInit) => {
      const trip = JSON.parse(String(init?.body)).options.round_trip;
      if (!trip) return new Response(null, { status: 404 });
      seeds.push(trip.seed);
      const coordinates = loop(5, (trip.seed - 1) * 45);
      const privateIntervals = allGated || trip.seed < 5
        ? [[1, trip.seed === 1 ? 2 : 3, 16]] : [[0, 4, 0]];
      return new Response(JSON.stringify({ features: [{
        geometry: { type: 'LineString', coordinates },
        properties: { summary: { distance: 5000, duration: 3000 },
          extras: { waycategory: { values: [[0, 4, 0]] }, roadaccessrestrictions: { values: privateIntervals } } },
      }] }));
    }));
    const app = express();
    app.use(express.json());
    app.use('/api/routes', routeRouter);
    const result = await request(app).post('/api/routes/generate').send({
      activity: 'walking', targetDistanceKm: 5, preferences: { preferLoop: true }, startLocation: start,
    });
    expect(result.status).toBe(200);
    expect(seeds).toContain(8);
    expect(result.body.routes.every((route: { distanceKm: number }) => Math.abs(route.distanceKm - 5) <= 0.5)).toBe(true);
    if (allGated) {
      expect(seeds).toContain(16);
      expect(result.body.routes).toHaveLength(1);
      expect(result.body.routes[0].id).toMatch(/-1$/);
      expect(result.body.routes[0].fallbackNote).toContain('may require permission');
      expect(result.body.meta.fallbackNotes).toContain(result.body.routes[0].fallbackNote);
    } else {
      expect(result.body.routes.length).toBeGreaterThanOrEqual(3);
      expect(result.body.routes.every((route: { fallbackNote?: string }) => !route.fallbackNote)).toBe(true);
    }
  });

  it('compares both engines through Groq with measured traits and notes', async () => {
    const calls = network();
    const candidates = await generateCandidateRoutes('running', 5, preferences, start);
    expect(calls.ors).toBeGreaterThan(0);
    expect(calls.valhalla).toBe(4);
    expect(new Set(candidates.map(route => route.provider))).toEqual(new Set(['ors', 'valhalla']));
    expect(candidates.length).toBeGreaterThanOrEqual(3);
    expect(candidates.length).toBeLessThanOrEqual(5);
    expect(candidates.every(route => route.targetDistanceKm === 5 && route.coordinates.type === 'LineString')).toBe(true);
    const ranked = await rankCandidateRoutes('running', 5, preferences, candidates, undefined, 'prefer flat sidewalks');
    expect(ranked[0].provider).toBe('valhalla');
    expect(ranked[0].rankingSource).toBe('groq');
    expect(calls.compared.every(route => route.provider && route.targetDistanceKm === 5 && Number.isFinite(route.durationSeconds) && !('baselineScore' in route))).toBe(true);
    expect(calls.preferences.additionalNotes).toBe('prefer flat sidewalks');
    expect(ranked[0].comparisonInsight).toContain('ORS');
  });

  it.each(['offline', 429, 500, 503, 'empty', 'timeout', 'body-timeout'] as const)('uses ORS when Valhalla returns %s', async mode => {
    vi.useFakeTimers();
    const calls = network(mode);
    const generating = generateCandidateRoutes('walking', 5, preferences, start);
    await vi.advanceTimersByTimeAsync(3800);
    const candidates = await generating;
    expect(candidates.length).toBeGreaterThanOrEqual(3);
    expect(candidates.length).toBeLessThanOrEqual(5);
    expect(candidates.every(route => route.provider === 'ors' && route.distanceDeviationKm <= 0.30)).toBe(true);
    expect(calls.valhalla).toBe(4);
    const ranking = rankCandidateRoutes('walking', 5, preferences, candidates);
    await vi.advanceTimersByTimeAsync(0);
    expect((await ranking).every(route => route.rankingSource === 'groq')).toBe(true);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('supplies additional ORS variants when the initial directions duplicate', async () => {
    const calls = network('offline', true);
    const routes = await generateCandidateRoutes('walking', 5, preferences, start);
    expect(calls.ors).toBeGreaterThan(8);
    expect(routes.length).toBeGreaterThanOrEqual(3);
    expect(routes.some(route => route.id.startsWith('ors-loop-retry-'))).toBe(true);
    expect(new Set(routes.map(route => JSON.stringify(route.geometry))).size).toBe(routes.length);
  });

  it('keeps ORS running when Valhalla is unconfigured', async () => {
    vi.stubEnv('VALHALLA_BASE_URL', '');
    const calls = network();
    const routes = await generateCandidateRoutes('walking', 5, {}, start);
    expect(calls.valhalla).toBe(0);
    expect(routes.length).toBeGreaterThanOrEqual(3);
  });

  it('returns deterministic comparison at 4500ms when Groq never settles', async () => {
    const calls = network('offline');
    const candidates = await generateCandidateRoutes('walking', 5, preferences, start);
    vi.useFakeTimers();
    const ranking = rankCandidateRoutes('walking', 5, preferences, candidates, () => new Promise(() => {}));
    let finished = false;
    void ranking.then(() => { finished = true; });
    await vi.advanceTimersByTimeAsync(4499);
    expect(finished).toBe(false);
    await vi.advanceTimersByTimeAsync(1);
    const routes = await ranking;
    expect(routes.length).toBeGreaterThanOrEqual(3);
    expect(routes.every(route => route.rankingSource === 'deterministic_fallback')).toBe(true);
    expect(calls.groq).toBe(0);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('bounds an actual Groq request without retries and preserves the baseline order', async () => {
    network('offline');
    const candidates = await generateCandidateRoutes('walking', 5, preferences, start);
    vi.useFakeTimers();
    const fetchMock = vi.fn(() => new Promise<Response>(() => {}));
    vi.stubGlobal('fetch', fetchMock);
    const ranking = rankCandidateRoutes('walking', 5, preferences, candidates);
    await vi.advanceTimersByTimeAsync(4500);
    const routes = await ranking;
    expect(routes.every(route => route.rankingSource === 'deterministic_fallback')).toBe(true);
    expect(routes.length).toBeGreaterThanOrEqual(3);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('returns provider and comparison metadata from the generation endpoint', async () => {
    network('offline');
    const app = express(); app.use(express.json()); app.use('/api/routes', routeRouter);
    const result = await request(app).post('/api/routes/generate').send({ activity: 'walking', targetDistanceKm: 5, preferences, startLocation: start });
    expect(result.status).toBe(200);
    expect(result.body.meta.providers).toEqual(['ors']);
    expect(result.body.routes.length).toBeGreaterThanOrEqual(3);
    expect(result.body.meta.rankingSource).toBe('groq');
    expect(result.body.meta.comparisonInsight).toBeTruthy();
    expect(result.body.meta.overallInsight).toBe(result.body.routes[0].overallInsight);
    expect(result.body.routes[0].reasoning).toBeTruthy();
  });

  it('passes raw notes, explicit switches, and parsed flags to comparison', async () => {
    const calls = network('offline');
    const app = express(); app.use(express.json()); app.use('/api/routes', routeRouter);
    const result = await request(app).post('/api/routes/generate').send({
      activity: 'running', targetDistanceKm: 5, startLocation: start,
      preferences: { preferLoop: true, preferSidewalks: true, avoidHills: false },
      additionalNotes: 'flat recovery run',
    });
    expect(result.status).toBe(200);
    expect(result.body.meta.rankingSource).toBe('groq');
    expect(calls.preferences).toMatchObject({
      additionalNotes: 'flat recovery run', avoidHills: false,
      userPreferences: { avoidHills: false, preferLoop: true, preferSidewalks: true },
      parsedPreferences: { avoidHills: true, preferLoop: true },
    });
  });
});

it('deduplicates the same path despite vertex density and direction while retaining nearby distinct roads', () => {
  const coordinates = loop(5, 0);
  const dense = coordinates.flatMap((point, index) => index === coordinates.length - 1 ? [point] : [point,
    [(point[0] + coordinates[index + 1][0]) / 2, (point[1] + coordinates[index + 1][1]) / 2] as Coordinate]);
  expect(geometriesOverlap(coordinates, dense.reverse())).toBe(true);
  const parallel = coordinates.map(([lon, lat]): Coordinate => [lon + 0.0004, lat + 0.0004]);
  expect(geometriesOverlap(coordinates, parallel)).toBe(false);
});

describe('primary routing configuration', () => {
  it('requires ORS_API_KEY, allows absent Valhalla, and validates URL schemes', () => {
    vi.stubEnv('VALHALLA_BASE_URL', '');
    expect(validateRoutingConfig).not.toThrow();
    expect(getRoutingConfig().orsBaseUrl).toBe('http://ors.test');
    vi.stubEnv('ORS_API_KEY', '');
    expect(validateRoutingConfig).toThrow('ORS_API_KEY');
    vi.stubEnv('ORS_API_KEY', 'test-key');
    vi.stubEnv('ORS_BASE_URL', 'file:///tmp/ors');
    expect(validateRoutingConfig).toThrow('HTTP');
  });
});
