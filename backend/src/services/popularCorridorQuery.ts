import { Prisma } from '@prisma/client';
import { prisma } from '../lib/prisma.js';
import { corridorPrivacyConfig, type CorridorActivityType } from './popularCorridorPrivacy.js';
import type { Point } from './corridorGeometry.js';
export interface Segment {
    segmentKey: string;
    activityType: string;
    activityTypes: string[];
    startLng: number;
    startLat: number;
    endLng: number;
    endLat: number;
    uniqueUserCount: number;
    passCount: number;
    lengthMeters: number;
    areaLabel: string;
    isSeededDemo: boolean;
}
function intensity(count: number) { return count >= 8 ? 'high' : count >= 5 ? 'medium' : 'low'; }
function summarize(rows: Segment[], nodes: string[]) {
    const first = rows[0];
    const coordinates = nodes.map(node => node.split('_').map(n => Number(n) / 4000) as Point);
    const uniqueUserCount = Math.min(...rows.map(row => row.uniqueUserCount));
    return { id: [first.activityType, Number(first.isSeededDemo), ...nodes].join(':'),
        title: first.areaLabel, coordinates, uniqueUserCount, intensity: intensity(uniqueUserCount),
        passCount: Math.min(...rows.map(row => row.passCount)), activityTypes: [...new Set(rows.flatMap(row => row.activityTypes))],
        approximateLengthKm: rows.reduce((sum, row) => sum + row.lengthMeters, 0) / 1000, privacyTrimmed: true };
}
export function groupSegments(rows: Segment[]) {
    const eligible = rows.filter(row => row.uniqueUserCount >= corridorPrivacyConfig().minUniqueUsers);
    const remaining = new Set(eligible);
    const adjacent = new Map<string, Segment[]>();
    const key = (row: Segment, node: string) => [row.isSeededDemo, row.activityType, node].join(':');
    for (const row of eligible)
        for (const node of row.segmentKey.split('~')) {
            const k = key(row, node);
            const bucket = adjacent.get(k) ?? [];
            bucket.push(row);
            adjacent.set(k, bucket);
        }
    const groups = [];
    for (const first of eligible) {
        if (!remaining.delete(first))
            continue;
        const chain = [first], nodes = first.segmentKey.split('~');
        for (let side = 0; side < 2; side++) {
            while (chain.length < 32) {
                const node = nodes[nodes.length - 1];
                const edges = adjacent.get(key(first, node))!;
                if (edges.length !== 2)
                    break;
                const next = edges.find(row => remaining.has(row));
                if (!next)
                    break;
                remaining.delete(next);
                chain.push(next);
                nodes.push(next.segmentKey.split('~').find(cell => cell !== node)!);
            }
            chain.reverse();
            nodes.reverse();
        }
        groups.push({ corridor: summarize(chain, nodes), rows: chain });
    }
    return groups;
}
async function query(type: string, spatial: Prisma.Sql) {
    const { minUniqueUsers, privacyTrimMeters } = corridorPrivacyConfig();
    return prisma.$queryRaw<Segment[]> `SELECT "segmentKey","activityType","activityTypes","startLng","startLat",
    "endLng","endLat","uniqueUserCount","passCount","lengthMeters","areaLabel","isSeededDemo"
    FROM popular_corridor_segments WHERE "activityType"=${type} AND "uniqueUserCount">=${minUniqueUsers}
    AND "trimMeters"=${privacyTrimMeters} AND ${spatial} ORDER BY "uniqueUserCount" DESC,"segmentKey" LIMIT 5000`;
}
export async function findPopularCorridors(type: CorridorActivityType, limit: number, region: {
    bbox: number[];
} | {
    lat: number;
    lng: number;
    radiusKm: number;
}) {
    const spatial = 'bbox' in region ? Prisma.sql `geom && ST_MakeEnvelope(${region.bbox[0]},${region.bbox[1]},${region.bbox[2]},${region.bbox[3]},4326)`
        : Prisma.sql `ST_DWithin(geom::geography,ST_SetSRID(ST_Point(${region.lng},${region.lat}),4326)::geography,${region.radiusKm * 1000})`;
    const groups = groupSegments(await query(type, spatial));
    const selected = groups.slice(0, limit);
    return { corridors: selected.map(g => g.corridor), segments: selected.flatMap(g => g.rows.map(row => ({
            type: 'Feature', geometry: { type: 'LineString', coordinates: [[row.startLng, row.startLat], [row.endLng, row.endLat]] },
            properties: { segmentKey: row.segmentKey, corridorId: g.corridor.id, intensity: intensity(row.uniqueUserCount),
                uniqueUserCount: row.uniqueUserCount, passCount: row.passCount, activityTypes: row.activityTypes },
        }))), meta: { ...corridorPrivacyConfig(), totalCorridors: groups.length, includesDemoData: selected.some(g => g.rows[0].isSeededDemo) } };
}
export async function resolveCorridor(id: string) {
    if (!/^(walking|running|cycling|jogging|all):[01](:-?\d{1,7}_-?\d{1,7}){2,33}$/.test(id))
        return;
    const [type, demo, ...nodes] = id.split(':');
    const keys = nodes.slice(1).map((node, i) => [nodes[i], node].sort((a, b) => {
        const [x, y] = a.split('_').map(Number), [u, v] = b.split('_').map(Number);
        return x - u || y - v;
    }).join('~'));
    const rows = await query(type, Prisma.sql `"isSeededDemo"=${demo === '1'} AND "segmentKey"=ANY(${keys})`);
    if (rows.length !== keys.length)
        return;
    return summarize(rows, nodes);
}
