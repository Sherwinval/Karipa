import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { generateOrsCandidateRoutes, orsProfile } from '../services/openRouteService.js';
import { geometryDistanceKm, haversineDistanceKm } from '../services/routingGeometry.js';
import type { Coordinate } from '../services/routeAccuracy.js';

const origin: Coordinate = [0, 0];
const start = { latitude: 0, longitude: 0 };
let instance = 0;
beforeEach(() => {
  vi.stubEnv('ORS_API_KEY', `directional-test-${++instance}`);
  vi.stubEnv('ORS_BASE_URL', 'https://ors-directional.test');
  vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '');
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.useRealTimers(); });

function response(coordinates: Coordinate[]): Response {
  return new Response(JSON.stringify({ type: 'FeatureCollection', features: [{ type: 'Feature',
    geometry: { type: 'LineString', coordinates },
    properties: { summary: { distance: geometryDistanceKm(coordinates) * 1000, duration: 2000 },
      extras: { waycategory: { values: [[0, coordinates.length - 1, 0]] } } },
  }] }));
}

function network(illegalReverse = false) {
  const destinations: Coordinate[] = [];
  const fetchMock = vi.fn(async (input: unknown, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    expect(String(input)).toContain('/v2/directions/cycling-regular/geojson');
    expect(body.options.round_trip).toBeUndefined();
    expect(body.coordinates).toHaveLength(2);
    const [from, to] = body.coordinates as Coordinate[];
    const outbound = haversineDistanceKm(origin, from) < 1e-8;
    if (outbound) destinations.push(to);
    const middle: Coordinate = [(from[0] + to[0]) / 2, (from[1] + to[1]) / 2];
    if (!outbound && illegalReverse) { middle[0] += 0.002; middle[1] += 0.002; }
    return response([from, middle, to]);
  });
  vi.stubGlobal('fetch', fetchMock);
  return { fetchMock, destinations };
}

describe('ORS exact-distance directional routes', () => {
  it('uses the original start pin to evaluate both directions of a home-subdivision route', async () => {
    vi.stubGlobal('fetch', vi.fn(async (_input: unknown, init?: RequestInit) => {
      const [from, to] = JSON.parse(String(init?.body)).coordinates as Coordinate[];
      const outbound = haversineDistanceKm(origin, from) < 1e-8;
      const homeEdge: Coordinate = [(from[0] + to[0]) * 0.1, (from[1] + to[1]) * 0.1];
      const payload = await response([from, homeEdge, to]).json();
      payload.features[0].properties.extras.roadaccessrestrictions = {
        values: [outbound ? [0, 1, 16] : [1, 2, 16]],
      };
      return new Response(JSON.stringify(payload));
    }));
    const routes = await generateOrsCandidateRoutes('cycling', 5, {}, start, { calibrate: false });
    expect(routes).toHaveLength(4);
    expect(routes.every(route => route.access?.startsInHome && !route.fallbackNote)).toBe(true);
  });

  it('rejects a safe outbound route when its return uses a tollway', async () => {
    vi.stubGlobal('fetch', vi.fn(async (_input: unknown, init?: RequestInit) => {
      const body = JSON.parse(String(init?.body));
      expect(body.radiuses).toEqual([45, 45]);
      const [from, to] = body.coordinates as Coordinate[];
      const payload = await response([from, to]).json();
      if (haversineDistanceKm(origin, from) > 1e-8) {
        payload.features[0].properties.extras.tollways = { values: [[0, 1, 1]] };
      }
      return new Response(JSON.stringify(payload));
    }));
    await expect(generateOrsCandidateRoutes('cycling', 5, { avoidMajorRoads: false }, start, { calibrate: false }))
      .rejects.toMatchObject({ providerStatus: 'UNSAFE_ROAD' });
  });

  it('requests four directions, slices actual geometry, and verifies each return path', async () => {
    const { fetchMock, destinations } = network();
    const routes = await generateOrsCandidateRoutes('cycling', 5, { preferLoop: false, avoidHills: true }, start);
    expect(fetchMock).toHaveBeenCalledTimes(8);
    expect(new Set(destinations.map(point => point.join(','))).size).toBe(4);
    expect(routes).toHaveLength(4);
    for (const route of routes) {
      expect(Math.abs(route.distanceKm - 5)).toBeLessThan(0.05);
      expect(route.geometry.coordinates[0]).toEqual(route.geometry.coordinates.at(-1));
      expect(route.features.distanceMethod).toBe('trimmed_geometry');
      expect(route.features.durationEstimated).toBe(true);
      expect(route.preferenceMetadata?.avoidHills).toBe(true);
      expect(route.preferenceMetadata?.avoidedFeatures).toEqual(['steps']);
    }
  });

  it('refuses to mirror outbound roads when the routed return takes a different path', async () => {
    network(true);
    const routes = await generateOrsCandidateRoutes('cycling', 5, {}, start, { calibrate: false });
    expect(routes).toEqual([]);
  });

  it.each(['walking', 'jogging', 'running', 'cycling'])('maps %s to its activity-specific ORS profile', activity => {
    expect(orsProfile(activity)).toBe(activity === 'cycling' ? 'cycling-regular' : 'foot-walking');
  });
});

describe('ORS provider resilience', () => {
  it.each(['request', 'body'])('bounds a stalled %s without retrying the provider', async scenario => {
    vi.useFakeTimers();
    const fetchMock = vi.fn(() => scenario === 'request' ? new Promise<Response>(() => {}) : Promise.resolve({
      ok: true, status: 200, json: () => new Promise(() => {}),
    } as Response));
    vi.stubGlobal('fetch', fetchMock);
    const generating = generateOrsCandidateRoutes('walking', 5, { preferLoop: true }, start);
    const failed = expect(generating).rejects.toMatchObject({ provider: 'ors', providerStatus: 'TIMEOUT' });
    await vi.advanceTimersByTimeAsync(6000);
    await failed;
    expect(fetchMock).toHaveBeenCalledTimes(4);
    expect(vi.getTimerCount()).toBe(0);
  });

  it('honors ORS Retry-After cooldown instead of flooding a rate-limited primary', async () => {
    vi.useFakeTimers();
    const fetchMock = vi.fn(async () => new Response('busy', { status: 429, headers: { 'retry-after': '2' } }));
    vi.stubGlobal('fetch', fetchMock);
    const generate = () => generateOrsCandidateRoutes('walking', 5, { preferLoop: true }, start);
    await expect(generate()).rejects.toMatchObject({ providerStatus: 'RATE_LIMITED' });
    expect(fetchMock).toHaveBeenCalledTimes(4);
    await expect(generate()).rejects.toMatchObject({ providerStatus: 'RATE_LIMITED' });
    expect(fetchMock).toHaveBeenCalledTimes(4);
    await vi.advanceTimersByTimeAsync(2000);
    await expect(generate()).rejects.toMatchObject({ providerStatus: 'RATE_LIMITED' });
    expect(fetchMock).toHaveBeenCalledTimes(8);
  });
});
