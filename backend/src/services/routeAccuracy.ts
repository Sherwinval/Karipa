import { geometryDistanceKm, haversineDistanceKm, isValidGeometry } from './routingGeometry.js';
import type { CandidateRoute, StartLocation } from './routingService.js';

export type Coordinate = [number, number]; // longitude, latitude

export function preferredAccuracyKm(target: number): number {
  const band = Math.min(0.30, target * 0.04);
  const configured = Number(process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM);
  return Number.isFinite(configured) && configured > 0 ? Math.min(configured, band) : band;
}

export function calibrationAccuracyKm(target: number): number {
  return Math.min(0.25, target * 0.035, preferredAccuracyKm(target));
}

export function destinationCoordinate(start: Coordinate, distanceKm: number, bearing: number): Coordinate {
  const radians = Math.PI / 180;
  const latitude = start[1] * radians;
  const longitude = start[0] * radians;
  const angle = bearing * radians;
  const distance = distanceKm / 6371;
  const lat = Math.asin(Math.sin(latitude) * Math.cos(distance) + Math.cos(latitude) * Math.sin(distance) * Math.cos(angle));
  const lon = longitude + Math.atan2(Math.sin(angle) * Math.sin(distance) * Math.cos(latitude),
    Math.cos(distance) - Math.sin(latitude) * Math.sin(lat));
  return [((lon / radians + 540) % 360) - 180, lat / radians];
}

export function loopWaypoints(start: StartLocation, radiusKm: number, bearing: number): Coordinate[] {
  const origin: Coordinate = [start.longitude, start.latitude];
  return [origin, ...[0, 90, 180, 270].map((offset) =>
    destinationCoordinate(origin, radiusKm, bearing + offset)), origin];
}

/** Fraction of the geometry used by matched traversals in opposite directions. */
export function backtrackingRatio(coordinates: Coordinate[]): number {
  const edges = new Map<string, [number, number]>();
  let total = 0;
  for (let index = 1; index < coordinates.length; index++) {
    const a = coordinates[index - 1].map((value) => value.toFixed(5)).join(',');
    const b = coordinates[index].map((value) => value.toFixed(5)).join(',');
    const length = haversineDistanceKm(coordinates[index - 1], coordinates[index]);
    total += length;
    if (a === b) continue;
    const forward = a < b;
    const key = forward ? `${a};${b}` : `${b};${a}`;
    const edge = edges.get(key) ?? [0, 0];
    edge[forward ? 0 : 1] += length;
    edges.set(key, edge);
  }
  const retraced = [...edges.values()].reduce((sum, [forward, reverse]) => sum + 2 * Math.min(forward, reverse), 0);
  return total > 0 ? Math.min(1, retraced / total) : 0;
}

/** Slice actual routed geometry, never stretch a route or substitute its label. */
export function trimOutAndBack(
  outbound: Coordinate[], durationSeconds: number, targetKm: number,
): { coordinates: Coordinate[]; distanceKm: number; durationSeconds: number; turnaround: Coordinate } | null {
  if (!isValidGeometry(outbound) || !Number.isFinite(targetKm) || targetKm <= 0 ||
      !Number.isFinite(durationSeconds) || durationSeconds <= 0) return null;
  const half = targetKm / 2;
  const total = geometryDistanceKm(outbound);
  if (total < half - 1e-9) return null;
  const sliced: Coordinate[] = [outbound[0]];
  let covered = 0;
  for (let index = 1; index < outbound.length; index++) {
    const previous = outbound[index - 1];
    const current = outbound[index];
    const segment = haversineDistanceKm(previous, current);
    if (covered + segment < half - 1e-9) {
      sliced.push(current);
      covered += segment;
      continue;
    }
    const remaining = half - covered;
    // Interpolate along the last segment, refining the fraction to account for
    // the difference between straight coordinate interpolation and an arc.
    const deltaLon = ((current[0] - previous[0] + 540) % 360) - 180;
    const interpolate = (fraction: number): Coordinate => [
      ((previous[0] + deltaLon * fraction + 540) % 360) - 180,
      previous[1] + (current[1] - previous[1]) * fraction,
    ];
    let low = 0;
    let high = 1;
    for (let iteration = 0; iteration < 45; iteration++) {
      const middle = (low + high) / 2;
      if (haversineDistanceKm(previous, interpolate(middle)) < remaining) low = middle;
      else high = middle;
    }
    const turnaround = remaining >= segment - 1e-9 ? current : interpolate((low + high) / 2);
    if (haversineDistanceKm(sliced[sliced.length - 1], turnaround) > 1e-10) sliced.push(turnaround);
    const coordinates = [...sliced, ...sliced.slice(0, -1).reverse()];
    if (!isValidGeometry(coordinates)) return null;
    return { coordinates, turnaround, distanceKm: geometryDistanceKm(coordinates),
      durationSeconds: Math.max(1, Math.round(durationSeconds * targetKm / total)) };
  }
  return null;
}

/** Prefer accurate, unspurred routes; widen only to fill three available slots. */
export function selectAccurateRoutes(routes: CandidateRoute[], target: number): CandidateRoute[] {
  const byDistance = (a: CandidateRoute, b: CandidateRoute) => Math.abs(a.distanceKm - target) - Math.abs(b.distanceKm - target) || a.id.localeCompare(b.id);
  const annotated = routes.map((route) => ({ ...route, features: { ...route.features,
    backtrackingRatio: route.features.isLoop ? backtrackingRatio(route.geometry.coordinates) : 0,
  } }));
  const clean = annotated.filter((route) => !route.features.isLoop || route.features.backtrackingRatio <= 0.04);
  const accurate = clean.filter((route) => Math.abs(route.distanceKm - target) <= preferredAccuracyKm(target) + 1e-9).sort(byDistance);
  if (accurate.length >= 3) return accurate.slice(0, 5);
  const selected = [...accurate];
  const remaining = clean.filter((route) => !accurate.includes(route)).sort(byDistance);
  selected.push(...remaining.slice(0, Math.max(0, 3 - selected.length)));
  if (selected.length < 3) {
    selected.push(...annotated.filter((route) => !clean.includes(route)).sort(byDistance).slice(0, 3 - selected.length));
  }
  return selected.sort(byDistance).map((route) => ({ ...route,
    generationNote: [route.generationNote,
      route.features.backtrackingRatio > 0.04 ? 'This loop retraces some road segments; cleaner options were limited.' : undefined,
      Math.abs(route.distanceKm - target) > preferredAccuracyKm(target) + 1e-9
        ? 'Included as an alternative because fewer than three routes matched the preferred distance range.' : undefined,
    ].filter((note, index) => Boolean(note) && (index === 0 || !route.generationNote?.includes(note!))).join(' ') || undefined,
  }));
}
