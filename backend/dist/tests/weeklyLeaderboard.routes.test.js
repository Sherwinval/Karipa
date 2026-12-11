import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import jwt from 'jsonwebtoken';
import request from 'supertest';
const mocks = vi.hoisted(() => ({ query: vi.fn(), user: vi.fn() }));
vi.mock('../lib/prisma.js', () => ({ prisma: {
        $queryRaw: mocks.query, user: { findUnique: mocks.user },
    } }));
import { activityRouter } from '../routes/activities.js';
const app = express();
app.use('/api/activities', activityRouter);
const endpoint = '/api/activities/leaderboard/weekly';
function get(activityType) {
    return request(app).get(activityType ? `${endpoint}?activityType=${activityType}` : endpoint).auth(jwt.sign({}, process.env.JWT_SECRET, { subject: '99' }), { type: 'bearer' });
}
function row(userId, rank, distanceMeters = 1000) {
    return { userId, rank, name: `Member ${userId}`, profilePhoto: 'data:image/png;base64,aGVsbG8=',
        distanceMeters, activityCount: rank === null ? 0n : 4n, qualifies: rank !== null,
        distanceToNextRankKm: rank !== null && rank > 1n ? 0.00001 : null };
}
beforeEach(() => {
    vi.stubEnv('JWT_SECRET', 'leaderboard-test-secret');
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-06-20T15:59:59Z'));
    mocks.user.mockResolvedValue({ sessionVersion: 0 });
    mocks.query.mockReset().mockResolvedValue([]);
});
afterEach(() => { vi.useRealTimers(); vi.unstubAllEnvs(); });
describe('weekly leaderboard HTTP contract', () => {
    it('requires a valid session', async () => {
        expect((await request(app).get(endpoint)).status).toBe(401);
        expect(mocks.query).not.toHaveBeenCalled();
    });
    it('changes its half-open query window exactly at Sunday midnight PHT', async () => {
        const before = await get();
        expect(before.status).toBe(200);
        expect(before.body.weekEnd).toBe('2026-06-20T16:00:00.000Z');
        vi.setSystemTime(new Date('2026-06-20T16:00:00Z'));
        const after = await get();
        expect(after.body.weekStart).toBe(before.body.weekEnd);
        expect(after.body.nextResetAt).toBe('2026-06-27T16:00:00.000Z');
        expect(after.body.timezone).toBe('Asia/Manila');
        expect(after.headers['cache-control']).toBe('no-store');
        const [parts, start, end] = mocks.query.mock.calls[1];
        const sql = parts.join('?');
        expect(start.toISOString()).toBe(after.body.weekStart);
        expect(end.toISOString()).toBe(after.body.weekEnd);
        expect(sql).toContain('u.is_verified = true AND a.distance > 0');
        expect(sql).toContain("COALESCE(a.completed_at, (to_jsonb(a)->>'created_at')::timestamp) >=");
        expect(sql).toContain("COALESCE(a.completed_at, (to_jsonb(a)->>'created_at')::timestamp) <");
        expect(sql).toContain('SUM(a.distance)');
        expect(sql).toContain('COUNT(*)');
        expect(sql).toContain('distance_meters DESC, name COLLATE "C" ASC, user_id ASC');
        expect(mocks.query.mock.calls[1].slice(3, 5)).toEqual([null, null]);
        expect(sql).not.toContain('recording_mode =');
    });
    it.each(['walking', 'jogging', 'running', 'cycling'])('filters %s before aggregation and ranking', async (activityType) => {
        const response = await get(activityType);
        expect(response.status).toBe(200);
        expect(response.body.activityType).toBe(activityType);
        const [parts, , , filter, repeatedFilter] = mocks.query.mock.calls[0];
        expect(filter).toBe(activityType);
        expect(repeatedFilter).toBe(activityType);
        expect(parts.join('?')).toContain('a.activity_type =');
    });
    it('rejects unsupported activity filters', async () => {
        expect((await get('swimming')).status).toBe(400);
        expect(mocks.query).not.toHaveBeenCalled();
    });
    it('does not misreport a database outage as an expired token', async () => {
        mocks.user.mockRejectedValueOnce(new Error('database unavailable'));
        expect((await get()).status).toBe(503);
        expect(mocks.query).not.toHaveBeenCalled();
    });
    it('returns only 50 entries and an exact current-user rank below the cutoff, with avatars', async () => {
        mocks.query.mockResolvedValue([
            ...Array.from({ length: 50 }, (_, i) => row(BigInt(i + 1), BigInt(i + 1))),
            row(99n, 73n, 1234.56),
        ]);
        const { body } = await get();
        expect(body.entries).toHaveLength(50);
        expect(body.entries[0]).toMatchObject({ userId: '1', rank: 1,
            profilePhoto: 'data:image/png;base64,aGVsbG8=', activityCount: 4 });
        expect(body.currentUser).toMatchObject({ userId: '99', rank: 73,
            totalDistanceKm: 1.23456, activityCount: 4, qualifies: true, isCurrentUser: true });
    });
    it('returns an unranked zero-distance current user in an empty week', async () => {
        mocks.query.mockResolvedValue([row(99n, null, 0)]);
        const { body } = await get();
        expect(body.entries).toEqual([]);
        expect(body.currentUser).toMatchObject({ rank: null, totalDistanceKm: 0,
            activityCount: 0, qualifies: false });
    });
    it('returns a retryable error when the database fails', async () => {
        mocks.query.mockRejectedValue(new Error('offline'));
        expect((await get()).status).toBe(500);
    });
});
