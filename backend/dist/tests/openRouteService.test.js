import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import request from 'supertest';
import { getRoutingConfig } from '../config/routing.js';
import { buildOrsDirectionsRequest, generateOrsCandidateRoutes, orsProfile } from '../services/openRouteService.js';
import { generateCandidateRoutes } from '../services/routingService.js';
import { routeRouter } from '../routes/routes.js';
const start = { latitude: 14.5995, longitude: 120.9842 };
let testNumber = 0;
beforeEach(() => {
    testNumber++;
    vi.stubEnv('ROUTING_PROVIDER', 'ors');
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
function valhallaResponse(distance) {
    let previousLat = 0;
    let previousLon = 0;
    let shape = '';
    for (const [lon, lat] of coordinates(distance)) {
        const latitude = Math.round(lat * 1e6);
        const longitude = Math.round(lon * 1e6);
        for (const delta of [latitude - previousLat, longitude - previousLon]) {
            let value = delta < 0 ? ~(delta << 1) : delta << 1;
            while (value >= 0x20) {
                shape += String.fromCharCode((0x20 | (value & 0x1f)) + 63);
                value >>= 5;
            }
            shape += String.fromCharCode(value + 63);
        }
        previousLat = latitude;
        previousLon = longitude;
    }
    return new Response(JSON.stringify({ trip: { legs: [{ shape }], summary: { length: distance, time: distance * 360 } } }));
}
describe('ORS configuration and payloads', () => {
    it('defaults to ORS when a key is present and Valhalla otherwise', () => {
        vi.stubEnv('ROUTING_PROVIDER', '');
        expect(getRoutingConfig().provider).toBe('ors');
        vi.stubEnv('ORS_API_KEY', '');
        expect(getRoutingConfig().provider).toBe('valhalla');
        vi.stubEnv('ROUTING_PROVIDER', 'unsupported');
        expect(() => getRoutingConfig()).toThrow('ROUTING_PROVIDER must be ors or valhalla');
    });
    it('uses the current HeiGIT endpoint by default', () => {
        vi.stubEnv('ORS_BASE_URL', '');
        expect(getRoutingConfig().orsBaseUrl).toBe('https://api.heigit.org/openrouteservice');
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
    it('starts five distinct seeds concurrently, authenticates, and returns 3-5 real loops', async () => {
        const pending = [];
        const fetchMock = vi.fn((_url, init) => new Promise((resolve) => {
            const body = JSON.parse(String(init?.body));
            pending.push(() => resolve(orsResponse(7.1 + body.options.round_trip.seed * 0.1)));
        }));
        vi.stubGlobal('fetch', fetchMock);
        const generated = generateCandidateRoutes('running', 7.5, { preferLoop: true }, start);
        expect(fetchMock).toHaveBeenCalledTimes(5);
        expect(fetchMock.mock.calls.map(([, init]) => JSON.parse(String(init?.body)).options.round_trip.seed)).toEqual([1, 2, 3, 4, 5]);
        expect(fetchMock.mock.calls[0][0]).toBe('https://ors.example.test/v2/directions/foot-walking/geojson');
        expect((fetchMock.mock.calls[0][1]?.headers).Authorization).toBe(`test-ors-key-${testNumber}`);
        pending.forEach((resolve) => resolve());
        const routes = await generated;
        expect(routes).toHaveLength(5);
        expect(routes.every((route) => route.provider === 'ors' && route.features.isLoop)).toBe(true);
        expect(routes.find((route) => Math.abs(route.distanceMeters - 7200) < 0.001)?.durationSeconds).toBe(2592);
    });
    it('uses five different directional out-and-back destinations for cycling', async () => {
        const destinations = [];
        vi.stubGlobal('fetch', vi.fn(async (url, init) => {
            expect(String(url)).toContain('/cycling-regular/geojson');
            const body = JSON.parse(String(init?.body));
            expect(body.options.round_trip).toBeUndefined();
            expect(body.coordinates).toHaveLength(3);
            expect(body.coordinates[0]).toEqual(body.coordinates[2]);
            destinations.push(body.coordinates[1]);
            return orsResponse(7.1 + destinations.length * 0.1);
        }));
        const routes = await generateCandidateRoutes('cycling', 7.5, { preferLoop: false }, start);
        expect(new Set(destinations.map((point) => point.join(','))).size).toBe(5);
        expect(routes.every((route) => !route.features.isLoop)).toBe(true);
    });
    it('tries new seeds and lengths once after duplicate results', async () => {
        const seeds = [];
        const lengths = [];
        vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
            const trip = JSON.parse(String(init?.body)).options.round_trip;
            seeds.push(trip.seed);
            lengths.push(trip.length);
            return orsResponse(trip.seed <= 5 ? 7.5 : 6.9 + (trip.seed - 5) * 0.2);
        }));
        const routes = await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        expect(seeds).toEqual([1, 2, 3, 4, 5, 6, 7, 8]);
        expect(lengths.slice(5)).toEqual([6375, 7500, 8625]);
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
        const routes = await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        expect(lengths.slice(0, 5)).toEqual([7500, 7500, 7500, 7500, 7500]);
        expect(lengths.slice(5)).toEqual(Array(5).fill(Math.round(7500 * 7.5 / 9.38)));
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
    it('bounds slow response bodies and falls back within the shared deadline', async () => {
        vi.useFakeTimers();
        let fallbackCalls = 0;
        vi.stubGlobal('fetch', vi.fn(async (url) => {
            if (String(url).includes('ors.example.test'))
                return { ok: true, status: 200, json: () => new Promise(() => { }) };
            return valhallaResponse(7.1 + ++fallbackCalls * 0.15);
        }));
        const generated = generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        await vi.advanceTimersByTimeAsync(6000);
        const routes = await generated;
        expect(routes).toHaveLength(3);
        expect(routes.every((route) => route.provider === 'valhalla')).toBe(true);
        expect(vi.getTimerCount()).toBe(0);
    });
    it('allows a slow ORS round-trip response to finish before switching providers', async () => {
        vi.useFakeTimers();
        let calls = 0;
        vi.stubGlobal('fetch', vi.fn(async (url) => {
            expect(String(url)).toContain('ors.example.test');
            const distance = 7.1 + ++calls * 0.1;
            await new Promise((resolve) => setTimeout(resolve, 4800));
            return orsResponse(distance);
        }));
        const generated = generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        await vi.advanceTimersByTimeAsync(4800);
        expect((await generated).length).toBe(5);
        expect(calls).toBe(5);
    });
});
describe('provider fallback and rate limits', () => {
    it.each([401, 403, 429, 503])('falls back to Valhalla on ORS HTTP %s without retrying ORS', async (status) => {
        let orsCalls = 0;
        let valhallaCalls = 0;
        vi.stubGlobal('fetch', vi.fn(async (url) => {
            if (String(url).includes('ors.example.test')) {
                orsCalls++;
                return new Response('provider error', { status, headers: { 'retry-after': '60' } });
            }
            return valhallaResponse(7.1 + ++valhallaCalls * 0.15);
        }));
        const routes = await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        expect(orsCalls).toBe(5);
        expect(valhallaCalls).toBe(3);
        expect(routes).toHaveLength(3);
        expect(routes.every((route) => route.provider === 'valhalla' && route.generationNote?.includes('backup'))).toBe(true);
        if (status === 429) {
            await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
            expect(orsCalls).toBe(5); // The cooldown bypasses ORS on the next request.
        }
    });
    it('retries ORS only after Retry-After has elapsed', async () => {
        vi.useFakeTimers();
        let calls = 0;
        vi.stubGlobal('fetch', vi.fn(async () => {
            calls++;
            return new Response('rate limited', { status: 429, headers: { 'retry-after': '2' } });
        }));
        await expect(generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start)).rejects.toMatchObject({ statusCode: 429 });
        expect(calls).toBe(5);
        await expect(generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start)).rejects.toMatchObject({ statusCode: 429 });
        expect(calls).toBe(5);
        await vi.advanceTimersByTimeAsync(2000);
        await expect(generateOrsCandidateRoutes('walking', 7.5, { preferLoop: true }, start)).rejects.toMatchObject({ statusCode: 429 });
        expect(calls).toBe(10);
    });
    it('retains valid ORS routes when Valhalla fallback is down', async () => {
        vi.stubGlobal('fetch', vi.fn(async (url) => {
            if (String(url).includes('ors.example.test'))
                return orsResponse();
            throw new TypeError('connection refused');
        }));
        const routes = await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        expect(routes).toHaveLength(1);
        expect(routes[0].provider).toBe('ors');
    });
    it('reports ORS credential failures as service errors rather than user authentication errors', async () => {
        vi.stubEnv('VALHALLA_BASE_URL', '');
        vi.stubGlobal('fetch', vi.fn(async () => new Response('{}', { status: 401 })));
        await expect(generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start))
            .rejects.toMatchObject({ statusCode: 503, provider: 'ors', providerStatus: 'ORS_HTTP_401' });
    });
    it('combines distinct partial ORS candidates with Valhalla and fills only the missing third slot with a wider alternative', async () => {
        let orsCalls = 0;
        let fallbackCalls = 0;
        vi.stubGlobal('fetch', vi.fn(async (url) => {
            if (String(url).includes('ors.example.test'))
                return orsResponse(++orsCalls % 2 ? 7.3 : 7.5);
            return valhallaResponse(7.7 + ++fallbackCalls * 0.15);
        }));
        const routes = await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start);
        expect(routes).toHaveLength(3);
        expect(new Set(routes.map((route) => route.provider))).toEqual(new Set(['ors', 'valhalla']));
    });
    it('preserves explicit Valhalla selection even when ORS has a key', async () => {
        vi.stubEnv('ROUTING_PROVIDER', 'valhalla');
        let calls = 0;
        vi.stubGlobal('fetch', vi.fn(async (url) => {
            expect(String(url)).toContain('valhalla.example.test');
            return valhallaResponse(7.1 + ++calls * 0.15);
        }));
        expect((await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start))).toHaveLength(3);
    });
    it('uses Valhalla if ORS is selected without a key', async () => {
        vi.stubEnv('ORS_API_KEY', '');
        let calls = 0;
        vi.stubGlobal('fetch', vi.fn(async () => valhallaResponse(7.1 + ++calls * 0.15)));
        expect((await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, start))).toHaveLength(3);
        expect(calls).toBe(3);
    });
    it('detects a non-JSON Valhalla 429 and respects its cooldown', async () => {
        vi.stubEnv('ROUTING_PROVIDER', 'valhalla');
        const fetchMock = vi.fn(async () => new Response('Too many requests', { status: 429 }));
        vi.stubGlobal('fetch', fetchMock);
        await expect(generateCandidateRoutes('walking', 7.5, {}, start)).rejects.toMatchObject({ providerStatus: 'RATE_LIMITED', statusCode: 429 });
        expect(fetchMock).toHaveBeenCalledTimes(3);
        await expect(generateCandidateRoutes('walking', 7.5, {}, start)).rejects.toMatchObject({ providerStatus: 'RATE_LIMITED' });
        expect(fetchMock).toHaveBeenCalledTimes(3);
    });
    it('returns ranked ORS routes and accurate provider metadata through the generation endpoint', async () => {
        let calls = 0;
        vi.stubGlobal('fetch', vi.fn(async () => orsResponse(7.1 + ++calls * 0.1)));
        const app = express();
        app.use(express.json());
        app.use('/api/routes', routeRouter);
        const response = await request(app).post('/api/routes/generate').send({
            activity: 'running', targetDistanceKm: 7.5,
            preferences: { preferLoop: true, avoidMajorRoads: true, preferSidewalks: true }, startLocation: start,
        });
        expect(response.status).toBe(200);
        expect(response.body.routes).toHaveLength(5);
        expect(response.body.meta.providers).toEqual(['ors']);
        expect(response.body.routes[0].rank).toBe(1);
        expect(response.body.routes[0].reasoning).toContain('Sidewalk availability could not be verified');
    });
});
