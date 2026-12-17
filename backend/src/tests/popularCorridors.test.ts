import { describe, it, expect, vi } from 'vitest';
import express from 'express';
import request from 'supertest';
import { extractPublicSegments } from '../services/popularCorridorPrivacy.js';
import { corridorCoverage, planStretch } from '../services/corridorRouting.js';
import { popularRoutes } from '../routes/popularRoutes.js';
import { haversineDistanceKm } from '../services/routingGeometry.js';
import type { Point } from '../services/corridorGeometry.js';
const { query } = vi.hoisted(() => ({ query: vi.fn() }));
vi.mock('../lib/prisma.js', () => ({ prisma: { $queryRaw: query } }));
describe('popular corridors', () => {
    const line: Point[] = Array.from({ length: 101 }, (_, i) => [121 + i * 0.0002, 14]);
    it('removes both private ends and merges reversed traversals', () => {
        const segments = extractPublicSegments(line, 300);
        expect(segments.length).toBeGreaterThan(3);
        expect(segments.map(s => s.segmentKey).sort()).toEqual(extractPublicSegments([...line].reverse(), 300).map(s => s.segmentKey).sort());
        for (const s of segments)
            for (const p of [s.a, s.b])
                for (const end of [line[0], line[100]])
                    expect(haversineDistanceKm(p, end)).toBeGreaterThan(0.3);
        expect(extractPublicSegments(line.slice(0, 20), 300)).toEqual([]);
    });
    it('clips nearby stretches and computes overlap and minimum target hints', () => {
        const clipped = planStretch(line, line[0], 1, 0.2).stretch!;
        expect(haversineDistanceKm(clipped[0], clipped[clipped.length - 1])).toBeCloseTo(0.5, 2);
        expect(corridorCoverage(clipped, line)).toBe(100);
        expect(planStretch(line, [121, 14.04], 2, 0.2).suggestedMinDistanceKm).toBe(9.5);
    });
    it('serves only thresholded public properties to a guest', async () => {
        const app = express();
        app.use('/api/routes', popularRoutes);
        const row = { segmentKey: '484000_56000~484003_56000', startLng: 121, endLng: 121.00075, startLat: 14, endLat: 14,
            activityType: 'all', activityTypes: ['running'], passCount: 5, uniqueUserCount: 3, lengthMeters: 82,
            areaLabel: 'Community road corridor', isSeededDemo: true, email: 'secret', userId: 'private', activityHash: 'private' };
        query.mockResolvedValue([row, { ...row, segmentKey: 'decoy', uniqueUserCount: 2 }]);
        const response = await request(app).get('/api/routes/popular?lat=14&lng=121').expect(200);
        expect(response.body.corridors).toHaveLength(1);
        expect(response.body.segments).toHaveLength(1);
        expect(JSON.stringify(response.body)).not.toMatch(/decoy|private|activityHash|email|userId/);
        await request(app).get('/api/routes/popular?bbox=,1,2,3').expect(400);
    });
});
