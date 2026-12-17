import { measureLine, pointAtDistance, projectOnSegment, sliceLine, type Point } from './corridorGeometry.js';
import { resolveCorridor } from './popularCorridorQuery.js';
import { haversineDistanceKm } from './routingGeometry.js';
import { analyzeLoop, isTrueLoop } from './loopMetrics.js';
import { generateCandidateRoutes, RoutingServiceError, validateAndDeduplicateCandidateRoutes, type CandidateRoute, type RoutePreferences, type StartLocation } from './routingService.js';
import { buildOrsDirectionsRequest, parseRoute, requestDirections } from './orsDirections.js';
import { callValhalla } from './valhallaService.js';
import { withinDeadline } from './deadline.js';
import { generateOrsCandidateRoutes } from './openRouteService.js';
export function planStretch(points: Point[], home: Point, target: number, tolerance: number) {
    const km = measureLine(points), length = km[km.length - 1];
    let nearest = Infinity, at = 0;
    for (let i = 1; i < points.length; i++) {
        const p = projectOnSegment(home, points[i - 1], points[i]);
        if (p.distanceKm < nearest) {
            nearest = p.distanceKm;
            at = km[i - 1] + p.fraction * (km[i] - km[i - 1]);
        }
    }
    if (2 * nearest > target + tolerance) {
        const suggestedMinDistanceKm = Math.ceil((2 * nearest + 0.5) * 2) / 2;
        return { suggestedMinDistanceKm, corridorNotice: `This corridor is about ${nearest.toFixed(1)} km away. Increase your target to at least ${suggestedMinDistanceKm.toFixed(1)} km.` };
    }
    const bounds = (size: number) => {
        const left = Math.max(0, Math.min(length - size, at - size / 2));
        return [left, left + size];
    };
    let lo = 0, hi = length;
    for (let i = 0; i < 20; i++) {
        const mid = (lo + hi) / 2, [a, b] = bounds(mid);
        const cost = mid + haversineDistanceKm(home, pointAtDistance(points, km, a)) + haversineDistanceKm(home, pointAtDistance(points, km, b));
        if (cost <= target)
            lo = mid;
        else
            hi = mid;
    }
    const [a, b] = bounds(lo);
    return { stretch: sliceLine(points, km, a, b) };
}
export function corridorCoverage(stretch: Point[], line: Point[]) {
    const km = measureLine(stretch), length = km[km.length - 1];
    const count = Math.max(1, Math.ceil(length / 0.015));
    let covered = 0;
    for (let i = 0; i < count; i++) {
        const p = pointAtDistance(stretch, km, length * (i + 0.5) / count);
        if (line.some((end, j) => j > 0 && projectOnSegment(p, line[j - 1], end).distanceKm <= 0.03))
            covered++;
    }
    return Math.round(100 * covered / count);
}
export async function generateViaCorridor(id: string, activity: string, target: number, prefs: RoutePreferences, start: StartLocation, deadlineAt: number) {
    const corridor = await withinDeadline(resolveCorridor(id), Math.min(1500, deadlineAt - Date.now()));
    if (!corridor)
        throw new RoutingServiceError('This corridor is unavailable or no longer meets the community privacy threshold.', 404, 'CORRIDOR_NOT_FOUND');
    const home: Point = [start.longitude, start.latitude];
    const tolerance = Number(process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM || 0.5);
    if (!Number.isFinite(tolerance) || tolerance <= 0) {
        throw new Error('ROUTE_MAX_DISTANCE_DEVIATION_KM must be a positive number');
    }
    const plan = planStretch(corridor.coordinates, home, target, tolerance);
    const regular = withinDeadline(generateCandidateRoutes(activity, target, prefs, start, { deadlineAt }), deadlineAt - Date.now());
    const stretch = plan.stretch;
    async function guided(reverse: boolean, valhalla: boolean, stretch = plan.stretch,
        allowCalibration = true): Promise<CandidateRoute | undefined> {
        if (!stretch || Date.now() + 150 >= deadlineAt)
            return;
        const km = measureLine(stretch), length = km[km.length - 1];
        if (length < 0.045)
            return;
        const anchors = [stretch[0], pointAtDistance(stretch, km, length / 2), stretch[stretch.length - 1]];
        if (reverse)
            anchors.reverse();
        const exit = anchors[2];
        if (reverse && prefs.preferLoop) {
            const mid: Point = [(exit[0] + home[0]) / 2, (exit[1] + home[1]) / 2];
            const scale = Math.max(0.01, Math.cos(mid[1] * Math.PI / 180));
            const dx = (home[0] - exit[0]) * scale, dy = home[1] - exit[1], norm = Math.hypot(dx, dy);
            const returnKm = Math.max(0, target - length - haversineDistanceKm(home, anchors[0]));
            const directKm = haversineDistanceKm(exit, home);
            const lateralDegrees = Math.max(0.0007, Math.sqrt(Math.max(0, returnKm ** 2 - directKm ** 2)) / 222);
            anchors.push([mid[0] - (norm ? dy / norm : 1) * lateralDegrees / scale,
                mid[1] + (norm ? dx / norm : 0) * lateralDegrees]);
        }
        // When the pin already lies on an end of the stretch, the start/finish
        // waypoint serves that anchor. Consecutive identical stops break ORS.
        if (haversineDistanceKm(home, anchors[0]) < 0.015) anchors.shift();
        if (haversineDistanceKm(home, anchors[anchors.length - 1]) < 0.015) anchors.pop();
        if (anchors.length < 2) return;
        const coords = [home, ...anchors, home];
        const timeout = Math.min(3000, deadlineAt - Date.now());
        const routeId = `corridor-${valhalla ? 'valhalla' : 'ors'}-${Number(reverse)}`;
        let route: CandidateRoute;
        if (valhalla) {
            const result = await withinDeadline(callValhalla(activity, coords.map(([x, y]) => [y, x]), prefs, timeout), timeout);
            if (!result)
                return;
            route = { id: routeId, name: 'Loop route', activityType: activity, provider: 'valhalla', access: result.access,
                distanceKm: result.distanceMeters / 1000, distanceMeters: result.distanceMeters, durationSeconds: result.durationSeconds,
                geometry: { type: 'LineString', coordinates: result.coordinates }, features: { distanceDeltaKm: Math.abs(result.distanceMeters / 1000 - target), isLoop: false, roadTypes: [] } };
        }
        else {
            const body = buildOrsDirectionsRequest(activity, target, prefs, start, 0, anchors[0]);
            body.coordinates = coords;
            body.radiuses = coords.map(() => 45);
            const { accessIntervals: _intervals, ...parsed } = parseRoute(
                await requestDirections(activity, body, timeout), activity, target, prefs, start, routeId, false);
            route = parsed;
        }
        if (Math.abs(route.distanceMeters / 1000 - target) > tolerance) {
            if (allowCalibration && !reverse && !valhalla && route.distanceKm > target &&
                Date.now() + 500 < deadlineAt) {
                const adjusted = planStretch(corridor!.coordinates, home, target * target / route.distanceKm, tolerance);
                if (adjusted.stretch) return guided(false, false, adjusted.stretch, false);
            }
            return;
        }
        const line = route.geometry.coordinates;
        const metrics = analyzeLoop(line);
        const signedArea = line.reduce((area, [x, y], i) => i === 0 ? area :
            area + (line[i - 1][0] - home[0]) * (y - home[1]) -
            (line[i - 1][1] - home[1]) * (x - home[0]), 0);
        const enclosureSquareMeters = Math.round(Math.abs(signedArea) / 2 * 111195 ** 2 * Math.cos(home[1] * Math.PI / 180));
        const isLoop = isTrueLoop(metrics) && enclosureSquareMeters > 0;
        const coverage = corridorCoverage(stretch, route.geometry.coordinates);
        if (coverage < 50)
            return;
        return { ...route, name: isLoop ? 'Loop route' : 'Out-and-back route', viaPopularCorridor: true, corridorId: id,
            corridorTitle: corridor!.title, corridorCoveragePercent: coverage,
            preferenceMetadata: { ...route.preferenceMetadata, dynamicCosting: true, isLoop, backtrackingRatio: metrics.retraceRatio },
            features: { ...route.features, isLoop, isClosedLoop: isLoop, closureMeters: metrics.closureMeters,
                enclosureSquareMeters, retraceRatio: metrics.retraceRatio, backtrackingRatio: metrics.retraceRatio } };
    }
    const [ordinary, ...attempts] = await Promise.allSettled([regular, ...(stretch ? [guided(false, false), guided(true, false),
            ...(process.env.VALHALLA_BASE_URL ? [guided(false, true)] : [])] : [])]);
    const guidedRoutes = attempts.flatMap(r => r.status === 'fulfilled' && r.value && !Array.isArray(r.value) ? [r.value] : []);
    const qualified = validateAndDeduplicateCandidateRoutes(guidedRoutes, target).slice(0, 2);
    if (ordinary.status === 'rejected' && !qualified.length && !plan.corridorNotice)
        throw ordinary.reason;
    const safeAndClose = (r: CandidateRoute) => !r.access?.externalKm && Math.abs(r.distanceMeters / 1000 - target) <= tolerance;
    const regularRoutes: CandidateRoute[] = ordinary.status === 'fulfilled' && Array.isArray(ordinary.value) ? ordinary.value.filter(safeAndClose) : [];
    if (ordinary.status === 'fulfilled' && qualified.length + regularRoutes.length < 3 && prefs.preferLoop &&
        Date.now() + 800 < deadlineAt) {
        const alternatives = await withinDeadline(generateOrsCandidateRoutes(activity, target, { ...prefs, preferLoop: false },
            start, { deadlineAt, passId: 'corridor-alternative', calibrate: false }), deadlineAt - Date.now()).catch(() => []);
        regularRoutes.push(...alternatives.filter(safeAndClose));
    }
    return { candidates: [...qualified, ...regularRoutes],
        corridorNotice: plan.corridorNotice ?? (qualified.length ? undefined : 'No corridor route met your distance and access requirements.'),
        suggestedMinDistanceKm: plan.suggestedMinDistanceKm, tolerance };
}
