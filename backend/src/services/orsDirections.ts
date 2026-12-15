import { backtrackingRatio } from './routeAccuracy.js';
import { getRoutingConfig } from '../config/routing.js';
import { withinDeadline } from './deadline.js';
import { RoutingServiceError } from './routingErrors.js';
import { checkRoutingRateLimit, recordRoutingRateLimit } from './routingRateLimit.js';
import { geometryDistanceKm, haversineDistanceKm, isValidGeometry } from './routingGeometry.js';
import type { CandidateRoute, RoutePreferences, StartLocation } from './routingService.js';
import { assertSafeRoadMetadata, requireOrsSafetyCoverage, routeSnapRadius } from './routeSafety.js';
import { assessRouteAccess, rejectAccess, type AccessInterval } from './routeAccess.js';
import { readOrsAccess } from './orsAccess.js';

export type Coordinate = [number, number]; // [longitude, latitude]
type Profile = 'foot-walking' | 'cycling-regular';
interface OrsOptions {
  round_trip?: { length: number; points: number; seed: number };
  avoid_features?: string[];
  profile_params?: { weightings: { steepness_difficulty: number } };
}
export interface OrsDirectionsRequest {
  coordinates: Coordinate[];
  instructions: false;
  units: 'm';
  extra_info: ['waycategory', 'tollways', 'roadaccessrestrictions'];
  radiuses: number[];
  options: OrsOptions;
}

export function orsProfile(activity: string): Profile {
  return activity.toLowerCase() === 'cycling' ? 'cycling-regular' : 'foot-walking';
}

export function buildOrsDirectionsRequest(
  activity: string,
  targetDistanceKm: number,
  preferences: RoutePreferences,
  start: StartLocation,
  seed: number,
  destination?: Coordinate,
): OrsDirectionsRequest {
  const origin: Coordinate = [start.longitude, start.latitude];
  const options: OrsOptions = {};
  if (preferences.preferLoop && !destination) {
    options.round_trip = { length: Math.round(targetDistanceKm * 1000), points: 3, seed };
  }
  // ORS highways avoidance is driving-only. "hills" is not a supported
  // avoid_features value; steps and novice cycling gradients are supported.
  if (preferences.avoidHills) {
    options.avoid_features = ['steps'];
    if (orsProfile(activity) === 'cycling-regular') {
      options.profile_params = { weightings: { steepness_difficulty: 0 } };
    }
  }
  return {
    coordinates: destination ? [origin, destination, origin] : [origin],
    instructions: false,
    units: 'm',
    extra_info: ['waycategory', 'tollways', 'roadaccessrestrictions'],
    radiuses: Array(destination ? 3 : 1).fill(routeSnapRadius(targetDistanceKm)),
    options,
  };
}

export async function requestDirections(activity: string, body: OrsDirectionsRequest, timeoutMs: number): Promise<unknown> {
  const config = getRoutingConfig();
  if (!config.orsApiKey) {
    throw new RoutingServiceError('OpenRouteService is not configured. Set ORS_API_KEY.', 503, 'MISSING_CONFIGURATION', 'ors');
  }
  const identity = `${config.orsBaseUrl}:${config.orsApiKey}`;
  checkRoutingRateLimit('ors', identity);
  try {
    return await withinDeadline((async () => {
      const response = await fetch(`${config.orsBaseUrl}/v2/directions/${orsProfile(activity)}/geojson`, {
        method: 'POST',
        headers: { Authorization: config.orsApiKey!, 'Content-Type': 'application/json', Accept: 'application/geo+json' },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(Math.max(1, timeoutMs)),
      });
      // Do not parse or log provider error bodies: they can contain locations.
      if (response.status === 429) {
        recordRoutingRateLimit('ors', identity, response.headers.get('retry-after'));
        throw new RoutingServiceError('The routing provider is busy. Please try again shortly.', 429, 'RATE_LIMITED', 'ors');
      }
      if (!response.ok) {
        throw new RoutingServiceError('OpenRouteService could not generate this route.',
          [401, 403].includes(response.status) ? 503 : response.status,
          `ORS_HTTP_${response.status}`, 'ors');
      }
      return response.json();
    })(), timeoutMs);
  } catch (error) {
    if (error instanceof RoutingServiceError) throw error;
    if (error instanceof SyntaxError) {
      throw new RoutingServiceError('OpenRouteService returned an unreadable response.', 502, 'INVALID_RESPONSE', 'ors');
    }
    if (error instanceof Error && ['AbortError', 'TimeoutError'].includes(error.name)) {
      throw new RoutingServiceError('OpenRouteService took too long to respond.', 504, 'TIMEOUT', 'ors');
    }
    throw new RoutingServiceError('OpenRouteService is unavailable.', 503, 'NETWORK_ERROR', 'ors');
  }
}

