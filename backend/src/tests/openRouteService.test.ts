import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { getRoutingConfig } from '../config/routing.js';
import { buildOrsDirectionsRequest, generateOrsCandidateRoutes, orsProfile } from '../services/openRouteService.js';
import { parseRoute } from '../services/orsDirections.js';


const start = { latitude: 14.5995, longitude: 120.9842 };
let testNumber = 0;

beforeEach(() => {
  testNumber++;
  vi.stubEnv('ORS_API_KEY', `test-ors-key-${testNumber}`);
  vi.stubEnv('ORS_BASE_URL', 'https://ors.example.test');
  vi.stubEnv('VALHALLA_BASE_URL', `http://valhalla.example.test/${testNumber}`);
  vi.stubEnv('GROQ_ENABLED', 'false');
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
  vi.useRealTimers();
});

function coordinates(distance: number): [number, number][] {
  const side = distance / 4;
  const lat = side / 111.32;
  const lon = side / (111.32 * Math.cos(start.latitude * Math.PI / 180));
  return [[start.longitude, start.latitude], [start.longitude, start.latitude + lat],
    [start.longitude + lon, start.latitude + lat], [start.longitude + lon, start.latitude],
    [start.longitude, start.latitude]];
}

function orsResponse(distance = 7.5): Response {
  return new Response(JSON.stringify({ type: 'FeatureCollection', features: [{
    type: 'Feature', geometry: { type: 'LineString', coordinates: coordinates(distance) },
    properties: { summary: { distance: distance * 1000, duration: distance * 360 },
      extras: { waycategory: { values: [[0, 4, 0]] } } },
  }] }), { status: 200 });
}

describe('ORS configuration and payloads', () => {
  it.each(['walking', 'jogging', 'running', 'cycling'])('always requests safety extras and tight radii for %s', activity => {
    for (const avoidMajorRoads of [false, true]) {
      for (const target of [5, 20, 100]) {
        const body = buildOrsDirectionsRequest(activity, target, { avoidMajorRoads, avoidHills: true }, start, 1, [121, 14.6]);
        expect(body.extra_info).toEqual(['waycategory', 'tollways', 'roadaccessrestrictions']);
        expect(body.options.avoid_features).toEqual(['steps']);
        expect(body.radiuses).toEqual(Array(body.coordinates.length).fill(target <= 10 ? 45 : target <= 25 ? 60 : 100));
      }
    }
  });
  it('uses ORS as the primary engine', () => {
    expect(getRoutingConfig().provider).toBe('ors');
  });

  it('uses the configured default ORS endpoint', () => {
    vi.stubEnv('ORS_BASE_URL', '');
    expect(getRoutingConfig().orsBaseUrl).toBe('https://api.openrouteservice.org');
  });

  it.each(['walking', 'jogging', 'running'])('maps %s to foot-walking and requests a native round trip', (activity) => {
    expect(orsProfile(activity)).toBe('foot-walking');
    const body = buildOrsDirectionsRequest(activity, 7.5, { preferLoop: true }, start, 42);
    expect(body.coordinates).toEqual([[start.longitude, start.latitude]]);
    expect(body.options.round_trip).toEqual({ length: 7500, points: 3, seed: 42 });
    expect(body.units).toBe('m');
  });

  it('uses supported gradient controls without unsupported highways or hills exclusions', () => {
    expect(orsProfile('cycling')).toBe('cycling-regular');
    const body = buildOrsDirectionsRequest('cycling', 7.5, {
      preferLoop: true, avoidHills: true, avoidMajorRoads: true,
    }, start, 3);
    expect(body.options.avoid_features).toEqual(['steps']);
    expect(body.options.profile_params?.weightings.steepness_difficulty).toBe(0);
    const walking = buildOrsDirectionsRequest('walking', 7.5, { avoidHills: true }, start, 1, [121, 14.6]);
    expect(walking.coordinates).toEqual([[start.longitude, start.latitude], [121, 14.6], [start.longitude, start.latitude]]);
    expect(walking.options.profile_params).toBeUndefined();
    expect(walking.options.round_trip).toBeUndefined();
  });
});

