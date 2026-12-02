import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { backtrackingRatio, preferredAccuracyKm, selectAccurateRoutes, trimOutAndBack } from '../services/routeAccuracy.js';
import { geometryDistanceKm, haversineDistanceKm, isValidGeometry } from '../services/routingGeometry.js';
import { getMaximumDistanceDeviationKm } from '../services/routingService.js';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
const origin = [0, 0];
beforeEach(() => {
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
    it('honors Groq comparison across distance and loop preferences', async () => {
        const ranked = await rankCandidateRoutes('running', 7.5, { preferLoop: true }, [
            candidate('exact', 7.5, square(7.5), false), candidate('near', 7.6), candidate('far', 9.38),
        ], async () => ({ rankedRouteIds: ['far', 'near', 'exact'],
            candidateReasons: ['far', 'near', 'exact'].map((routeId) => ({ routeId, reason: 'Preference explanation.' })),
            distanceInsight: 'The exact option matches 7.5 km.',
        }));
        expect(ranked.map((route) => route.id)).toEqual(['far', 'near', 'exact']);
        expect(ranked[0].reasoning).toContain('Preference explanation');
    });
});
