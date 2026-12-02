import { generateOrsCandidateRoutes } from './openRouteService.js';
import { generateValhallaCandidateRoutes } from './valhallaCandidates.js';
import { normalizeCandidate } from './routeCandidate.js';
import { preferredAccuracyKm, selectAccurateRoutes } from './routeAccuracy.js';
import { getRoutingConfig } from '../config/routing.js';
import { RoutingServiceError } from './routingErrors.js';
import { isValidGeometry, geometryFingerprint, geometriesOverlap } from './routingGeometry.js';
export { RoutingServiceError } from './routingErrors.js';
export function getMaximumDistanceDeviationKm(targetDistanceKm = 0, relaxed = false) {
    const configuredValue = process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM?.trim();
    if (!configuredValue) {
        return relaxed ? Math.max(1.5, targetDistanceKm * 0.30) : preferredAccuracyKm(targetDistanceKm || 7.5);
    }
    const maximumDeviationKm = Number(configuredValue);
    if (!Number.isFinite(maximumDeviationKm) || maximumDeviationKm <= 0) {
        throw new Error('ROUTE_MAX_DISTANCE_DEVIATION_KM must be a positive number');
    }
    return relaxed ? maximumDeviationKm : Math.min(maximumDeviationKm, preferredAccuracyKm(targetDistanceKm || 7.5));
}
/**
 * Treat the routing engine's distance as authoritative; never qualify a route
 * from its requested waypoints or its rounded display distance.
 */
export function validateAndDeduplicateCandidateRoutes(routes, targetDistanceKm, options = {}) {
    if (!Number.isFinite(targetDistanceKm) || targetDistanceKm <= 0)
        return [];
    const maximumDistanceDeviationKm = getMaximumDistanceDeviationKm(targetDistanceKm);
    const seenGeometries = new Set();
    const seenIds = new Set();
    const validRoutes = [];
    for (const route of routes) {
        if (!route ||
            typeof route !== 'object' ||
            typeof route.id !== 'string' ||
            !/^[A-Za-z0-9_-]{1,100}$/.test(route.id) ||
            seenIds.has(route.id))
            continue;
        const distanceMeters = route.distanceMeters;
        if (!Number.isFinite(distanceMeters) ||
            distanceMeters <= 0 ||
            !Number.isFinite(route.durationSeconds) || route.durationSeconds <= 0 ||
            !route.geometry ||
            route.geometry.type !== 'LineString' ||
            !isValidGeometry(route.geometry.coordinates)) {
            continue;
        }
        const distanceKm = distanceMeters / 1000;
        const distanceDeltaKm = Math.abs(distanceKm - targetDistanceKm);
        if (options.enforceDistanceTolerance === true &&
            maximumDistanceDeviationKm !== undefined &&
            distanceDeltaKm > maximumDistanceDeviationKm + 1e-9)
            continue;
        const fingerprint = geometryFingerprint(route.geometry.coordinates);
        if (seenGeometries.has(fingerprint) || validRoutes.some(other => geometriesOverlap(other.geometry.coordinates, route.geometry.coordinates)))
            continue;
        seenGeometries.add(fingerprint);
        seenIds.add(route.id);
        const features = route.features ?? {};
        validRoutes.push({
            ...route,
            distanceKm,
            features: {
                ...features,
                distanceDeltaKm,
                isLoop: Boolean(features.isLoop),
                roadTypes: Array.isArray(features.roadTypes) ? features.roadTypes : [],
                sidewalkRatio: typeof features.sidewalkRatio === 'number' && Number.isFinite(features.sidewalkRatio)
                    ? features.sidewalkRatio
                    : undefined,
                majorRoadRatio: typeof features.majorRoadRatio === 'number' && Number.isFinite(features.majorRoadRatio)
                    ? features.majorRoadRatio
                    : undefined,
                cyclingLaneRatio: typeof features.cyclingLaneRatio === 'number' && Number.isFinite(features.cyclingLaneRatio)
                    ? features.cyclingLaneRatio
                    : undefined,
                elevationGainM: typeof features.elevationGainM === 'number' && Number.isFinite(features.elevationGainM)
                    ? features.elevationGainM
                    : undefined,
            },
        });
    }
    return validRoutes;
}
/** ORS always runs; optional preference costing cannot prevent baseline routing. */
export async function generateCandidateRoutes(activity, targetDistanceKm, preferences, startLocation, options = {}) {
    const config = getRoutingConfig();
    const deadlineAt = options.deadlineAt ?? Date.now() + 12000;
    const args = [activity, targetDistanceKm, preferences, startLocation];
    const [primary, supporting] = await Promise.allSettled([
        generateOrsCandidateRoutes(...args, { deadlineAt: Math.min(deadlineAt, Date.now() + 6500) }),
        config.valhallaBaseUrl
            ? generateValhallaCandidateRoutes(...args, { deadlineAt: Math.min(deadlineAt, Date.now() + 3800) })
            : Promise.resolve([]),
    ]);
    if (supporting.status === 'rejected' || (config.valhallaBaseUrl && supporting.value.length === 0)) {
        console.warn('Valhalla supporting generation unavailable; using ORS routes.');
    }
    let pool = validateAndDeduplicateCandidateRoutes([
        ...(primary.status === 'fulfilled' ? primary.value.map(route => normalizeCandidate(route, targetDistanceKm)) : []),
        ...(supporting.status === 'fulfilled' ? supporting.value.map(route => normalizeCandidate(route, targetDistanceKm)) : []),
    ], targetDistanceKm);
    const accurateCount = pool.filter(route => route.features.distanceDeltaKm <= preferredAccuracyKm(targetDistanceKm) &&
        (!route.features.isLoop || (route.features.backtrackingRatio ?? 0) <= 0.04)).length;
    if (accurateCount < 3 && primary.status === 'fulfilled' && Date.now() < deadlineAt) {
        const extra = await Promise.allSettled([generateOrsCandidateRoutes(activity, targetDistanceKm, { ...preferences, preferLoop: false }, startLocation, {
                deadlineAt, seedOffset: 4, passId: 'fallback', calibrate: false,
            })]);
        if (extra[0].status === 'fulfilled')
            pool = validateAndDeduplicateCandidateRoutes([...pool, ...extra[0].value.map(route => normalizeCandidate({ ...route,
                    generationNote: [route.generationNote, preferences.preferLoop ? 'Loop preference relaxed to supply another ORS route.' : undefined].filter(Boolean).join(' '),
                }, targetDistanceKm))], targetDistanceKm);
    }
    if (!pool.length) {
        if (primary.status === 'rejected')
            throw primary.reason;
        throw new RoutingServiceError('No route is available on this activity network.', 404, 'ROUTE_NOT_FOUND', 'ors');
    }
    const selected = selectAccurateRoutes(pool, targetDistanceKm);
    // Preserve a usable preference-costed option for comparison when the distance-only
    // shortlist would otherwise contain five ORS routes.
    const support = pool.filter(route => route.provider === 'valhalla' &&
        route.features.distanceDeltaKm <= preferredAccuracyKm(targetDistanceKm) &&
        (route.features.backtrackingRatio ?? 0) <= 0.04)
        .sort((a, b) => a.features.distanceDeltaKm - b.features.distanceDeltaKm)[0];
    if (support && !selected.some(route => route.provider === 'valhalla')) {
        if (selected.length === 5)
            selected.pop();
        selected.push(support);
    }
    return selected.map(route => normalizeCandidate(route, targetDistanceKm));
}