describe('ORS candidate generation', () => {
  it.each(['walking', 'jogging', 'running', 'cycling'])('rejects forbidden metadata for %s with avoidance disabled', async activity => {
    const cases = [
      { waycategory: { values: [[0, 1, 1]] } },
      { waycategory: { values: [[1, 2, 2]] } },
      { waycategory: { values: [[2, 3, 7]] } },
      { tollways: { values: [[0, 1, 1]] } },
      { waycategory: { summary: [{ value: 3, distance: 10 }] } },
      { roadaccessrestrictions: { values: [[0, 1, 1]] } },
      { waycategory: { values: [[0, 4, 0]] }, roadaccessrestrictions: { values: [[1, 2, 16]] } },
    ];
    for (const extras of cases) {
      const payload = await orsResponse().json();
      payload.features[0].properties.extras = extras;
      expect(() => parseRoute(payload, activity, 7.5, { avoidMajorRoads: false }, start, 'unsafe', true))
        .toThrowError(expect.objectContaining({ providerStatus: 'UNSAFE_ROAD' }));
    }
  });

  it('accepts regular roads and permissive access', async () => {
    const payload = await orsResponse().json();
    payload.features[0].properties.extras = {
      waycategory: { values: [[0, 4, 16]] }, tollways: { values: [[0, 4, 0]] },
      roadaccessrestrictions: { values: [[0, 4, 32]] },
    };
    expect(parseRoute(payload, 'running', 7.5, { avoidMajorRoads: false }, start, 'safe', true).id).toBe('safe');
  });

  it.each([
    { values: [[0, 1, 16], [3, 4, 4]] },
    { values: [[0, 4, 16]] },
  ])('accepts contiguous home-subdivision access $values', async ({ values }) => {
    const payload = await orsResponse().json();
    payload.features[0].properties.extras.roadaccessrestrictions = { values };
    expect(parseRoute(payload, 'running', 7.5, {}, start, 'home', true).access)
      .toEqual({ startsInHome: true, externalKm: 0 });
  });

  it.each([[[0, 1, 16], [2, 3, 4]], [[0, 4, 17]], [[0, 4, 64]], [[0, 4, 2]]].map(values => ({ values })))(
    'rejects disconnected subdivisions and hard restrictions $values', async ({ values }) => {
      const payload = await orsResponse().json();
      payload.features[0].properties.extras = {
        waycategory: { values: [[0, 4, 0]] }, roadaccessrestrictions: { values },
      };
      expect(() => parseRoute(payload, 'cycling', 7.5, {}, start, 'blocked', true))
        .toThrowError(expect.objectContaining({ providerStatus: 'UNSAFE_ROAD' }));
    },
  );

  it.each([undefined, [], [[0, 1, 0]], [[1, 4, 0]], [[0, 2, 0], [3, 4, 0]]])('rejects absent or incomplete safety coverage: %j', async values => {
    const payload = await orsResponse().json();
    payload.features[0].properties.extras = { waycategory: { values } };
    expect(() => parseRoute(payload, 'running', 7.5, { avoidMajorRoads: false }, start, 'unknown', true))
      .toThrowError(expect.objectContaining({ providerStatus: 'INVALID_SAFETY_METADATA' }));
  });

  it.each([true, false])('rejects all unsafe candidates and retries with preferLoop=%s', async preferLoop => {
    const fetchMock = vi.fn(async () => {
      const payload = await orsResponse().json();
      payload.features[0].properties.extras = { waycategory: { values: [[0, 1, 1]] } };
      return new Response(JSON.stringify(payload));
    });
    vi.stubGlobal('fetch', fetchMock);
    await expect(generateOrsCandidateRoutes('running', 7.5, { preferLoop, avoidMajorRoads: false }, start))
      .rejects.toMatchObject({ providerStatus: 'UNSAFE_ROAD' });
    expect(fetchMock).toHaveBeenCalledTimes(8);
    for (const [, init] of fetchMock.mock.calls as unknown as [unknown, RequestInit][]) {
      const body = JSON.parse(String(init.body));
      expect(body.radiuses).toHaveLength(body.coordinates.length);
      expect(body.extra_info).toEqual(['waycategory', 'tollways', 'roadaccessrestrictions']);
    }
  });

  it('recovers at least three clean loops using fresh seeds after unsafe seeds', async () => {
    const seeds: number[] = [];
    vi.stubGlobal('fetch', vi.fn(async (_url: unknown, init?: RequestInit) => {
      const seed = JSON.parse(String(init?.body)).options.round_trip.seed;
      seeds.push(seed);
      const payload = await orsResponse(6.1 + seed * 0.2).json();
      payload.features[0].properties.extras = { waycategory: { values: [[0, 4, seed <= 4 ? 1 : 0]] } };
      return new Response(JSON.stringify(payload));
    }));
    const routes = await generateOrsCandidateRoutes('running', 7.5, { preferLoop: true, avoidMajorRoads: false }, start);
    expect(seeds).toEqual([1, 2, 3, 4, 5, 6, 7, 8]);
    expect(routes.length).toBeGreaterThanOrEqual(3);
    expect(routes.every(route => Number(route.id.split('-').at(-1)) > 4)).toBe(true);
  });

  it('starts four distinct seeds concurrently, authenticates, and returns 3-4 real loops', async () => {
    const pending: (() => void)[] = [];
    const fetchMock = vi.fn((_url: unknown, init?: RequestInit) => new Promise<Response>((resolve) => {
      const body = JSON.parse(String(init?.body));
      pending.push(() => resolve(orsResponse(7.1 + body.options.round_trip.seed * 0.1)));
    }));
    vi.stubGlobal('fetch', fetchMock);
    const generated = generateOrsCandidateRoutes('running', 7.5, { preferLoop: true }, start);
    expect(fetchMock).toHaveBeenCalledTimes(4);
    expect(fetchMock.mock.calls.map(([, init]) => JSON.parse(String(init?.body)).options.round_trip.seed)).toEqual([1, 2, 3, 4]);
    expect(fetchMock.mock.calls[0][0]).toBe('https://ors.example.test/v2/directions/foot-walking/geojson');
    expect((fetchMock.mock.calls[0][1]?.headers as Record<string, string>).Authorization).toBe(`test-ors-key-${testNumber}`);
    pending.forEach((resolve) => resolve());
    const routes = await generated;
    expect(routes).toHaveLength(4);
    expect(routes.every((route) => route.provider === 'ors' && route.features.isLoop)).toBe(true);
    expect(routes.find((route) => Math.abs(route.distanceMeters - 7200) < 0.001)?.durationSeconds).toBe(2592);
  });

  it('tries new seeds and lengths once after duplicate results', async () => {
    const seeds: number[] = [];
    const lengths: number[] = [];
    vi.stubGlobal('fetch', vi.fn(async (_url: unknown, init?: RequestInit) => {
      const trip = JSON.parse(String(init?.body)).options.round_trip;
      seeds.push(trip.seed);
      lengths.push(trip.length);
      return orsResponse(trip.seed <= 4 ? 7.5 : 6.9 + (trip.seed - 4) * 0.2);
    }));
    const routes = await generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
    expect(seeds).toEqual([1, 2, 3, 4, 5, 6, 7, 8]);
    expect(lengths.slice(4)).toEqual([7500, 7500, 7500, 7500]);
    expect(routes.length).toBeGreaterThanOrEqual(3);
    expect(routes.length).toBeLessThanOrEqual(5);
  });

  it('calibrates a 9.38 km ORS loop using its measured target/actual ratio', async () => {
    vi.stubEnv('VALHALLA_BASE_URL', '');
    const lengths: number[] = [];
    vi.stubGlobal('fetch', vi.fn(async (_url: unknown, init?: RequestInit) => {
      const trip = JSON.parse(String(init?.body)).options.round_trip;
      lengths.push(trip.length);
      return orsResponse(trip.length / 1000 * (9.38 / 7.5));
    }));
    const routes = await generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
    expect(lengths.slice(0, 4)).toEqual([7500, 7500, 7500, 7500]);
    expect(lengths.slice(4)).toEqual(Array(4).fill(Math.round(7500 * 7.5 / 9.38)));
    expect(routes[0].features.calibrated).toBe(true);
    expect(routes[0].distanceKm).toBeCloseTo(7.5, 2);
  });

  it.each(['stationary', 'jump', 'wrong-start', 'distance-mismatch', 'no-features', 'bad-duration'])(
    'rejects invalid ORS geometry or measurements: %s', async (scenario) => {
      vi.stubGlobal('fetch', vi.fn(async () => {
        const payload = await orsResponse().json();
        const feature = payload.features[0];
        if (scenario === 'stationary') feature.geometry.coordinates = [[120, 14], [120, 14]];
        if (scenario === 'jump') feature.geometry.coordinates = [[120, 14], [125, 19], [120, 14]];
        if (scenario === 'wrong-start') feature.geometry.coordinates = feature.geometry.coordinates.map(([lon, lat]: number[]) => [lon, lat + 0.1]);
        if (scenario === 'distance-mismatch') feature.properties.summary.distance = 75000;
        if (scenario === 'no-features') payload.features = [];
        if (scenario === 'bad-duration') feature.properties.summary.duration = -1;
        return new Response(JSON.stringify(payload));
      }));
      await expect(generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start))
        .rejects.toMatchObject({ provider: 'ors', providerStatus: 'INVALID_GEOMETRY' });
    },
  );

});
