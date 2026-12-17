import { decryptLocationData } from '../lib/locationEncryption.js';
import { interpolate, measureLine, projectOnSegment, sliceLine, type Point } from './corridorGeometry.js';
import { haversineDistanceKm } from './routingGeometry.js';
export const corridorActivityTypes = ['walking', 'jogging', 'running', 'cycling'] as const;
export type CorridorActivityType = typeof corridorActivityTypes[number] | 'all';
export const GRID = 0.00025;
const STEP = 3 * GRID;
const SNAP_MARGIN_KM = 0.025;
export function corridorPrivacyConfig() {
    const integer = (value: string | undefined, floor: number) => Number.isSafeInteger(Number(value)) ? Math.max(Number(value), floor) : floor;
    return {
        minUniqueUsers: integer(process.env.POPULAR_CORRIDOR_MIN_USERS, 3),
        privacyTrimMeters: integer(process.env.POPULAR_CORRIDOR_TRIM_METERS, 300),
    };
}
function readPoint(value: unknown) {
    if (!value || typeof value !== 'object')
        return;
    const item = value as Record<string, unknown>;
    const lng = Array.isArray(value) ? value[0] : item.longitude;
    const lat = Array.isArray(value) ? value[1] : item.latitude;
    if (typeof lng !== 'number' || typeof lat !== 'number' ||
        !Number.isFinite(lng) || !Number.isFinite(lat) || Math.abs(lng) > 180 || Math.abs(lat) > 90)
        return;
    return {
        point: [lng, lat] as Point,
        goodAccuracy: typeof item.accuracy !== 'number' || item.accuracy <= 30,
        timestamp: typeof item.timestamp === 'string' ? Date.parse(item.timestamp) : NaN,
    };
}
function trackParts(values: unknown[]) {
    const parts: Point[][] = [];
    let previous: ReturnType<typeof readPoint>;
    let part: Point[] = [];
    for (const value of values) {
        const current = readPoint(value);
        if (current && !current.goodAccuracy)
            continue;
        const gap = current && previous ? haversineDistanceKm(previous.point, current.point) : 0;
        const elapsed = current && previous ? (current.timestamp - previous.timestamp) / 1000 : NaN;
        if (!current || gap > 0.2 || (Number.isFinite(elapsed) && (elapsed <= 0 || elapsed > 30 || gap * 1000 > 35 * elapsed))) {
            if (part.length >= 2)
                parts.push(part);
            part = [];
        }
        if (current && (!part.length || gap >= 0.0015)) {
            part.push(current.point);
            previous = current;
        }
        if (!current)
            previous = undefined;
    }
    if (part.length >= 2)
        parts.push(part);
    return parts;
}
export interface SnappedSegment {
    segmentKey: string;
    a: Point;
    b: Point;
}
// Sampling at globally aligned grid boundaries keeps common road stretches in
// phase even when contributors enter the road from different locations.
function gridSegments(points: Point[]): SnappedSegment[] {
    const segments: SnappedSegment[] = [];
    const last: (Point | undefined)[] = [undefined, undefined];
    const lastDistance = [0, 0];
    const distances = measureLine(points);
    for (let i = 1; i < points.length; i++) {
        const a = points[i - 1], b = points[i];
        for (const axis of [0, 1]) {
            const delta = b[axis] - a[axis];
            if (!delta)
                continue;
            const direction = Math.sign(delta);
            const start = a[axis] / STEP;
            const end = b[axis] / STEP;
            if (i > 1 && Math.sign(a[axis] - points[i - 2][axis]) === -direction)
                last[axis] = undefined;
            for (let boundary = direction > 0 ? Math.floor(start + 1e-9) + 1 : Math.ceil(start - 1e-9) - 1; direction * (boundary - end) <= 1e-9; boundary += direction) {
                const crossing = interpolate(a, b, (boundary * STEP - a[axis]) / delta);
                const prior = last[axis];
                const distance = distances[i - 1] + (distances[i] - distances[i - 1]) * (boundary * STEP - a[axis]) / delta;
                const traveled = distance - lastDistance[axis];
                lastDistance[axis] = distance;
                last[axis] = crossing;
                if (!prior || traveled > 0.13 || Math.abs(crossing[1 - axis] - prior[1 - axis]) > STEP)
                    continue;
                const cells = [prior, crossing].map(p => p.map(n => Math.round(n / GRID)));
                cells.sort((u, v) => u[0] - v[0] || u[1] - v[1]);
                const segmentKey = cells.map(cell => cell.join('_')).join('~');
                const snapped = cells.map(cell => cell.map(n => Number((n * GRID).toFixed(5))) as Point);
                // Avoid connecting samples across a tight turn or a GPS discontinuity.
                const lengthKm = haversineDistanceKm(snapped[0], snapped[1]);
                if (lengthKm >= 0.045 && lengthKm <= 0.12)
                    segments.push({ segmentKey, a: snapped[0], b: snapped[1] });
            }
        }
    }
    return segments;
}
export function extractPublicSegments(gpsData: unknown, trimMeters: number): SnappedSegment[] {
    const data = decryptLocationData(gpsData);
    if (!Array.isArray(data) || data.length < 3)
        return [];
    const origin = readPoint(data[0])?.point;
    const finish = readPoint(data[data.length - 1])?.point;
    if (!origin || !finish)
        return [];
    const parts = trackParts(data).map(points => ({ points, distances: measureLine(points) }));
    const totalKm = parts.reduce((km, part) => km + part.distances[part.distances.length - 1], 0);
    if (totalKm < 0.8)
        return [];
    const trimKm = Math.max(300, trimMeters) / 1000 + SNAP_MARGIN_KM;
    const unique = new Map<string, SnappedSegment>();
    let offset = 0;
    for (const { points, distances } of parts) {
        const partKm = distances[distances.length - 1];
        const start = Math.max(0, trimKm - offset);
        const end = Math.min(partKm, totalKm - trimKm - offset);
        offset += partKm;
        if (end <= start)
            continue;
        for (const segment of gridSegments(sliceLine(points, distances, start, end))) {
            if ([origin, finish].some(point => projectOnSegment(point, segment.a, segment.b).distanceKm < 0.05))
                continue;
            unique.set(segment.segmentKey, segment);
        }
    }
    return [...unique.values()];
}
