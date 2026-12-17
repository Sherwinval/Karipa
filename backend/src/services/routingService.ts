import { generateOrsCandidateRoutes } from './openRouteService.js';
import { generateValhallaCandidateRoutes } from './valhallaCandidates.js';
import { normalizeCandidate, type RouteCandidate } from './routeCandidate.js';
import { preferredAccuracyKm, selectAccurateRoutes } from './routeAccuracy.js';
import { getRoutingConfig } from '../config/routing.js';
import { RoutingServiceError } from './routingErrors.js';
import { isValidGeometry, geometryFingerprint, geometriesOverlap } from './routingGeometry.js';
import { analyzeLoop, isTrueLoop } from './loopMetrics.js';
import { hasForbiddenRoadMetadata } from './routeSafety.js';
import { ACCESS_FALLBACK_NOTE, accessDistanceWindowKm, type RouteAccess } from './routeAccess.js';

export interface StartLocation {
  latitude: number;
  longitude: number;
}

export interface RoutePreferences {
  avoidMajorRoads?: boolean;
  preferSidewalks?: boolean;
  preferLoop?: boolean;
  preferCyclingInfrastructure?: boolean;
  avoidHills?: boolean;
}

export interface CandidateRoute {
  viaPopularCorridor?: boolean;
  corridorId?: string;
  corridorTitle?: string;
  corridorCoveragePercent?: number;
  id: string;
  name: string;
  activityType: string;
  provider?: 'ors' | 'valhalla';
  preferenceMetadata?: RoutePreferences & { dynamicCosting: boolean; backtrackingRatio: number; isLoop?: boolean; costingModel?: string; avoidedFeatures?: string[] };
  generationNote?: string;
  access?: RouteAccess;
  fallbackNote?: string;
  distanceKm: number;
  distanceMeters: number;
  durationSeconds: number;
  geometry: {
    type: 'LineString';
    coordinates: [number, number][]; // [lon, lat]
  };
  features: {
    distanceDeltaKm: number;
    backtrackingRatio?: number;
    calibrated?: boolean;
    distanceMethod?: 'provider' | 'trimmed_geometry';
    durationEstimated?: boolean;
    isLoop: boolean;
    /** Measured when loop is requested: closed within ~25 m and at most 15% of the route retraces itself. */
    isClosedLoop?: boolean;
    /** Gap in meters between the first and last coordinate. */
    closureMeters?: number;
    enclosureSquareMeters?: number;
    /** Share (0..1) of the route that runs over ground it already covered. */
    retraceRatio?: number;
    sidewalkRatio?: number;
    majorRoadRatio?: number;
    cyclingLaneRatio?: number;
    roadTypes: string[];
    elevationGainM?: number;
  };
}

export interface CandidateGenerationOptions {
  deadlineAt?: number;
}

export { RoutingServiceError } from './routingErrors.js';

const isWithinAccessDistance = (route: CandidateRoute, target: number) =>
  Math.abs(route.distanceMeters / 1000 - target) <= accessDistanceWindowKm() + 1e-9;

