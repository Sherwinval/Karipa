import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { backtrackingRatio, destinationCoordinate, preferredAccuracyKm, selectAccurateRoutes, trimOutAndBack } from '../services/routeAccuracy.js';
import { geometryDistanceKm, haversineDistanceKm, isValidGeometry } from '../services/routingGeometry.js';
import { generateCandidateRoutes, getMaximumDistanceDeviationKm } from '../services/routingService.js';
import { generateOsrmCandidateRoutes, osrmEndpoint } from '../services/osrmService.js';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
const origin = [0, 0];
const start = { latitude: 0, longitude: 0 };
beforeEach(() => {
    vi.stubEnv('ROUTING_PROVIDER', 'osrm');
    vi.stubEnv('OSRM_FOOT_BASE_URL', 'https://foot.example.test');
    vi.stubEnv('OSRM_BICYCLE_BASE_URL', 'https://bicycle.example.test');
    vi.stubEnv('OSRM_FOOT_PROFILE', 'foot');
    vi.stubEnv('OSRM_BICYCLE_PROFILE', 'bicycle');
    vi.stubEnv('GROQ_ENABLED', 'false');
    vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '');
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.useRealTimers(); });
function square(distance, bearing = 0) {
    const angle = bearing * Math.PI / 180;
    const side = distance / 4 / 111.195;
    const a = [Math.sin(angle) * side, Math.cos(angle) * side];
    const c = [Math.cos(angle) * side, -Math.sin(angle) * side];
    return [origin, a, [a[0] + c[0], a[1] + c[1]], c, origin];
}
function candidate(id, distance, points = square(distance), isLoop = true) {
    return { id, name: id, activityType: 'running', distanceKm: distance, distanceMeters: distance * 1000,
        durationSeconds: distance * 300, geometry: { type: 'LineString', coordinates: points },
        features: { isLoop, distanceDeltaKm: Math.abs(distance - 7.5), roadTypes: [] } };
}
function response(points, distance = geometryDistanceKm(points)) {
    return new Response(JSON.stringify({ code: 'Ok', routes: [{ distance: distance * 1000,
                duration: distance * 300, geometry: { type: 'LineString', coordinates: points } }] }));
}
describe('exact distance geometry', () => {
    it.each([0.2, 1, 7.5])('slices and interpolates an out-and-back to %s km', (target) => {
        const outbound = [[0, 0], [0.01, 0], [0.02, 0], [0.03, 0], [0.04, 0], [0.05, 0]];
        const duration = 1200;
        const result = trimOutAndBack(outbound, duration, target);
        expect(result).not.toBeNull();
        expect(result.distanceKm).toBeCloseTo(target, 7);
        expect(Math.abs(result.distanceKm - target)).toBeLessThan(0.05);
        expect(result.coordinates[0]).toEqual(result.coordinates.at(-1));
        expect(isValidGeometry(result.coordinates)).toBe(true);
        expect(result.durationSeconds).toBe(Math.round(duration * target / geometryDistanceKm(outbound)));
        expect(outbound).toHaveLength(6);
    });
    it('does not invent extra geometry when an outbound route is too short', () => {
        expect(trimOutAndBack([[0, 0], [0.001, 0]], 100, 7.5)).toBeNull();
        expect(trimOutAndBack([[0, 0], [0, 0]], 100, 7.5)).toBeNull();
    });
    it('handles an exact vertex turnaround without a duplicated stationary segment', () => {
        const outbound = [[0, 0], [0.01, 0], [0.02, 0]];
        const target = 2 * haversineDistanceKm(outbound[0], outbound[1]);
        const result = trimOutAndBack(outbound, 1000, target);
        expect(result.coordinates).toEqual([outbound[0], outbound[1], outbound[0]]);
        expect(result.distanceKm).toBeCloseTo(target, 8);
    });
    it('detects a dead-end spur while leaving a clean loop unpenalized', () => {
        const loop = square(7.5);
        const spur = [loop[1][0] - 0.005, loop[1][1]];
        const spurred = [loop[0], loop[1], spur, loop[1], ...loop.slice(2)];
        expect(backtrackingRatio(loop)).toBe(0);
        expect(backtrackingRatio(spurred)).toBeGreaterThan(0.04);
        const selected = selectAccurateRoutes([
            candidate('spur', 7.5, spurred), candidate('clean-a', 7.52),
            candidate('clean-b', 7.53, square(7.53, 90)), candidate('clean-c', 7.54, square(7.54, 180)),
        ], 7.5);
        expect(selected.map((route) => route.id)).toEqual(['clean-a', 'clean-b', 'clean-c']);
    });
    it('includes wider distances only to fill a missing third option', () => {
        const routes = [candidate('near-a', 7.5), candidate('near-b', 7.6),
            candidate('wide-a', 9.38), candidate('wide-b', 10)];
        expect(selectAccurateRoutes(routes, 7.5).map((route) => route.id)).toEqual(['near-a', 'near-b', 'wide-a']);
        routes.push(candidate('near-c', 7.65));
        expect(selectAccurateRoutes(routes, 7.5).map((route) => route.id)).toEqual(['near-a', 'near-b', 'near-c']);
        expect(preferredAccuracyKm(7.5)).toBe(0.30);
    });
    it('prevents an old broad tolerance setting from widening the accuracy band', () => {
        vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '1.5');
        expect(getMaximumDistanceDeviationKm(7.5)).toBe(0.30);
        vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '0.1');
        expect(getMaximumDistanceDeviationKm(7.5)).toBe(0.1);
        expect(preferredAccuracyKm(7.5)).toBe(0.1);
    });
    it('keeps distance first even when Groq prefers a less accurate loop', async () => {
        const ranked = await rankCandidateRoutes('running', 7.5, { preferLoop: true }, [
            candidate('exact', 7.5, square(7.5), false), candidate('near', 7.6), candidate('far', 9.38),
        ], async () => ({ rankedRouteIds: ['far', 'near', 'exact'],
            candidateReasons: ['far', 'near', 'exact'].map((routeId) => ({ routeId, reason: 'Preference explanation.' })),
            distanceInsight: 'The exact option matches 7.5 km.',
        }));
        expect(ranked.map((route) => route.id)).toEqual(['exact', 'near', 'far']);
        expect(ranked[0].reasoning).toContain('Preference explanation');
    });
});
describe('OSRM calibrated generation', () => {
    function mockNetwork(illegalReturn = false) {
        const loopRadii = [];
        const outboundRoutes = [];
        const fetchMock = vi.fn(async (input) => {
            const url = new URL(String(input));
            expect(url.searchParams.get('geometries')).toBe('geojson');
            expect(url.searchParams.get('overview')).toBe('full');
            const points = url.pathname.split('/').at(-1).split(';').map((point) => point.split(',').map(Number));
            if (points.length > 2) {
                const radius = haversineDistanceKm(origin, points[1]);
                loopRadii.push(radius);
                const initial = 7.5 / (2 * Math.PI * 1.3);
                const actual = 9.38 * radius / initial;
                const bearing = Math.round(Math.atan2(points[1][0], points[1][1]) * 180 / Math.PI);
                return response(square(actual, bearing), actual);
            }
            if (haversineDistanceKm(points[0], origin) < 1e-8) {
                const bearing = Math.round(Math.atan2(points[1][0], points[1][1]) * 180 / Math.PI);
                const line = [origin, ...[1, 2, 3, 4].map((km) => destinationCoordinate(origin, km, bearing)), points[1]];
                outboundRoutes.push(line);
                return response(line);
            }
            const outbound = outboundRoutes.find((line) => haversineDistanceKm(line[1], points[0]) < haversineDistanceKm(origin, points[0]));
            const back = [points[0], ...outbound.filter((point) => haversineDistanceKm(origin, point) < 3.75 - 1e-6).reverse()];
            if (illegalReturn)
                back[1] = [back[1][0] + 0.002, back[1][1] + 0.002];
            return response(back);
        });
        vi.stubGlobal('fetch', fetchMock);
        return { loopRadii, fetchMock };
    }
    it('rescales four 9.38 km probes with target/actual and returns 3-5 accurate options', async () => {
        const { loopRadii } = mockNetwork();
        const routes = await generateCandidateRoutes('running', 7.5, { preferLoop: true }, start);
        expect(loopRadii).toHaveLength(8);
        for (let bearing = 0; bearing < 4; bearing++) {
            expect(loopRadii[bearing]).toBeCloseTo(7.5 / (2 * Math.PI * 1.3), 8);
            expect(loopRadii[bearing + 4] / loopRadii[bearing]).toBeCloseTo(7.5 / 9.38, 8);
        }
        expect(routes.length).toBeGreaterThanOrEqual(3);
        expect(routes.length).toBeLessThanOrEqual(5);
        expect(routes.every((route) => Math.abs(route.distanceKm - 7.5) < 0.05)).toBe(true);
        expect(routes.some((route) => route.features.calibrated)).toBe(true);
        expect(routes.some((route) => route.features.distanceMethod === 'trimmed_geometry')).toBe(true);
        expect(new Set(routes.map((route) => JSON.stringify(route.geometry))).size).toBe(routes.length);
    });
    it('rejects mirrored cycling paths when OSRM cannot route the same road in reverse', async () => {
        const { fetchMock } = mockNetwork(true);
        const routes = await generateCandidateRoutes('cycling', 7.5, { preferLoop: true }, start);
        expect(routes.some((route) => route.features.distanceMethod === 'trimmed_geometry')).toBe(false);
        expect(routes.length).toBeGreaterThanOrEqual(3);
        expect(fetchMock.mock.calls.every(([url]) => String(url).includes('bicycle.example.test/route/v1/bicycle/'))).toBe(true);
    });
    it.each(['walking', 'jogging', 'running'])('uses only the foot dataset for %s', (activity) => {
        expect(osrmEndpoint(activity)).toEqual({ baseUrl: 'https://foot.example.test', profile: 'foot' });
    });
    it('refuses driving profiles and missing activity datasets without calling a car server', async () => {
        const fetchMock = vi.fn();
        vi.stubGlobal('fetch', fetchMock);
        vi.stubEnv('OSRM_FOOT_PROFILE', 'driving');
        await expect(generateOsrmCandidateRoutes('running', 7.5, {}, start)).rejects.toMatchObject({ providerStatus: 'MISSING_ACTIVITY_PROFILE' });
        vi.stubEnv('OSRM_FOOT_PROFILE', 'foot');
        vi.stubEnv('OSRM_BICYCLE_BASE_URL', '');
        await expect(generateOsrmCandidateRoutes('cycling', 7.5, {}, start)).rejects.toMatchObject({ providerStatus: 'MISSING_ACTIVITY_PROFILE' });
        expect(fetchMock).not.toHaveBeenCalled();
    });
    it('bounds a provider whose response body never settles', async () => {
        vi.useFakeTimers();
        const fetchMock = vi.fn(async () => ({ ok: true, status: 200, json: () => new Promise(() => { }) }));
        vi.stubGlobal('fetch', fetchMock);
        const generated = generateOsrmCandidateRoutes('walking', 7.5, {}, start);
        const failed = expect(generated).rejects.toMatchObject({ providerStatus: 'TIMEOUT' });
        await vi.advanceTimersByTimeAsync(3500);
        await failed;
        expect(fetchMock).toHaveBeenCalledTimes(4);
        expect(vi.getTimerCount()).toBe(0);
    });
});
