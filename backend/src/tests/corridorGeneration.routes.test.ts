import express from 'express';
import request from 'supertest';
import { beforeEach, afterEach, expect, it, vi } from 'vitest';
import { routeRouter } from '../routes/routes.js';
import { measureLine, type Point } from '../services/corridorGeometry.js';
import { buildRouteComparisonPrompt } from '../services/groqComparison.js';
const mocks = vi.hoisted(() => ({ resolve: vi.fn(), regular: vi.fn(), directions: vi.fn() }));
vi.mock('../services/popularCorridorQuery.js', async (orig) => ({ ...await orig<typeof import('../services/popularCorridorQuery.js')>(), resolveCorridor: mocks.resolve }));
vi.mock('../services/routingService.js', async (orig) => ({ ...await orig<typeof import('../services/routingService.js')>(), generateCandidateRoutes: mocks.regular }));
vi.mock('../services/orsDirections.js', async (orig) => ({ ...await orig<typeof import('../services/orsDirections.js')>(), requestDirections: mocks.directions }));
vi.mock('../services/routeLocationNaming.js', () => ({ assignLocationRouteNames: async (routes: unknown) => routes }));
const app = express();
app.use(express.json());
app.use('/api/routes', routeRouter);
const home: Point = [121, 14];
function generate() {
    return request(app).post('/api/routes/generate').send({ corridorId: 'shared', activity: 'running', targetDistanceKm: 2,
        startLocation: { latitude: 14, longitude: 121 }, preferences: { preferLoop: true } });
}
beforeEach(() => {
    vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '0.2');
    vi.stubEnv('GROQ_ENABLED', 'false');
    vi.stubEnv('AI_ROUTE_RANKING_ENABLED', 'false');
    vi.stubEnv('VALHALLA_BASE_URL', '');
    mocks.regular.mockResolvedValue([1, 2, 3].map(i => ({ id: 'regular' + i, name: 'Loop route', provider: 'ors', distanceMeters: 2000,
        distanceKm: 2, durationSeconds: 600, geometry: { type: 'LineString', coordinates: [home, [121 - i * 0.001, 14.005], [121.001, 14.003 * i], home] },
        activityType: 'running', features: { distanceDeltaKm: 0, isLoop: true, roadTypes: [] } })));
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.resetAllMocks(); });
it('returns regular routes and a distance hint without corridor provider requests', async () => {
    mocks.resolve.mockResolvedValue({ title: 'Stretch', coordinates: [[121, 14.04], [121.02, 14.04]] });
    const { body } = await generate().expect(200);
    expect(body.routes.length).toBeGreaterThan(0);
    expect(body.meta.suggestedMinDistanceKm).toBe(9.5);
    expect(mocks.directions).not.toHaveBeenCalled();
});
it('routes ordered anchors and returns measured coverage alongside regular options', async () => {
    mocks.resolve.mockResolvedValue({ title: 'Shared stretch', coordinates: [[121, 14.001], [121.025, 14.001]] });
    mocks.directions.mockImplementation(async (_activity, body) => {
        const coords = body.coordinates as Point[];
        const lengths = measureLine(coords);
        const values = [[0, coords.length - 1, 0]];
        return { features: [{ geometry: { type: 'LineString', coordinates: coords }, properties: {
                        summary: { distance: lengths[lengths.length - 1] * 1000, duration: 600 }, extras: { waycategory: { values }, tollways: { values }, roadaccessrestrictions: { values } }
                    } }] };
    });
    const { body } = await generate().expect(200);
    const guided = body.routes.filter((r: {
        viaPopularCorridor?: boolean;
    }) => r.viaPopularCorridor);
    expect(guided.length).toBeGreaterThanOrEqual(1);
    expect(guided.length).toBeLessThanOrEqual(2);
    expect(guided[0].corridorCoveragePercent).toBe(100);
    expect(body.routes.length).toBeGreaterThan(guided.length);
    expect(mocks.directions.mock.calls[0][1].coordinates).toHaveLength(5);
    const prompt = buildRouteComparisonPrompt('running', 2, {}, [{ ...guided[0], isLoop: false }]);
    expect(prompt).toContain('"corridorCoveragePercent":100');
    expect(prompt).not.toMatch(/Shared stretch|"coordinates"/);
});

it('uses through waypoints in Valhalla and keeps unsafe alternatives out', async () => {
    vi.stubEnv('VALHALLA_BASE_URL', 'http://valhalla-corridor.test');
    mocks.resolve.mockResolvedValue({ title: 'Shared stretch', coordinates: [[121, 14.001], [121.025, 14.001]] });
    mocks.directions.mockRejectedValue(new Error('ORS unavailable'));
    const provider = vi.fn(async (_: unknown, init?: RequestInit) => {
        const request = JSON.parse(String(init?.body));
        expect(request.locations.map((location: {type:string}) => location.type))
            .toEqual(['break', 'through', 'through', 'through', 'break']);
        expect(request.locations[2].radius).toBe(45);
        expect(request.costing_options.pedestrian).toMatchObject({ use_highways: 0, use_tolls: 0, destination_only_penalty: 2800 });
        return new Response(JSON.stringify({ trip: { legs: [{ maneuvers: [{ has_toll: true }] }] } }));
    });
    vi.stubGlobal('fetch', provider);
    const startedAt = Date.now();
    const { body } = await generate().expect(200);
    expect(provider).toHaveBeenCalledTimes(1);
    expect(body.routes.every((route: {viaPopularCorridor?:boolean}) => !route.viaPopularCorridor)).toBe(true);
    expect(body.meta.corridorNotice).toBeTruthy();
    expect(Date.now() - startedAt).toBeLessThan(12000);
});