export function parseRoute(
  payload: unknown, activity: string, target: number, preferences: RoutePreferences,
  start: StartLocation, id: string, isLoop: boolean, note?: string, end?: Coordinate,
  accessMode?: 'fallback' | 'leg',
): CandidateRoute & { accessIntervals: AccessInterval[] } {
  assertSafeRoadMetadata(payload, 'ors');
  const feature = (payload as { features?: { geometry?: { type?: string; coordinates?: unknown }; properties?: { summary?: { distance?: number; duration?: number } } }[] })?.features?.[0];
  const coordinates = feature?.geometry?.coordinates;
  const distance = feature?.properties?.summary?.distance;
  const duration = feature?.properties?.summary?.duration;
  if (feature?.geometry?.type !== 'LineString' || !isValidGeometry(coordinates) ||
      typeof distance !== 'number' || !Number.isFinite(distance) || distance <= 0 ||
      typeof duration !== 'number' || !Number.isFinite(duration) || duration <= 0) {
    throw new RoutingServiceError('OpenRouteService returned invalid route geometry or measurements.', 502, 'INVALID_GEOMETRY', 'ors');
  }
  const origin: Coordinate = [start.longitude, start.latitude];
  const snapKm = routeSnapRadius(target) / 1000;
  if (haversineDistanceKm(origin, coordinates[0]) > snapKm ||
      haversineDistanceKm(end ?? origin, coordinates[coordinates.length - 1]) > snapKm ||
      Math.abs(geometryDistanceKm(coordinates) - distance / 1000) / (distance / 1000) > 0.15) {
    throw new RoutingServiceError('OpenRouteService geometry does not match the requested start or reported distance.', 502, 'INVALID_GEOMETRY', 'ors');
  }
  const accessIntervals = readOrsAccess(feature.properties, coordinates.length - 1);
  requireOrsSafetyCoverage(feature.properties, coordinates.length - 1);
  const access = accessMode === 'leg' ? undefined : assessRouteAccess(coordinates, accessIntervals, 'ors');
  if (access?.externalKm && accessMode !== 'fallback') rejectAccess('ors');
  const notes = [note];
  if (preferences.avoidMajorRoads) notes.push('Major-road avoidance cannot be guaranteed for this activity profile.');
  if (preferences.preferSidewalks) notes.push('Sidewalk availability could not be verified.');
  if (preferences.avoidHills) notes.push('Steps were avoided; a flat route cannot be guaranteed.');
  if (preferences.preferCyclingInfrastructure) notes.push('Cycling infrastructure availability could not be verified.');
  return {
    id, name: isLoop ? 'Loop route' : 'Out-and-back route',
    provider: 'ors', activityType: activity, generationNote: notes.filter(Boolean).join(' ') || undefined,
    access, accessIntervals,
    distanceKm: distance / 1000, distanceMeters: distance, durationSeconds: Math.round(duration),
    geometry: { type: 'LineString', coordinates },
    features: { distanceDeltaKm: Math.abs(distance / 1000 - target), isLoop, roadTypes: [],
      backtrackingRatio: isLoop ? backtrackingRatio(coordinates) : 0 },
    preferenceMetadata: { dynamicCosting: true, backtrackingRatio: isLoop ? backtrackingRatio(coordinates) : 0,
      avoidHills: activity === 'cycling' && Boolean(preferences.avoidHills),
      avoidMajorRoads: false, preferSidewalks: false, preferCyclingInfrastructure: false,
      costingModel: orsProfile(activity), avoidedFeatures: preferences.avoidHills ? ['steps'] : [] },
  };
}

