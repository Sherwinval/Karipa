import { RoutingServiceError } from './routingErrors.js';
import { haversineDistanceKm } from './routingGeometry.js';
import type { Coordinate } from './routeAccuracy.js';

export interface AccessInterval {
  from: number;
  to: number;
  kind: 'restricted' | 'forbidden';
}

export interface RouteAccess {
  startsInHome: boolean;
  externalKm: number;
}

export const ACCESS_FALLBACK_NOTE =
  'No route avoiding gated or private roads was found within your distance range. This route may require permission to enter.';

export function accessDistanceWindowKm(): number {
  const configured = Number(process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM);
  return configured > 0 && Number.isFinite(configured) ? Math.min(configured, 0.5) : 0.5;
}

export function rejectAccess(provider: 'ors' | 'valhalla'): never {
  throw new RoutingServiceError('This candidate uses a road with restricted access.', 422, 'UNSAFE_ROAD', provider);
}

/** Geometry indices bound edges, so [0, 1] describes the first edge. */
export function assessRouteAccess(
  coordinates: Coordinate[], intervals: AccessInterval[], provider: 'ors' | 'valhalla',
): RouteAccess {
  const edges = new Array<boolean>(coordinates.length - 1).fill(false);
  for (const { from, to, kind } of intervals) {
    if (kind === 'forbidden') rejectAccess(provider);
    edges.fill(true, from, to);
  }
  const startsInHome = edges[0] === true;
  const firstPublic = edges.indexOf(false);
  if (startsInHome) {
    if (firstPublic !== -1 && edges.slice(firstPublic, edges.lastIndexOf(false) + 1).includes(true)) rejectAccess(provider);
    return { startsInHome, externalKm: 0 };
  }
  const externalKm = edges.reduce((total, restricted, index) => restricted
    ? total + Math.max(1e-9, haversineDistanceKm(coordinates[index], coordinates[index + 1])) : total, 0);
  return { startsInHome, externalKm };
}
