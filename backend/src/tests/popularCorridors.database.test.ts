import { expect, it } from 'vitest';
import request from 'supertest';
import express from 'express';
import { prisma } from '../lib/prisma.js';
import { getWeeklyLeaderboardPeriod } from '../lib/weeklyLeaderboardPeriod.js';
import { routeRouter } from '../routes/routes.js';
import { resolveCorridor } from '../services/popularCorridorQuery.js';
import { isEncryptedLocationData } from '../lib/locationEncryption.js';
it.skipIf(process.env.TEST_SEEDED_CORRIDORS !== '1')('verifies deployed Laguna demo privacy, deduplication and public handoff', async () => {
    const rows = await prisma.activity.findMany({ where: { user: { passwordHash: '!disabled-karipa-popular-fixture' },
            idempotencyKey: { startsWith: 'mock_popular_' } }, select: { userId: true, idempotencyKey: true, completedAt: true, gpsData: true, routeData: true } });
    expect(rows.length).toBe(41);
    expect(new Set(rows.map(r => r.userId)).size).toBe(8);
    expect(new Set(rows.map(r => r.idempotencyKey)).size).toBe(41);
    for (const row of rows) {
        expect(row.completedAt < getWeeklyLeaderboardPeriod().periodStart).toBe(true);
        expect(isEncryptedLocationData(row.gpsData) && isEncryptedLocationData(row.routeData)).toBe(true);
    }
    const app = express();
    app.use(express.json());
    app.use('/api/routes', routeRouter);
    const { body } = await request(app).get('/api/routes/popular?bbox=121,14.17,121.2,14.32&limit=100').expect(200);
    expect(body.meta.includesDemoData).toBe(true);
    expect(body.corridors.length).toBeGreaterThanOrEqual(5);
    for (const row of body.corridors) {
        expect(row.uniqueUserCount).toBeGreaterThanOrEqual(3);
        expect(row.privacyTrimmed).toBe(true);
        expect(row.title).not.toBe('Laguna community stretch');
    }
    const chosen = body.corridors[0];
    const resolved = await resolveCorridor(chosen.id);
    expect(resolved?.coordinates).toEqual(chosen.coordinates);
    await request(app).post('/api/routes/generate').send({ corridorId: 'missing', activity: 'running', targetDistanceKm: 5,
        startLocation: { latitude: 14.24, longitude: 121.12 } }).expect(404);
}, 30000);
