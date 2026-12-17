import { createHmac } from 'node:crypto';
import { Prisma } from '@prisma/client';
import { prisma } from '../lib/prisma.js';
import { corridorPrivacyConfig, extractPublicSegments } from './popularCorridorPrivacy.js';
type Tx = Prisma.TransactionClient;
const select = { id: true, userId: true, gpsData: true, activityType: true, shareWithCommunity: true,
    idempotencyKey: true, user: { select: { email: true, passwordHash: true } } } as const;
type Track = Prisma.ActivityGetPayload<{
    select: typeof select;
}>;
function digest(kind: string, id: bigint) {
    const secret = process.env.POPULAR_CORRIDOR_HASH_SECRET || process.env.LOCATION_DATA_ENCRYPTION_KEY;
    if (!secret)
        throw new Error('Missing corridor contribution secret');
    return createHmac('sha256', secret).update(`popular/${kind}/${id}`).digest('hex');
}
async function lock(tx: Tx) {
    await tx.$executeRaw `SELECT pg_advisory_xact_lock(724909318)`;
}
async function refresh(tx: Tx, ids: string[]) {
    if (!ids.length)
        return;
    await tx.$executeRaw `UPDATE popular_corridor_segments s SET
    "uniqueUserCount" = t.users, "passCount" = t.passes, "activityTypes" = t.types, "updatedAt" = now()
    FROM (SELECT "segmentId", count(distinct "userHash")::int users, count(*)::int passes,
      array_agg(distinct "activityType" order by "activityType") types FROM popular_corridor_contributions
      WHERE "segmentId" = ANY(${ids}) GROUP BY "segmentId") t WHERE s.id = t."segmentId"`;
    await tx.$executeRaw `DELETE FROM popular_corridor_segments s WHERE id = ANY(${ids})
    AND NOT EXISTS (SELECT 1 FROM popular_corridor_contributions c WHERE c."segmentId" = s.id)`;
}
async function aggregate(tx: Tx, track: Track) {
    if (!track.shareWithCommunity || !track.gpsData)
        return;
    const { privacyTrimMeters: trim } = corridorPrivacyConfig();
    const segments = extractPublicSegments(track.gpsData, trim);
    if (!segments.length)
        return;
    const demo = Boolean(track.user.passwordHash === '!disabled-karipa-popular-fixture' &&
        track.user.email.endsWith('@karipa.mock') && track.idempotencyKey?.startsWith('mock_popular_'));
    const labels = ['Manila South Road Stretch', 'Pulo – Looc Public Corridor', 'Nuvali Cycling Stretch',
        'Santa Rosa Community Stretch', 'Calamba Community Stretch'];
    const label = demo ? labels[Number(track.idempotencyKey?.split('_')[2])] ?? 'Laguna community stretch'
        : 'Community road corridor';
    const rows = segments.flatMap(({ segmentKey, a, b }) => [track.activityType, 'all'].map(type => ({
        id: `${demo ? 'demo' : 'community'}:${type}:${trim}:${segmentKey}`, key: segmentKey, type,
        ax: a[0], ay: a[1], bx: b[0], by: b[1],
    })));
    await tx.$executeRaw `INSERT INTO popular_corridor_segments
    (id,"segmentKey","activityType","startLng","startLat","endLng","endLat",geom,"lengthMeters","areaLabel",
     "isSeededDemo","trimMeters","tileX","tileY","updatedAt","activityTypes")
    SELECT id,key,type,ax,ay,bx,by,line,ST_Length(line::geography),${label},
      ${demo},${trim},floor(ax*20),floor(ay*20),now(),ARRAY[]::text[]
    FROM jsonb_to_recordset(${JSON.stringify(rows)}::jsonb) AS r(id text,key text,type text,ax float8,ay float8,bx float8,by float8)
    CROSS JOIN LATERAL (SELECT ST_SnapToGrid(ST_SetSRID(ST_MakeLine(ST_Point(ax,ay),ST_Point(bx,by)),4326),0.00025) line) g
    ON CONFLICT (id) DO NOTHING`;
    const activityHash = digest('activity', track.id), userHash = digest('user', track.userId);
    await tx.popularCorridorContribution.createMany({ data: rows.map(({ id }) => ({
            segmentId: id, activityHash, userHash, activityType: track.activityType,
        })), skipDuplicates: true });
    await refresh(tx, rows.map(r => r.id));
}
export async function aggregatePopularActivity(id: bigint) {
    await prisma.$transaction(async (tx) => {
        await lock(tx);
        const track = await tx.activity.findUnique({ where: { id }, select });
        if (track)
            await aggregate(tx, track);
    }, { timeout: 30000 });
}
export async function deleteActivityAndContributions(id: bigint) {
    await prisma.$transaction(async (tx) => {
        await lock(tx);
        const activityHash = digest('activity', id);
        const references = await tx.popularCorridorContribution.findMany({ where: { activityHash }, select: { segmentId: true } });
        await tx.popularCorridorContribution.deleteMany({ where: { activityHash } });
        await refresh(tx, references.map(row => row.segmentId));
        await tx.activity.delete({ where: { id } });
    });
}
export async function rebuildPopularCorridors() {
    await prisma.$transaction(async (tx) => {
        await lock(tx);
        await tx.popularCorridorSegment.deleteMany();
        let after = 0n;
        for (;;) {
            const tracks = await tx.activity.findMany({ where: { id: { gt: after }, shareWithCommunity: true },
                orderBy: { id: 'asc' }, take: 50, select });
            if (!tracks.length)
                break;
            for (const track of tracks)
                await aggregate(tx, track);
            after = tracks[tracks.length - 1].id;
        }
    }, { timeout: 600000 });
}