export function getMaximumDistanceDeviationKm(targetDistanceKm = 0, relaxed = false): number {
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
export function validateAndDeduplicateCandidateRoutes(
  routes: CandidateRoute[],
  targetDistanceKm: number,
  options: { enforceDistanceTolerance?: boolean } = {},
): CandidateRoute[] {
  if (!Number.isFinite(targetDistanceKm) || targetDistanceKm <= 0) return [];

  const maximumDistanceDeviationKm = getMaximumDistanceDeviationKm(targetDistanceKm);
  const seenGeometries = new Set<string>();
  const seenIds = new Set<string>();
  const validRoutes: CandidateRoute[] = [];

  for (const route of routes) {
    if (
      !route ||
      typeof route !== 'object' ||
      hasForbiddenRoadMetadata(route) ||
      (route.access?.externalKm && (route.access.startsInHome || route.fallbackNote !== ACCESS_FALLBACK_NOTE ||
        !isWithinAccessDistance(route, targetDistanceKm))) ||
      typeof route.id !== 'string' ||
      !/^[A-Za-z0-9_-]{1,100}$/.test(route.id) ||
      seenIds.has(route.id)
    ) continue;
    const distanceMeters = route.distanceMeters;
    if (
      !Number.isFinite(distanceMeters) ||
      distanceMeters <= 0 ||
      !Number.isFinite(route.durationSeconds) || route.durationSeconds <= 0 ||
      !route.geometry ||
      route.geometry.type !== 'LineString' ||
      !isValidGeometry(route.geometry.coordinates)
    ) {
      continue;
    }

    const distanceKm = distanceMeters / 1000;
    const distanceDeltaKm = Math.abs(distanceKm - targetDistanceKm);
    if (
      options.enforceDistanceTolerance === true &&
      maximumDistanceDeviationKm !== undefined &&
      distanceDeltaKm > maximumDistanceDeviationKm + 1e-9
    ) continue;

    const fingerprint = geometryFingerprint(route.geometry.coordinates);
    if (seenGeometries.has(fingerprint) || validRoutes.some(other => geometriesOverlap(other.geometry.coordinates, route.geometry.coordinates))) continue;
    seenGeometries.add(fingerprint);
    seenIds.add(route.id);
    const features = route.features ?? {} as CandidateRoute['features'];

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

// ---------------------------------------------------------------------------
// Loop enforcement (only active when preferences.preferLoop is true)
// ---------------------------------------------------------------------------

const LOOP_FALLBACK_NOTE =
  'No closed loop was found nearby; this route is not a true loop and may retrace part of its path.';

type RawCandidate = Parameters<typeof normalizeCandidate>[0];

/**
 * Measure the route ourselves instead of trusting the provider's isLoop flag:
 * an out-and-back route also starts and ends at the same point. The measured
 * retrace share is merged into backtrackingRatio (the larger value wins), so
 * the existing ranking and accuracy checks see the real number.
 */
function annotateLoopMetrics<T extends CandidateRoute>(route: T): T {
  const coordinates = route.geometry?.coordinates;
  if (!Array.isArray(coordinates) || coordinates.length < 2) return route;
  const metrics = analyzeLoop(coordinates);
  const features = route.features ?? ({} as CandidateRoute['features']);
  const backtrackingRatio = Math.max(features.backtrackingRatio ?? 0, metrics.retraceRatio);
  return {
    ...route,
    features: {
      ...features,
      isClosedLoop: isTrueLoop(metrics),
      closureMeters: metrics.closureMeters,
      retraceRatio: metrics.retraceRatio,
      backtrackingRatio,
    },
    ...(route.preferenceMetadata ? { preferenceMetadata: { ...route.preferenceMetadata, backtrackingRatio } } : {}),
  } as T;
}

/** Used only when no real loop exists: never present these routes as loops. */
function markAsNotLoop<T extends CandidateRoute>(route: T): T {
  return {
    ...route,
    features: { ...route.features, isLoop: false, isClosedLoop: false },
    generationNote: [route.generationNote, LOOP_FALLBACK_NOTE].filter(Boolean).join(' '),
    ...(route.preferenceMetadata ? { preferenceMetadata: { ...route.preferenceMetadata, isLoop: false } } : {}),
  } as T;
}

/** Closed loops first, least retracing first; everything else after them. */
function loopOrder(route: CandidateRoute): number {
  return (route.features.isClosedLoop ? 0 : 1) + (route.features.retraceRatio ?? 1);
}

/** ORS always runs; optional preference costing cannot prevent baseline routing. */
export async function generateCandidateRoutes(
  activity: string, targetDistanceKm: number, preferences: RoutePreferences,
  startLocation: StartLocation, options: CandidateGenerationOptions = {},
): Promise<RouteCandidate[]> {
  const config = getRoutingConfig();
  const deadlineAt = options.deadlineAt ?? Date.now() + 12000;
  const wantsLoop = preferences.preferLoop === true;
  const accuracyKm = preferredAccuracyKm(targetDistanceKm);
  const args = [activity, targetDistanceKm, preferences, startLocation] as const;
  const canRetryPrimary = (result: PromiseSettledResult<CandidateRoute[]>) => result.status === 'fulfilled' ||
    (result.reason instanceof RoutingServiceError && result.reason.providerStatus === 'UNSAFE_ROAD');
  const accessFallbacks: CandidateRoute[] = [];

  // With loop preference off, behavior is unchanged from before.
  const prepare = (route: RawCandidate) => {
    const normalized = normalizeCandidate(route, targetDistanceKm);
    return wantsLoop ? annotateLoopMetrics(normalized) : normalized;
  };
  const buildPool = (routes: CandidateRoute[]) => {
    accessFallbacks.push(...routes.filter(route => route.access?.externalKm));
    const eligible = routes.filter(route => !route.access?.externalKm);
    // Prefer the loop with less retracing when two candidates overlap.
    if (wantsLoop) eligible.sort((a, b) => loopOrder(a) - loopOrder(b));
    return validateAndDeduplicateCandidateRoutes(eligible, targetDistanceKm);
  };

  const [primary, supporting] = await Promise.allSettled([
    generateOrsCandidateRoutes(...args, { deadlineAt: Math.min(deadlineAt, Date.now() + 6500), includeAccessFallback: true }),
    config.valhallaBaseUrl
      ? generateValhallaCandidateRoutes(...args, { deadlineAt: Math.min(deadlineAt, Date.now() + 3800), includeAccessFallback: true })
      : Promise.resolve([]),
  ]);
  if (supporting.status === 'rejected' || (config.valhallaBaseUrl && supporting.value.length === 0)) {
    console.warn('Valhalla supporting generation unavailable; using ORS routes.');
  }
  let pool = buildPool([
    ...(primary.status === 'fulfilled' ? primary.value.map(route => prepare(route)) : []),
    ...(supporting.status === 'fulfilled' ? supporting.value.map(route => prepare(route)) : []),
  ]);

  if (wantsLoop) {
    const closedLoopsNearTarget = () =>
      pool.filter(route => route.features.isClosedLoop && route.features.distanceDeltaKm <= accuracyKm).length;

    // Ask ORS for loops again with different seeds. The old fallback switched loop
    // preference off, which is how out-and-back routes ended up in the results.
    if (closedLoopsNearTarget() < 3 && canRetryPrimary(primary) && Date.now() < deadlineAt) {
      const retry = await Promise.allSettled([generateOrsCandidateRoutes(activity, targetDistanceKm, preferences, startLocation, {
        deadlineAt, seedOffset: 8, passId: 'loop-retry', calibrate: true, includeAccessFallback: true,
      })]);
      if (retry[0].status === 'fulfilled') pool = buildPool([...pool, ...retry[0].value.map(route => prepare(route))]);
    }
    // Last resort so the person still gets something; these are flagged below.
    if ((!pool.length || (accessFallbacks.length && !pool.some(route => isWithinAccessDistance(route, targetDistanceKm)))) &&
        canRetryPrimary(primary) && Date.now() < deadlineAt) {
      const relaxed = await Promise.allSettled([generateOrsCandidateRoutes(activity, targetDistanceKm, { ...preferences, preferLoop: false }, startLocation, {
        deadlineAt, seedOffset: 16, passId: 'fallback', calibrate: false, includeAccessFallback: true,
      })]);
      if (relaxed[0].status === 'fulfilled') pool = buildPool([...pool, ...relaxed[0].value.map(route => prepare(route))]);
    }
  } else {
    const accurateCount = pool.filter(route => route.features.distanceDeltaKm <= accuracyKm &&
      (!route.features.isLoop || (route.features.backtrackingRatio ?? 0) <= 0.04)).length;
    if (accurateCount < 3 && canRetryPrimary(primary) && Date.now() < deadlineAt) {
      const extra = await Promise.allSettled([generateOrsCandidateRoutes(activity, targetDistanceKm, { ...preferences, preferLoop: false }, startLocation, {
        deadlineAt, seedOffset: 8, passId: 'fallback', calibrate: false, includeAccessFallback: true,
      })]);
      if (extra[0].status === 'fulfilled') pool = buildPool([...pool, ...extra[0].value.map(route => prepare(route))]);
    }
  }

  if (accessFallbacks.length) {
    const close = pool.filter(route => isWithinAccessDistance(route, targetDistanceKm));
    if (close.length) {
      pool = close;
    } else if (!pool.some(route => route.access?.startsInHome)) {
      const eligible = validateAndDeduplicateCandidateRoutes(accessFallbacks
        .sort((a, b) => a.access!.externalKm - b.access!.externalKm ||
          a.features.distanceDeltaKm - b.features.distanceDeltaKm)
        .map(route => ({ ...route, fallbackNote: ACCESS_FALLBACK_NOTE })), targetDistanceKm);
      if (eligible.length) pool = eligible.slice(0, 1);
    }
  }

  if (!pool.length) {
    if (primary.status === 'rejected') throw primary.reason;
    throw new RoutingServiceError('No route is available on this activity network.', 404, 'ROUTE_NOT_FOUND', 'ors');
  }

  // When a loop is requested, only real loops are shown if any exist. Fewer than
  // three loops is better than padding the list with out-and-back routes.
  const closedLoops = wantsLoop ? pool.filter(route => route.features.isClosedLoop) : [];
  let selected = selectAccurateRoutes(closedLoops.length ? closedLoops : pool, targetDistanceKm);
  if (!selected.length && closedLoops.length) selected = selectAccurateRoutes(pool, targetDistanceKm);

  // Preserve a usable preference-costed option for comparison when the distance-only
  // shortlist would otherwise contain five ORS routes.
  const support = pool.filter(route => route.provider === 'valhalla' &&
    route.features.distanceDeltaKm <= accuracyKm &&
    (route.features.backtrackingRatio ?? 0) <= 0.04 &&
    (!wantsLoop || route.features.isClosedLoop === true))
    .sort((a, b) => a.features.distanceDeltaKm - b.features.distanceDeltaKm)[0];
  if (support && !selected.some(route => route.provider === 'valhalla')) {
    if (selected.length === 5) selected.pop();
    selected.push(support);
  }

  const results = selected.map(route => prepare(route));
  const noRealLoop = wantsLoop && !results.some(route => route.features.isClosedLoop);
  return noRealLoop ? results.map(route => markAsNotLoop(route)) : results;
}
