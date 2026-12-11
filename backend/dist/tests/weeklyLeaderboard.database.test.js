import { randomUUID } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { prisma } from '../lib/prisma.js';
import { getWeeklyLeaderboard } from '../services/weeklyLeaderboardService.js';
// Opt in against a test PostgreSQL database. All fixtures are rolled back,
// including on assertion failure. No existing account is edited.
describe.skipIf(process.env.RUN_LEADERBOARD_DB_TESTS !== 'true')('PostgreSQL weekly ranking', () => {
    it('aggregates all modes/types, excludes unverified/zero/prior weeks and breaks ties exactly', async () => {
        const rollback = new Error('rollback leaderboard fixtures');
        await expect(prisma.$transaction(async (tx) => {
            const suffix = randomUUID();
            const makeUser = (name, verified = true) => tx.user.create({ data: {
                    name, email: `${name}-${suffix}@example.invalid`, passwordHash: 'test-only', isVerified: verified,
                    photoData: 'test-avatar',
                } });
            const alice = await makeUser('AAA-Leaderboard');
            const bob = await makeUser('BBB-Leaderboard');
            const sameName = await makeUser('BBB-Leaderboard-copy');
            await tx.user.update({ where: { id: sameName.id }, data: { name: bob.name } });
            const unverified = await makeUser('Unverified', false);
            const zero = await makeUser('Zero');
            const add = (userId, distance, completedAt, activityType = 'walking', recordingMode = 'plan_route') => tx.activity.create({ data: {
                    userId, distance, duration: 60, activityType, recordingMode,
                    startedAt: new Date('2001-06-09T15:00:00Z'), completedAt: new Date(completedAt),
                } });
            // Sunday, June 10, 2001 starts at Saturday 16:00 UTC.
            await add(alice.id, 999, '2001-06-09T15:59:59Z');
            for (const [i, type] of ['walking', 'jogging', 'running', 'cycling'].entries()) {
                await add(alice.id, 0.1, '2001-06-09T16:00:00Z', type, i % 2 ? 'free_recording' : 'plan_route');
            }
            await add(bob.id, 0.4, '2001-06-09T16:00:01Z');
            await add(sameName.id, 0.4, '2001-06-09T16:00:01Z');
            await add(unverified.id, 100000, '2001-06-09T16:00:01Z');
            await add(zero.id, 0, '2001-06-09T16:00:01Z');
            await add(alice.id, 900, '2001-06-16T16:00:00Z'); // exclusive end
            const before = await getWeeklyLeaderboard(alice.id, new Date('2001-06-09T15:59:59Z'), tx);
            expect(before.currentUser?.distanceMeters).toBe(999);
            const after = await getWeeklyLeaderboard(alice.id, new Date('2001-06-09T16:00:01Z'), tx);
            const fixtures = after.entries.filter(e => [alice.id, bob.id, sameName.id].map(String).includes(e.userId));
            expect(fixtures.map(e => e.userId)).toEqual([alice.id, bob.id, sameName.id].map(String));
            expect(after.currentUser).toMatchObject({ totalDistanceKm: 0.0004, activityCount: 4, profilePhoto: 'test-avatar' });
            for (const type of ['walking', 'jogging', 'running', 'cycling']) {
                const category = await getWeeklyLeaderboard(alice.id, new Date('2001-06-09T16:00:01Z'), tx, type);
                expect(category.currentUser).toMatchObject({ totalDistanceKm: 0.0001, activityCount: 1 });
                if (type !== 'walking') {
                    expect(category.entries.some(e => e.userId === bob.id.toString())).toBe(false);
                }
            }
            expect(after.entries.some(e => e.userId === unverified.id.toString())).toBe(false);
            const empty = await getWeeklyLeaderboard(zero.id, new Date('2001-06-09T16:00:01Z'), tx);
            expect(empty.currentUser).toMatchObject({ rank: null, totalDistanceKm: 0, qualifies: false });
            // More than 50 verified members; the current user still gets an exact row.
            for (let i = 0; i < 51; i++) {
                const member = await makeUser(`Member-${i}`);
                await add(member.id, 10, '2001-06-09T16:00:01Z');
            }
            const below = await getWeeklyLeaderboard(alice.id, new Date('2001-06-09T16:00:01Z'), tx);
            expect(below.entries).toHaveLength(50);
            expect(below.currentUser?.rank).toBeGreaterThan(50);
            throw rollback;
        }, { timeout: 60_000 })).rejects.toBe(rollback);
    }, 65_000);
});
