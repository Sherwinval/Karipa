import { prisma } from '../lib/prisma.js';
import { getWeeklyLeaderboardPeriod } from '../lib/weeklyLeaderboardPeriod.js';

type RankedUser = {
  userId: bigint;
  name: string;
  profilePhoto: string | null;
  distanceMeters: number;
  activityCount: bigint;
  rank: bigint | null;
  distanceToNextRankKm: number | null;
  qualifies: boolean;
};

export async function getWeeklyLeaderboard(
  userId: bigint,
  now = new Date(),
  db: Pick<typeof prisma, '$queryRaw'> = prisma,
  activityType?: 'walking' | 'jogging' | 'running' | 'cycling',
) {
  const { periodStart, periodEnd } = getWeeklyLeaderboardPeriod(now);
  const rows = await db.$queryRaw<RankedUser[]>`
    WITH weekly_distances AS (
      SELECT u.id AS user_id, u.name,
        SUM(a.distance) AS distance_meters, COUNT(*) AS activity_count
      FROM public.tbl_users u
      JOIN public.activities a ON a.user_id = u.id
      WHERE u.is_verified = true AND a.distance > 0
        -- completed_at is currently required. JSON lookup also supports legacy
        -- nullable rows with created_at without requiring that legacy column.
        AND COALESCE(a.completed_at, (to_jsonb(a)->>'created_at')::timestamp) >= ${periodStart}
        AND COALESCE(a.completed_at, (to_jsonb(a)->>'created_at')::timestamp) < ${periodEnd}
        AND (${activityType ?? null}::text IS NULL OR a.activity_type = ${activityType ?? null})
      GROUP BY u.id, u.name
    ), ranked AS (
      SELECT *, ROW_NUMBER() OVER (
        ORDER BY distance_meters DESC, name COLLATE "C" ASC, user_id ASC
      ) AS rank,
      LAG(distance_meters) OVER (
        ORDER BY distance_meters DESC, name COLLATE "C" ASC, user_id ASC
      ) AS previous_distance
      FROM weekly_distances
    )
    SELECT u.id AS "userId", u.name, u.photo_data AS "profilePhoto",
      COALESCE(r.distance_meters, 0)::double precision AS "distanceMeters",
      COALESCE(r.activity_count, 0) AS "activityCount", r.rank,
      CASE WHEN r.previous_distance IS NULL THEN NULL
        ELSE ((r.previous_distance - r.distance_meters + 0.01) / 1000)::double precision
      END AS "distanceToNextRankKm",
      r.rank IS NOT NULL AS qualifies
    FROM public.tbl_users u LEFT JOIN ranked r ON r.user_id = u.id
    WHERE r.rank <= 50 OR u.id = ${userId}
    ORDER BY r.rank ASC NULLS LAST
  `;
  const serialize = (row: RankedUser) => ({
    rank: row.rank === null ? null : Number(row.rank),
    userId: row.userId.toString(),
    name: row.name,
    profilePhoto: row.profilePhoto,
    distanceMeters: Number(row.distanceMeters),
    totalDistanceKm: Number((Number(row.distanceMeters) / 1000).toFixed(5)),
    activityCount: Number(row.activityCount),
    isCurrentUser: row.userId === userId,
    qualifies: row.qualifies,
    distanceToNextRankKm: row.distanceToNextRankKm,
  });
  return {
    success: true,
    timezone: 'Asia/Manila',
    activityType: activityType ?? 'all',
    weekStart: periodStart.toISOString(),
    weekEnd: periodEnd.toISOString(),
    nextResetAt: periodEnd.toISOString(),
    // Keep aliases for older clients.
    periodStart: periodStart.toISOString(),
    periodEnd: periodEnd.toISOString(),
    entries: rows.filter(row => row.rank !== null && row.rank <= 50n).map(serialize),
    currentUser: rows.filter(row => row.userId === userId).map(serialize)[0] ?? null,
  };
}
