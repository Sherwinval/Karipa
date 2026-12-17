import { haversineDistanceKm } from './routingGeometry.js';
export type Point = [
    number,
    number
];
export function interpolate(a: Point, b: Point, fraction: number): Point {
    return [a[0] + (b[0] - a[0]) * fraction, a[1] + (b[1] - a[1]) * fraction];
}
export function projectOnSegment(point: Point, a: Point, b: Point) {
    const scale = Math.cos(point[1] * Math.PI / 180);
    const dx = (b[0] - a[0]) * scale;
    const dy = b[1] - a[1];
    const fraction = Math.min(1, Math.max(0, ((point[0] - a[0]) * scale * dx + (point[1] - a[1]) * dy) / (dx * dx + dy * dy || 1)));
    const coordinate = interpolate(a, b, fraction);
    return { fraction, coordinate, distanceKm: haversineDistanceKm(point, coordinate) };
}
export function measureLine(points: Point[]) {
    const distances = [0];
    for (let i = 1; i < points.length; i++) {
        distances.push(distances[i - 1] + haversineDistanceKm(points[i - 1], points[i]));
    }
    return distances;
}
export function pointAtDistance(points: Point[], distances: number[], km: number): Point {
    const end = distances.findIndex(distance => distance >= km);
    if (end < 0)
        return points[points.length - 1];
    if (end === 0)
        return points[0];
    return interpolate(points[end - 1], points[end], (km - distances[end - 1]) / (distances[end] - distances[end - 1]));
}
export function sliceLine(points: Point[], distances: number[], startKm: number, endKm: number): Point[] {
    return [pointAtDistance(points, distances, startKm),
        ...points.filter((_, index) => distances[index] > startKm && distances[index] < endKm),
        pointAtDistance(points, distances, endKm)];
}
