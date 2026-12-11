import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { getRoutingConfig } from '../config/routing.js';
import { buildOrsDirectionsRequest, generateOrsCandidateRoutes, orsProfile } from '../services/openRouteService.js';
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
function coordinates(distance) {
    const side = distance / 4;
    const lat = side / 111.32;
    const lon = side / (111.32 * Math.cos(start.latitude * Math.PI / 180));
    return [[start.longitude, start.latitude], [start.longitude, start.latitude + lat],
        [start.longitude + lon, start.latitude + lat], [start.longitude + lon, start.latitude],
        [start.longitude, start.latitude]];
}
function orsResponse(distance = 7.5) {
    return new Response(JSON.stringify({ type: 'FeatureCollection', features: [{
                type: 'Feature', geometry: { type: 'LineString', coordinates: coordinates(distance) },
                properties: { summary: { distance: distance * 1000, duration: distance * 360 } },
            }] }), { status: 200 });
}
describe('ORS configuration and payloads', () => {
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
    it('starts four distinct seeds concurrently, authenticates, and returns 3-4 real loops', async () => {
        const pending = [];
        const fetchMock = vi.fn((_url, init) => new Promise((resolve) => {
            const body = JSON.parse(String(init?.body));
            pending.push(() => resolve(orsResponse(7.1 + body.options.round_trip.seed * 0.1)));
        }));
        vi.stubGlobal('fetch', fetchMock);
        const generated = generateOrsCandidateRoutes('running', 7.5, { preferLoop: true }, start);
        expect(fetchMock).toHaveBeenCalledTimes(4);
        expect(fetchMock.mock.calls.map(([, init]) => JSON.parse(String(init?.body)).options.round_trip.seed)).toEqual([1, 2, 3, 4]);
        expect(fetchMock.mock.calls[0][0]).toBe('https://ors.example.test/v2/directions/foot-walking/geojson');
        expect((fetchMock.mock.calls[0][1]?.headers).Authorization).toBe(`test-ors-key-${testNumber}`);
        pending.forEach((resolve) => resolve());
        const routes = await generated;
        expect(routes).toHaveLength(4);
        expect(routes.every((route) => route.provider === 'ors' && route.features.isLoop)).toBe(true);
        expect(routes.find((route) => Math.abs(route.distanceMeters - 7200) < 0.001)?.durationSeconds).toBe(2592);
    });
    it('tries new seeds and lengths once after duplicate results', async () => {
        const seeds = [];
        const lengths = [];
        vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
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
        const lengths = [];
        vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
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
    it.each(['stationary', 'jump', 'wrong-start', 'distance-mismatch', 'no-features', 'bad-duration'])('rejects invalid ORS geometry or measurements: %s', async (scenario) => {
        vi.stubGlobal('fetch', vi.fn(async () => {
            const payload = await orsResponse().json();
            const feature = payload.features[0];
            if (scenario === 'stationary')
                feature.geometry.coordinates = [[120, 14], [120, 14]];
            if (scenario === 'jump')
                feature.geometry.coordinates = [[120, 14], [125, 19], [120, 14]];
            if (scenario === 'wrong-start')
                feature.geometry.coordinates = feature.geometry.coordinates.map(([lon, lat]) => [lon, lat + 0.1]);
            if (scenario === 'distance-mismatch')
                feature.properties.summary.distance = 75000;
            if (scenario === 'no-features')
                payload.features = [];
            if (scenario === 'bad-duration')
                feature.properties.summary.duration = -1;
            return new Response(JSON.stringify(payload));
        }));
        await expect(generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start))
            .rejects.toMatchObject({ provider: 'ors', providerStatus: 'INVALID_GEOMETRY' });
    });
});
