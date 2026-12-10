import { createHash } from 'node:crypto';
import { getRoutingConfig } from '../config/routing.js';
import { withinDeadline } from './deadline.js';
import { haversineDistanceKm } from './routingGeometry.js';
import type { CandidateRoute } from './routingService.js';

const LOOKUP_TIMEOUT_MS = 1800;
const CACHE_LIMIT = 256;
const SUCCESS_TTL_MS = 24 * 60 * 60 * 1000;
const FAILURE_TTL_MS = 60 * 1000;
type Point = [number, number];
type RecordValue = Record<string, unknown>;

function record(value: unknown): RecordValue {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? value as RecordValue : {};
}

function label(value: unknown): string | undefined {
  if (typeof value !== 'string' || /[\p{Cc}\p{Cf}<>]/u.test(value)) return;
  const text = value.trim().replace(/\s+/g, ' ');
  return text.length > 0 && text.length <= 90 ? text : undefined;
}

function validPoint(value: unknown): value is Point {
  return Array.isArray(value) && value.length === 2 &&
    value.every(n => typeof n === 'number' && Number.isFinite(n)) &&
    Math.abs(value[0]) <= 180 && Math.abs(value[1]) <= 90;
}

function geocoderEndpoint(baseUrl: string): URL | undefined {
  try {
    const base = new URL(baseUrl);
    if (base.protocol !== 'https:' || base.port || base.username || base.password) return;
    // Geocoding is a separate public ORS service, absent from self-hosted ORS.
    if (base.hostname === 'api.heigit.org') return new URL('/pelias/v1/reverse', base);
    if (base.hostname === 'api.openrouteservice.org') return new URL('/geocode/reverse', base);
  } catch { /* Unsupported configuration leaves the existing name intact. */ }
}

function locationLabel(body: unknown, origin: Point): string | undefined {
  const features = record(body).features;
  if (!Array.isArray(features)) return;
  const nearby = features.flatMap(value => {
    const feature = record(value);
    const properties = record(feature.properties);
    const geometry = record(feature.geometry);
    const distance = typeof properties.distance === 'number' ? properties.distance
      : geometry.type === 'Point' && validPoint(geometry.coordinates)
        ? haversineDistanceKm(origin, geometry.coordinates) : NaN;
    return Number.isFinite(distance) && distance >= 0 && distance <= 1
      ? [{ properties, distance }] : [];
  }).sort((a, b) => a.distance - b.distance);

  for (const { properties } of nearby) {
    // Only use supplied geographic hierarchy, never infer an area from a POI name.
    const area = label(properties.neighbourhood) ?? label(properties.localadmin) ?? label(properties.locality);
    if (area) return area;
    if (['neighbourhood', 'localadmin', 'locality'].includes(String(properties.layer))) {
      const areaName = label(properties.name);
      if (areaName) return `Near ${areaName}`;
    }
  }
  for (const { properties, distance } of nearby) {
    if (distance > 0.25) continue;
    const street = properties.layer === 'street' ? label(properties.name)
      : properties.layer === 'address' ? label(properties.street) : undefined;
    // The reverse lookup verifies the starting vicinity, not streets traversed.
    if (street) return `Near ${street}`;
  }
}

function generatedName(name: string): boolean {
  return /^(?:(?:loop|out-and-back|generated|valhalla|ors) route(?: \d+)?|preference-costed loop|exact-distance out-and-back|(?:valhalla|ors) generated .+)$/i.test(name.trim());
}

function shape(route: CandidateRoute): string {
  if (route.features.isLoop) return 'Loop';
  if (/out-and-back/i.test(route.name)) return 'Out-and-back';
  return 'Route';
}

/** Resolve once per starting vicinity; only the existing name field is changed. */
export function createLocationRouteNamer() {
  const cache = new Map<string, { value: string | undefined; expiresAt: number }>();
  const inFlight = new Map<string, Promise<string | undefined>>();

  async function lookup(origin: Point): Promise<string | undefined> {
    const config = getRoutingConfig();
    const endpoint = geocoderEndpoint(config.orsBaseUrl);
    if (!endpoint || !config.orsApiKey) return;
    const key = `${endpoint.origin}:${origin.map(n => n.toFixed(5)).join(',')}`;
    const cached = cache.get(key);
    if (cached && cached.expiresAt > Date.now()) return cached.value;
    const pending = inFlight.get(key);
    if (pending) return pending;

    const operation = (async () => {
      const controller = new AbortController();
      let value: string | undefined;
      try {
        endpoint.search = new URLSearchParams({
          'point.lon': String(origin[0]), 'point.lat': String(origin[1]),
          layers: 'street,address,neighbourhood,localadmin,locality',
          size: '5', 'boundary.circle.radius': '1',
        }).toString();
        value = await withinDeadline((async () => {
          const response = await fetch(endpoint, { headers: { Authorization: config.orsApiKey!, Accept: 'application/json' },
            signal: controller.signal });
          return response.ok ? locationLabel(await response.json(), origin) : undefined;
        })(), LOOKUP_TIMEOUT_MS);
      } catch { /* Naming must never prevent route generation or expose coordinates in logs. */ }
      finally { controller.abort(); }
      if (cache.size >= CACHE_LIMIT) cache.delete(cache.keys().next().value!);
      cache.set(key, { value, expiresAt: Date.now() + (value ? SUCCESS_TTL_MS : FAILURE_TTL_MS) });
      return value;
    })();
    inFlight.set(key, operation);
    try { return await operation; }
    finally { inFlight.delete(key); }
  }

  return async function assignLocationRouteNames<T extends CandidateRoute>(routes: T[]): Promise<T[]> {
    const resolved = await Promise.all(routes.map(async route => {
      const origin = route.geometry.coordinates[0];
      if (!generatedName(route.name) || !validPoint(origin)) return undefined;
      const location = await lookup(origin);
      return location ? `${location} ${shape(route)}` : undefined;
    }));
    const names = new Map<number, string>();
    const groups = new Map<string, number[]>();
    resolved.forEach((base, index) => {
      if (base) groups.set(base, [...(groups.get(base) ?? []), index]);
    });
    for (const [base, indices] of groups) {
      // Stable across ranking changes; suffixes distinguish paths, not preference rank.
      const fingerprint = (index: number) => createHash('sha256')
        .update(JSON.stringify(routes[index].geometry.coordinates)).digest('hex');
      indices.sort((a, b) => fingerprint(a).localeCompare(fingerprint(b)) || routes[a].id.localeCompare(routes[b].id));
      indices.forEach((index, position) => names.set(index,
        indices.length === 1 ? base : `${base} ${String.fromCharCode(65 + position)}`));
    }
    return routes.map((route, index) => names.has(index) ? { ...route, name: names.get(index)! } : route);
  };
}

export const assignLocationRouteNames = createLocationRouteNamer();
