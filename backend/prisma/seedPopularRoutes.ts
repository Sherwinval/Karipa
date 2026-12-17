import { prisma } from '../src/lib/prisma.js';
import { pathToFileURL } from 'node:url';
import { encryptLocationData } from '../src/lib/locationEncryption.js';
import { measureLine, interpolate, type Point } from '../src/services/corridorGeometry.js';
import { buildOrsDirectionsRequest, parseRoute, requestDirections } from '../src/services/orsDirections.js';
import { rebuildPopularCorridors } from '../src/services/popularCorridorsService.js';
const users = Array.from({ length: 8 }, (_, i) => `corridor-${i + 1}@karipa.mock`);
const marker = '!disabled-karipa-popular-fixture';
const roads: {
    type: string;
    points: Point[];
}[] = [
    { type: 'running', points: [[121.125, 14.246], [121.129, 14.239], [121.133, 14.233]] },
    { type: 'walking', points: [[121.139, 14.235], [121.144, 14.238], [121.151, 14.242]] },
    { type: 'cycling', points: [[121.055, 14.235], [121.051, 14.230], [121.046, 14.223]] },
    { type: 'jogging', points: [[121.098, 14.287], [121.104, 14.284], [121.111, 14.281]] },
    { type: 'cycling', points: [[121.151, 14.205], [121.158, 14.208], [121.163, 14.211]] },
];
async function roadShape(type: string, points: Point[]) {
    const start = { latitude: points[0][1], longitude: points[0][0] };
    const last = points[points.length - 1];
    const body = buildOrsDirectionsRequest(type, 2, {}, start, 0, last);
    body.coordinates = points;
    body.radiuses = points.map(() => 45);
    try {
        return parseRoute(await requestDirections(type, body, 1800), type, 2, {}, start, 'seed', false, undefined, last).geometry.coordinates;
    }
    catch {
        return points;
    }
}
export async function seedPopularRoutes() {
    for (const [g, road] of roads.entries()) {
        const middle = await roadShape(road.type, road.points);
        for (let i = 0; i < users.length; i++) {
            const user = await prisma.user.upsert({ where: { email: users[i] }, update: {},
                create: { email: users[i], name: `Community sample ${i + 1}`, passwordHash: marker, isVerified: true } });
            if (user.passwordHash !== marker)
                throw new Error('Mock namespace already in use');
            const shared = i % 2 ? [...middle].reverse() : middle;
            const offset = (p: Point, angle: number): Point => [p[0] + 0.006 * Math.cos(angle), p[1] + 0.006 * Math.sin(angle)];
            const line = [offset(shared[0], i * Math.PI / 4), ...shared, offset(shared[shared.length - 1], (i + 2) * Math.PI / 4)];
            await save(user.id, g, i, road.type, line);
            if (g === 0 && i === 0)
                await save(user.id, 9, i, 'walking', [[121.12, 14.20], [121.13, 14.20], [121.14, 14.20]]);
        }
    }
    await rebuildPopularCorridors();
}
async function save(userId: bigint, g: number, i: number, type: string, line: Point[]) {
    const key = `mock_popular_${g}_${i}`;
    const distances = measureLine(line);
    const distance = distances[distances.length - 1] * 1000;
    const points: Point[] = [line[0]];
    for (let j = 1; j < line.length; j++) {
        const steps = Math.ceil((distances[j] - distances[j - 1]) * 1000 / 20);
        for (let k = 1; k <= steps; k++)
            points.push(interpolate(line[j - 1], line[j], k / steps));
    }
    const completedAt = new Date((Math.floor(Date.now() / 86400000) - 11 - (g + i) % 32) * 86400000);
    const duration = Math.round(distance / (type === 'cycling' ? 5 : 2));
    const dates = { startedAt: new Date(+completedAt - duration * 1000), completedAt };
    await prisma.activity.upsert({ where: { userId_idempotencyKey: { userId, idempotencyKey: key } }, update: dates, create: {
            userId, idempotencyKey: key, activityType: type, distance, duration, ...dates,
            gpsData: encryptLocationData(points.map(([longitude, latitude]) => ({ longitude, latitude }))),
            routeData: encryptLocationData({ geometry: { type: 'LineString', coordinates: line } }),
        } });
}
export async function cleanPopularRoutes() {
    await prisma.$transaction(async (tx) => {
        await tx.$executeRaw `SELECT pg_advisory_xact_lock(724909318)`;
        const owned = { email: { in: users }, passwordHash: marker };
        const keys = roads.flatMap((_, g) => users.map((_, i) => `mock_popular_${g}_${i}`)).concat('mock_popular_9_0');
        await tx.activity.deleteMany({ where: { user: owned, idempotencyKey: { in: keys } } });
        await tx.user.deleteMany({ where: { ...owned, activities: { none: {} }, routes: { none: {} } } });
        await tx.popularCorridorSegment.deleteMany({ where: { isSeededDemo: true } });
    });
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
    try {
        await (process.argv.includes('--clean') ? cleanPopularRoutes() : seedPopularRoutes());
    }
    finally {
        await prisma.$disconnect();
    }
}
