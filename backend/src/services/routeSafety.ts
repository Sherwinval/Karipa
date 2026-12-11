import { RoutingServiceError } from './routingErrors.js';

/** Small snap distances prevent distant interchange lanes from becoming waypoints. */
export function routeSnapRadius(targetKm: number): number {
  return targetKm <= 10 ? 45 : targetKm <= 25 ? 60 : 120;
}

const forbiddenName = /\b(motorway(?:[_ -]link)?|expressway|freeway|tollway|toll|skyway|NLEX|SLEX|SCTEX|TPLEX|CAVITEX|CALAX|NAIAX|MCX)\b/i;
const nameKeys = new Set(['name', 'names', 'street_names', 'begin_street_names', 'street_name', 'ref', 'refs', 'roadTypes']);
const classKeys = new Set(['road_class', 'roadClass', 'highway', 'use']);
const flagKeys = new Set(['toll', 'tollway', 'tollways', 'is_toll', 'has_toll', 'has_tollways', 'has_highway', 'motorway', 'expressway']);

function flagged(value: unknown): boolean {
  return value === true || value === 'true' || value === 'yes' ||
    (typeof value === 'number' && value > 0) || value === '1';
}

function extraHasValue(extra: unknown, forbidden: (value: number) => boolean): boolean {
  if (!extra || typeof extra !== 'object') return false;
  const { values, summary } = extra as { values?: unknown[][]; summary?: { value?: number }[] };
  return (Array.isArray(values) && values.some(row => Array.isArray(row) && typeof row[2] === 'number' && forbidden(row[2]))) ||
    (Array.isArray(summary) && summary.some(row => typeof row?.value === 'number' && forbidden(row.value)));
}

/** ORS waycategory is a bit field: highway=1, tollway=2, including combined values. */
export function hasForbiddenOrsExtras(extras: unknown): boolean {
  if (!extras || typeof extras !== 'object') return false;
  const data = extras as Record<string, unknown>;
  return extraHasValue(data.waycategory, value => (value & 3) !== 0) ||
    extraHasValue(data.tollways, value => value !== 0) ||
    // Permissive access (32) is legal; other access restrictions are unsuitable.
    extraHasValue(data.roadaccessrestrictions, value => (value & ~32) !== 0);
}

/** Inspect structured road attributes, including snapped locations and every leg/maneuver. */
export function hasForbiddenRoadMetadata(value: unknown, key = ''): boolean {
  if (nameKeys.has(key) && typeof value === 'string') return forbiddenName.test(value);
  if (classKeys.has(key)) {
    if (value === true || ((key === 'road_class' || key === 'roadClass') && value === 0)) return true;
    if (typeof value === 'string' && /^(motorway(?:[_ -]link)?|expressway|freeway|tollway|ramp)$/i.test(value)) return true;
  }
  if (flagKeys.has(key) && flagged(value)) return true;
  if (key === 'extras' && hasForbiddenOrsExtras(value)) return true;
  if (Array.isArray(value)) return value.some(item => hasForbiddenRoadMetadata(item, key));
  if (!value || typeof value !== 'object') return false;
  return Object.entries(value).some(([childKey, child]) => hasForbiddenRoadMetadata(child, childKey));
}

export function assertSafeRoadMetadata(value: unknown, provider: 'ors' | 'valhalla'): void {
  if (hasForbiddenRoadMetadata(value)) {
    throw new RoutingServiceError('This candidate uses a forbidden expressway, tollway, ramp or restricted road.',
      422, 'UNSAFE_ROAD', provider);
  }
}

/** Missing safety data must not silently qualify a route as safe. */
export function requireOrsSafetyCoverage(properties: unknown, lastIndex: number): void {
  const values = (properties as { extras?: { waycategory?: { values?: unknown } } })?.extras?.waycategory?.values;
  let covered = 0;
  const complete = Array.isArray(values) && values.length > 0 && values.every(row => {
    if (!Array.isArray(row) || row.length !== 3 || !row.every(Number.isInteger) ||
        row[0] !== covered || row[1] <= row[0] || row[1] > lastIndex || row[2] < 0) return false;
    covered = row[1];
    return true;
  }) && covered === lastIndex;
  if (!complete) {
    throw new RoutingServiceError('OpenRouteService did not provide complete road safety categories.',
      502, 'INVALID_SAFETY_METADATA', 'ors');
  }
}
