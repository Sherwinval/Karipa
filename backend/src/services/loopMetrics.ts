/**
 * Loop geometry checks for route candidates.
 * Pure functions with no dependencies. Coordinates are [lon, lat], as in GeoJSON.
 *
 * A "true loop" starts and ends at the same place and does not retrace its own
 * path. We measure both instead of trusting the routing provider's label,
 * because an out-and-back route also starts and ends at the same place.
 */
export type LonLat = readonly [number, number];

export const LOOP_LIMITS = {
  /** First and last point must be this close to count as closed. */
  maxClosureMeters: 25,
  /** Largest share of the route allowed to overlap itself (both legs counted). */
  maxRetraceRatio: 0.15,
  /** The route is sampled at this spacing when looking for overlap. */
  sampleSpacingMeters: 25,
  /** Two samples closer than this count as "the same street". */
  overlapRadiusMeters: 20,
  /** Samples closer than this along the route are neighbours, not a retrace. */
  minPathSeparationMeters: 100,
} as const;

export interface LoopMetrics {
  /** Straight-line gap between the first and last coordinate. */
  closureMeters: number;
  /** Share of the route (0..1) that runs over ground the route already covers. */
  retraceRatio: number;
  lengthMeters: number;
}

const EARTH_RADIUS_M = 6_371_008.8;
const toRad = (degrees: number): number => (degrees * Math.PI) / 180;

function haversineMeters(a: LonLat, b: LonLat): number {
  const dLat = toRad(b[1] - a[1]);
  const dLon = toRad(b[0] - a[0]);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a[1])) * Math.cos(toRad(b[1])) * Math.sin(dLon / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.min(1, Math.sqrt(h)));
}

/** Evenly spaced points along the polyline, including the first and last point. */
function resample(coordinates: ReadonlyArray<LonLat>, spacingMeters: number): LonLat[] {
  const out: LonLat[] = [coordinates[0]];
  let carry = 0; // distance travelled since the last emitted sample
  for (let i = 1; i < coordinates.length; i++) {
    const end = coordinates[i];
    let start = coordinates[i - 1];
    let remaining = haversineMeters(start, end);
    if (remaining === 0) continue;
    while (carry + remaining >= spacingMeters) {
      const needed = spacingMeters - carry;
      const t = needed / remaining;
      start = [start[0] + (end[0] - start[0]) * t, start[1] + (end[1] - start[1]) * t];
      out.push(start);
      remaining -= needed;
      carry = 0;
    }
    carry += remaining;
  }
  const last = coordinates[coordinates.length - 1];
  if (haversineMeters(out[out.length - 1], last) > 1) out.push(last);
  return out;
}

/** Flat local projection in meters; accurate enough at route scale. */
function toLocalMeters(points: ReadonlyArray<LonLat>): Array<[number, number]> {
  const [lon0, lat0] = points[0];
  const metersPerDegreeLat = (Math.PI / 180) * EARTH_RADIUS_M;
  const metersPerDegreeLon = metersPerDegreeLat * Math.cos(toRad(lat0));
  return points.map(([lon, lat]) => [(lon - lon0) * metersPerDegreeLon, (lat - lat0) * metersPerDegreeLat]);
}

function measureRetraceRatio(coordinates: ReadonlyArray<LonLat>): number {
  const { sampleSpacingMeters, overlapRadiusMeters, minPathSeparationMeters } = LOOP_LIMITS;
  const samples = toLocalMeters(resample(coordinates, sampleSpacingMeters));
  const count = samples.length;
  if (count < 2) return 0;

  const minGap = Math.ceil(minPathSeparationMeters / sampleSpacingMeters);
  const cell = overlapRadiusMeters;
  const grid = new Map<string, number[]>();
  samples.forEach(([x, y], index) => {
    const key = `${Math.floor(x / cell)}:${Math.floor(y / cell)}`;
    const bucket = grid.get(key);
    if (bucket) bucket.push(index);
    else grid.set(key, [index]);
  });

  let overlapping = 0;
  for (let i = 0; i < count; i++) {
    const [x, y] = samples[i];
    const cx = Math.floor(x / cell);
    const cy = Math.floor(y / cell);
    let hit = false;
    search: for (let dx = -1; dx <= 1; dx++) {
      for (let dy = -1; dy <= 1; dy++) {
        const bucket = grid.get(`${cx + dx}:${cy + dy}`);
        if (!bucket) continue;
        for (const j of bucket) {
          const gap = Math.abs(i - j);
          // Wrap around so the start and end of a closed loop are neighbours.
          if (Math.min(gap, count - gap) < minGap) continue;
          if (Math.hypot(x - samples[j][0], y - samples[j][1]) <= overlapRadiusMeters) {
            hit = true;
            break search;
          }
        }
      }
    }
    if (hit) overlapping++;
  }
  return overlapping / count;
}

export function analyzeLoop(coordinates: ReadonlyArray<LonLat>): LoopMetrics {
  if (!coordinates || coordinates.length < 2) {
    return { closureMeters: Number.POSITIVE_INFINITY, retraceRatio: 1, lengthMeters: 0 };
  }
  let lengthMeters = 0;
  for (let i = 1; i < coordinates.length; i++) lengthMeters += haversineMeters(coordinates[i - 1], coordinates[i]);
  const closureMeters = haversineMeters(coordinates[0], coordinates[coordinates.length - 1]);
  return {
    closureMeters: Math.round(closureMeters * 10) / 10,
    retraceRatio: Math.round(measureRetraceRatio(coordinates) * 1000) / 1000,
    lengthMeters: Math.round(lengthMeters),
  };
}

export function isTrueLoop(metrics: LoopMetrics): boolean {
  return (
    metrics.lengthMeters > 0 &&
    metrics.closureMeters <= LOOP_LIMITS.maxClosureMeters &&
    metrics.retraceRatio <= LOOP_LIMITS.maxRetraceRatio
  );
}
