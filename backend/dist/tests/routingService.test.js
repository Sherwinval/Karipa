import { beforeEach, afterEach, describe, expect, it, vi } from 'vitest';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
import { generateCandidateRoutes, getMaximumDistanceDeviationKm, validateAndDeduplicateCandidateRoutes, } from '../services/routingService.js';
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
    }
    else {
        process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = originalMaximumDeviation;
    }
    if (originalAiRankingEnabled === undefined) {
        delete process.env.AI_ROUTE_RANKING_ENABLED;
    }
    else {
        process.env.AI_ROUTE_RANKING_ENABLED = originalAiRankingEnabled;
    }
    if (originalValhallaBaseUrl === undefined) {
        delete process.env.VALHALLA_BASE_URL;
    }
    else {
        process.env.VALHALLA_BASE_URL = originalValhallaBaseUrl;
    }
});
it('rejects route geometry that conflicts with the authoritative Valhalla distance', async () => {
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    vi.stubGlobal('fetch', vi.fn(async (_input, init) => {
        const body = JSON.parse(String(init?.body));
        return mockRouteResponse(1, body.locations[0].lat, body.locations[0].lon).json().then((payload) => new Response(JSON.stringify({
            ...payload,
            trip: {
                ...payload.trip,
                summary: { length: 10, time: 900 },
                legs: [{ ...payload.trip.legs[0], summary: { length: 10, time: 900 } }],
            },
        }), { status: 200 }));
    }));
    await expect(generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toMatchObject({
        name: 'RoutingServiceError',
        providerStatus: 'DISTANCE_GEOMETRY_MISMATCH',
    });
});
it('rejects fabricated route geometry that is materially inconsistent with Valhalla summary values', async () => {
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    vi.stubGlobal('fetch', vi.fn(async (_input, init) => {
        const body = JSON.parse(String(init?.body));
        const startLat = body.locations[0].lat;
        const startLon = body.locations[0].lon;
        const shortShape = encodePolyline([
            [startLat, startLon],
            [startLat + 0.002, startLon],
            [startLat + 0.003, startLon + 0.002],
            [startLat, startLon + 0.002],
            [startLat, startLon],
        ]);
        return new Response(JSON.stringify({
            trip: {
                legs: [{ shape: shortShape, summary: { length: 5, time: 900 } }],
                summary: { length: 5, time: 900 },
            },
        }), { status: 200 });
    }));
    await expect(generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toMatchObject({
        name: 'RoutingServiceError',
        providerStatus: 'DISTANCE_GEOMETRY_MISMATCH',
    });
});
function route(id, distanceKm, options = {}) {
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
function encodePolyline(points) {
    let previousLat = 0;
    let previousLon = 0;
    let encoded = '';
    for (const [lat, lon] of points) {
        const scaledLat = Math.round(lat * 1e6);
        const scaledLon = Math.round(lon * 1e6);
        for (const delta of [scaledLat - previousLat, scaledLon - previousLon]) {
            let value = delta < 0 ? ~(delta << 1) : delta << 1;
            while (value >= 0x20) {
                encoded += String.fromCharCode((0x20 | (value & 0x1f)) + 63);
                value >>= 5;
            }
            encoded += String.fromCharCode(value + 63);
        }
        previousLat = scaledLat;
        previousLon = scaledLon;
    }
    return encoded;
}
function mockRouteResponse(distanceKm, lat, lon) {
    const sideKm = distanceKm / 4;
    const latOffset = sideKm / 111.32;
    const lonOffset = sideKm / (111.32 * Math.cos(lat * Math.PI / 180));
    const shape = encodePolyline([
        [lat, lon],
        [lat + latOffset, lon],
        [lat + latOffset, lon + lonOffset],
        [lat, lon + lonOffset],
        [lat, lon],
    ]);
    return new Response(JSON.stringify({
        trip: {
            legs: [{ shape, summary: { length: distanceKm, time: 900 } }],
            summary: { length: distanceKm, time: 900 },
        },
    }), { status: 200 });
}
function candidateEvaluation(ids) {
    return {
        rankedRouteIds: ids,
        candidateReasons: ids.map((routeId) => ({ routeId, reason: `Reason for ${routeId}.` })),
        distanceInsight: 'Candidates are compared by their routed distances.',
    };
}
describe('route distance validation', () => {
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
            geometry: { type: 'LineString', coordinates: [[181, 14], [182, 14]] },
        };
        const stationary = {
            ...route('stationary', 5),
            geometry: { type: 'LineString', coordinates: [[120, 14], [120, 14]] },
        };
        const duplicatePoint = {
            ...route('duplicate-point', 5),
            geometry: {
                type: 'LineString',
                coordinates: [[120, 14], [120, 14], [120.02, 14]],
            },
        };
        const largeJump = {
            ...route('large-jump', 5),
            geometry: { type: 'LineString', coordinates: [[120, 14], [121, 14]] },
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
describe('Valhalla routing API generation', () => {
    it('requests Valhalla pedestrian route and measures returned geometry and distance', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        const requests = [];
        vi.stubGlobal('fetch', vi.fn(async (input, init) => {
            requests.push({ url: String(input), init: init ?? {} });
            const requestBody = JSON.parse(String(init?.body));
            return mockRouteResponse(4.8, requestBody.locations[0].lat, requestBody.locations[0].lon);
        }));
        const candidates = await generateCandidateRoutes('running', 5, {}, { latitude: 14.5995, longitude: 120.9842 });
        expect(requests.length).toBeGreaterThanOrEqual(24);
        expect(requests[0].url).toBe('http://localhost:8002/route');
        expect(JSON.parse(String(requests[0].init.body)).costing).toBe('pedestrian');
        expect(JSON.parse(String(requests[0].init.body)).locations[0].radius).toBe(150);
        expect(candidates).toHaveLength(1);
        expect(candidates[0].distanceMeters).toBe(4800);
        expect(candidates[0].geometry.coordinates[0]).toEqual([120.9842, 14.5995]);
        expect(candidates[0].geometry.coordinates.at(-1)).toEqual([120.9842, 14.5995]);
    });
    it('uses Valhalla bicycle mode without silently falling back to another provider', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        let requestCount = 0;
        vi.stubGlobal('fetch', vi.fn(async (_input, init) => {
            requestCount++;
            const requestBody = JSON.parse(String(init?.body));
            expect(requestBody.costing).toBe('bicycle');
            return mockRouteResponse(5, requestBody.locations[0].lat, requestBody.locations[0].lon);
        }));
        await generateCandidateRoutes('cycling', 5, { avoidMajorRoads: true, preferCyclingInfrastructure: true, avoidHills: true }, { latitude: 14.5995, longitude: 120.9842 });
        expect(requestCount).toBeGreaterThanOrEqual(24);
        const firstBody = JSON.parse(String(vi.mocked(fetch).mock.calls[0][1].body));
        expect(firstBody.costing_options.bicycle).toMatchObject({
            use_hills: 0.2,
            use_roads: 0.2,
            use_trails: 0.7,
        });
    });
    it('returns an explicit no-coverage error when Valhalla has no bicycle route', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({
            error_code: 171,
            error: 'No path could be found for input',
        }), { status: 404 })));
        await expect(generateCandidateRoutes('cycling', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toThrow('No cycling route is available for this area.');
    });
    it('rejects a malformed successful Valhalla response instead of returning an empty success', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({
            trip: { legs: [] },
        }), { status: 200 })));
        await expect(generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toMatchObject({
            name: 'RoutingServiceError',
            providerStatus: 'INVALID_RESPONSE',
        });
    });
    it('turns Valhalla timeouts into explicit routing errors', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        vi.stubGlobal('fetch', vi.fn(async () => {
            throw new DOMException('Request aborted', 'AbortError');
        }));
        await expect(generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toMatchObject({
            name: 'RoutingServiceError',
            statusCode: 504,
            providerStatus: 'TIMEOUT',
        });
    });
    it('requires a server-side VALHALLA_BASE_URL configuration', async () => {
        delete process.env.VALHALLA_BASE_URL;
        await expect(generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toThrow('VALHALLA_BASE_URL');
    });
});
describe('route ranking', () => {
    it('ranks by distance before preferences without excluding valid routes by default', async () => {
        process.env.AI_ROUTE_RANKING_ENABLED = 'false';
        const closest = route('closest', 9.9, { isLoop: false, majorRoadRatio: 0.9 });
        const preferredButFarther = route('preferred', 10.4, { isLoop: true, majorRoadRatio: 0 });
        const outOfRange = route('excluded', 12.01);
        const ranked = await rankCandidateRoutes('running', 10, { preferLoop: true, avoidMajorRoads: true }, [preferredButFarther, outOfRange, closest]);
        expect(ranked.map((item) => item.id)).toEqual(['closest', 'preferred', 'excluded']);
        expect(ranked[0].distanceKm).toBeCloseTo(9.9);
        expect(ranked[0].absoluteDistanceDeviationKm).toBeCloseTo(0.1);
        expect(ranked[0].percentageDistanceDeviation).toBeCloseTo(1);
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
        const aiRanker = vi.fn(async (_activity, _targetDistance, _preferences, _candidates) => candidateEvaluation(['beta', 'alpha']));
        const ranked = await rankCandidateRoutes('running', 5, {}, routes, aiRanker);
        expect(aiRanker).toHaveBeenCalledTimes(1);
        expect(aiRanker.mock.calls[0][3].map(({ id }) => id)).toEqual(['alpha', 'beta']);
        expect(ranked.map(({ id }) => id)).toEqual(['alpha', 'beta']);
        expect(ranked.every(({ rankingSource }) => rankingSource === 'ai_assisted')).toBe(true);
    });
    it('uses the AI ranker when the setting is omitted', async () => {
        delete process.env.AI_ROUTE_RANKING_ENABLED;
        const ranked = await rankCandidateRoutes('running', 5, {}, [route('alpha', 5), route('beta', 5.02)], async () => candidateEvaluation(['beta', 'alpha']));
        expect(ranked.map(({ id }) => id)).toEqual(['alpha', 'beta']);
        expect(ranked.every(({ rankingSource }) => rankingSource === 'ai_assisted')).toBe(true);
    });
    it('keeps smaller deviations first even when AI proposes a farther route', async () => {
        delete process.env.AI_ROUTE_RANKING_ENABLED;
        const aiRanker = vi.fn(async (_activity, _targetDistance, _preferences, _candidates) => candidateEvaluation(['farther', 'nearby', 'nearest']));
        const ranked = await rankCandidateRoutes('running', 5, {}, [route('nearest', 5), route('nearby', 5.02), route('farther', 5.2)], aiRanker);
        expect(aiRanker).toHaveBeenCalledTimes(1);
        expect(aiRanker.mock.calls[0][3].map(({ id }) => id)).toEqual(['nearest', 'nearby', 'farther']);
        expect(ranked.map(({ id }) => id)).toEqual(['nearest', 'nearby', 'farther']);
        expect(ranked.every(({ rankingSource }) => rankingSource === 'ai_assisted')).toBe(true);
    });
    it('uses Groq ranking regardless of the legacy ranking toggle', async () => {
        process.env.AI_ROUTE_RANKING_ENABLED = 'false';
        let aiCalled = false;
        const ranked = await rankCandidateRoutes('running', 5, {}, [route('alpha', 5), route('beta', 5)], async () => {
            aiCalled = true;
            return candidateEvaluation(['beta', 'alpha']);
        });
        expect(aiCalled).toBe(true);
        expect(ranked.map(({ id }) => id)).toEqual(['beta', 'alpha']);
        expect(ranked.every(({ rankingSource }) => rankingSource === 'ai_assisted')).toBe(true);
    });
    it('uses deterministic ranking when Groq is unavailable', async () => {
        process.env.AI_ROUTE_RANKING_ENABLED = 'true';
        delete process.env.GROQ_API_KEY;
        const ranked = await rankCandidateRoutes('running', 5, {}, [route('alpha', 5), route('beta', 5.02)]);
        expect(ranked.map(({ id }) => id)).toEqual(['alpha', 'beta']);
        expect(ranked.every(({ rankingSource }) => rankingSource === 'deterministic_fallback')).toBe(true);
    });
    const failingRankers = [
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
describe('interactive generation deadlines', () => {
    it('limits in-flight requests and stops after collecting three distinct routes', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        const pending = [];
        const fetchMock = vi.fn((_url, init) => new Promise((resolve) => {
            const body = JSON.parse(String(init?.body));
            const distance = 4.8 + pending.length * 0.15;
            pending.push(() => resolve(mockRouteResponse(distance, body.locations[0].lat, body.locations[0].lon)));
        }));
        vi.stubGlobal('fetch', fetchMock);
        const generated = generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 });
        expect(fetchMock).toHaveBeenCalledTimes(3);
        pending.forEach((resolve) => resolve());
        expect((await generated).length).toBe(3);
        expect(fetchMock).toHaveBeenCalledTimes(3);
    });
    it('relaxes sidewalk and major-road costs after strict candidates miss distance tolerance', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        const fetchMock = vi.fn(async (_url, init) => {
            const body = JSON.parse(String(init?.body));
            const strict = body.costing_options?.pedestrian?.sidewalk_factor === 0.5;
            return mockRouteResponse(strict ? 7 : 5, body.locations[0].lat, body.locations[0].lon);
        });
        vi.stubGlobal('fetch', fetchMock);
        const candidates = await generateCandidateRoutes('walking', 5, {
            preferLoop: true, avoidMajorRoads: true, preferSidewalks: true,
        }, { latitude: 14.5995, longitude: 120.9842 });
        const valid = validateAndDeduplicateCandidateRoutes(candidates, 5);
        expect(fetchMock.mock.calls.length).toBeGreaterThan(12);
        expect(valid.length).toBeGreaterThan(0);
        expect(valid.some((candidate) => candidate.generationNote?.includes('relaxed'))).toBe(true);
    });
    it('retains fast valid candidates when another provider never settles, including its body', async () => {
        vi.useFakeTimers();
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        let calls = 0;
        vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
            const body = JSON.parse(String(init?.body));
            if (++calls === 1)
                return { ok: true, json: () => new Promise(() => { }) };
            return mockRouteResponse(5, body.locations[0].lat, body.locations[0].lon);
        }));
        const generated = generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 });
        await vi.advanceTimersByTimeAsync(6000);
        expect((await generated).length).toBeGreaterThan(0);
    });
    it('falls back to deterministic ranking at 2500ms even if the ranker never settles', async () => {
        vi.useFakeTimers();
        delete process.env.AI_ROUTE_RANKING_ENABLED;
        const ranked = rankCandidateRoutes('walking', 5, {}, [route('close', 5)], () => new Promise(() => { }));
        await vi.advanceTimersByTimeAsync(2500);
        expect((await ranked)[0].rankingSource).toBe('deterministic_fallback');
        expect(vi.getTimerCount()).toBe(0);
    });
});
it('fails promptly without retry floods when the provider never responds', async () => {
    vi.useFakeTimers();
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    const fetchMock = vi.fn(() => new Promise(() => { }));
    vi.stubGlobal('fetch', fetchMock);
    const generated = generateCandidateRoutes('walking', 5, {
        preferLoop: true, avoidMajorRoads: true, preferSidewalks: true,
    }, { latitude: 14.5995, longitude: 120.9842 });
    const failed = expect(generated).rejects.toMatchObject({ providerStatus: 'TIMEOUT', statusCode: 504 });
    await vi.advanceTimersByTimeAsync(6000);
    await failed;
    expect(fetchMock).toHaveBeenCalledTimes(3);
    expect(vi.getTimerCount()).toBe(0);
});
it('gives a slow but responsive provider enough time to return three options', async () => {
    vi.useFakeTimers();
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    let calls = 0;
    vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
        const body = JSON.parse(String(init?.body));
        const distance = 7.2 + (++calls) * 0.15;
        await new Promise((resolve) => setTimeout(resolve, 4500));
        return mockRouteResponse(distance, body.locations[0].lat, body.locations[0].lon);
    }));
    const generated = generateCandidateRoutes('walking', 7.5, { preferLoop: true }, { latitude: 14.5995, longitude: 120.9842 });
    await vi.advanceTimersByTimeAsync(4500);
    expect((await generated).length).toBe(3);
    expect(calls).toBe(3);
});
it('caps both generation passes at the shared overall deadline', async () => {
    vi.useFakeTimers();
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    vi.stubGlobal('fetch', vi.fn(() => new Promise(() => { })));
    const generated = generateCandidateRoutes('walking', 5, { preferLoop: true }, { latitude: 14.5995, longitude: 120.9842 }, { deadlineAt: Date.now() + 4500 });
    const failed = expect(generated).rejects.toMatchObject({ providerStatus: 'TIMEOUT', statusCode: 504 });
    await vi.advanceTimersByTimeAsync(4500);
    await failed;
    expect(vi.getTimerCount()).toBe(0);
});
it('recovers three distinct routes from a narrow known road corridor', async () => {
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    let first = true;
    vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
        const body = JSON.parse(String(init?.body));
        const start = body.locations[0];
        if (first) {
            first = false;
            return mockRouteResponse(7.5, start.lat, start.lon);
        }
        const waypoint = body.locations[1];
        const northKm = (waypoint.lat - start.lat) * 111.32;
        if (body.locations.length === 3 && Math.abs(waypoint.lon - start.lon) < 0.000001 &&
            northKm > 0.1 && northKm < 1.5) {
            return mockRouteResponse(northKm * 2, start.lat, start.lon);
        }
        return new Response(JSON.stringify({ error_code: 171 }), { status: 400 });
    }));
    const candidates = await generateCandidateRoutes('walking', 7.5, { preferLoop: true }, { latitude: 14.5995, longitude: 120.9842 });
    expect(candidates.length).toBeGreaterThanOrEqual(3);
    expect(candidates.some((route) => route.id.startsWith('network-'))).toBe(true);
    expect(new Set(candidates.map((route) => JSON.stringify(route.geometry))).size).toBe(candidates.length);
});
it('rejects geometry whose endpoints do not return near the requested start', async () => {
    process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
    vi.stubGlobal('fetch', vi.fn(async (_url, init) => {
        const body = JSON.parse(String(init?.body));
        return mockRouteResponse(5, body.locations[0].lat + 0.02, body.locations[0].lon);
    }));
    await expect(generateCandidateRoutes('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toMatchObject({ providerStatus: 'ENDPOINT_SNAP_FAILED' });
});
it('keeps nearby but distinct road geometries instead of treating them as duplicates', () => {
    const first = route('first-road', 5, { coordinates: [[120, 14], [120.01, 14], [120.02, 14]] });
    const second = route('parallel-road', 5, { coordinates: [[120, 14], [120.01, 14.0002], [120.02, 14]] });
    expect(validateAndDeduplicateCandidateRoutes([first, second], 5)).toHaveLength(2);
});
