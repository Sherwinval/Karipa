import { afterEach, beforeEach, describe, it, expect, vi } from 'vitest';
import request from 'supertest';
import express from 'express';
import cors from 'cors';
import dotenv from 'dotenv';
dotenv.config({ path: ['.env', '../.env'] });
import { prisma } from '../lib/prisma.js';
import { authRouter } from '../routes/auth.js';
import { activityRouter } from '../routes/activities.js';
import { routeRouter } from '../routes/routes.js';
import { generateCandidateRoutes } from '../services/routingService.js';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
const app = express();
app.use(cors());
app.use(express.json());
app.use('/api/auth', authRouter);
app.use('/api/activities', activityRouter);
app.use('/api/routes', routeRouter);
describe('Weekly leaderboard access', () => {
    it('requires authentication before returning leaderboard data', async () => {
        const response = await request(app).get('/api/activities/leaderboard/weekly');
        expect(response.status).toBe(401);
    });
});
const originalValhallaBaseUrl = process.env.VALHALLA_BASE_URL;
const originalAiRouteRankingEnabled = process.env.AI_ROUTE_RANKING_ENABLED;
const originalGroqKey = process.env.GROQ_API_KEY;
const originalGroqEnabled = process.env.GROQ_ENABLED;
const originalMaxDeviation = process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
const originalLocationEncryptionKey = process.env.LOCATION_DATA_ENCRYPTION_KEY;
beforeEach(() => {
    vi.stubEnv('ROUTING_PROVIDER', 'valhalla');
    process.env.LOCATION_DATA_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');
});
afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
    if (originalGroqKey === undefined)
        delete process.env.GROQ_API_KEY;
    else
        process.env.GROQ_API_KEY = originalGroqKey;
    if (originalLocationEncryptionKey === undefined) {
        delete process.env.LOCATION_DATA_ENCRYPTION_KEY;
    }
    else {
        process.env.LOCATION_DATA_ENCRYPTION_KEY = originalLocationEncryptionKey;
    }
    if (originalValhallaBaseUrl === undefined) {
        delete process.env.VALHALLA_BASE_URL;
    }
    else {
        process.env.VALHALLA_BASE_URL = originalValhallaBaseUrl;
    }
    if (originalAiRouteRankingEnabled === undefined) {
        delete process.env.AI_ROUTE_RANKING_ENABLED;
    }
    else {
        process.env.AI_ROUTE_RANKING_ENABLED = originalAiRouteRankingEnabled;
    }
    if (originalGroqEnabled === undefined) {
        delete process.env.GROQ_ENABLED;
    }
    else {
        process.env.GROQ_ENABLED = originalGroqEnabled;
    }
    if (originalMaxDeviation === undefined) {
        delete process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
    }
    else {
        process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = originalMaxDeviation;
    }
});
function encodePolyline(points) {
    let previousLat = 0;
    let previousLon = 0;
    let encoded = '';
    for (const [lat, lon] of points) {
        const scaledLat = Math.round(lat * 1e6);
        const scaledLon = Math.round(lon * 1e6);
        for (const delta of [scaledLat - previousLat, scaledLon - previousLon]) {
            let value = delta < 0 ? ~(delta << 1) : delta << 1;
            while (value >= 0x20) {
                encoded += String.fromCharCode((0x20 | (value & 0x1f)) + 63);
                value >>= 5;
            }
            encoded += String.fromCharCode(value + 63);
        }
        previousLat = scaledLat;
        previousLon = scaledLon;
    }
    return encoded;
}
function mockRouteShape(distanceKm, lat, lon) {
    const sideKm = distanceKm / 4;
    const latOffset = sideKm / 111.32;
    const lonOffset = sideKm / (111.32 * Math.cos(lat * Math.PI / 180));
    return encodePolyline([
        [lat, lon],
        [lat + latOffset, lon],
        [lat + latOffset, lon + lonOffset],
        [lat, lon + lonOffset],
        [lat, lon],
    ]);
}
describe('Routing Service & AI Recommendation', () => {
    it.each(['/evaluate', '/recommend'])('rejects client-supplied route geometry at %s', async (endpoint) => {
        const response = await request(app)
            .post(`/api/routes${endpoint}`)
            .send({ routes: [{ geometry: { type: 'LineString', coordinates: [] } }] });
        expect(response.status).toBe(410);
        expect(response.body.code).toBe('VALHALLA_GENERATION_REQUIRED');
    });
    it('generates routes through Valhalla routing service for the requested coordinates', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        vi.stubGlobal('fetch', vi.fn(async (_input, init) => {
            const body = JSON.parse(String(init?.body));
            const { lat, lon } = body.locations[0];
            return new Response(JSON.stringify({
                trip: {
                    legs: [{
                            shape: mockRouteShape(3, lat, lon),
                            summary: { length: 3.0, time: 600 },
                        }],
                    summary: { length: 3.0, time: 600 },
                },
            }), { status: 200 });
        }));
        const startLocation = { latitude: 14.5995, longitude: 120.9842 };
        const candidates = await generateCandidateRoutes('running', 3.0, { preferLoop: true }, startLocation);
        expect(candidates).toBeDefined();
        expect(Array.isArray(candidates)).toBe(true);
        expect(candidates.length).toBeGreaterThan(0);
        const first = candidates[0];
        expect(first.distanceKm).toBeGreaterThan(0);
        expect(first.geometry).toBeDefined();
        expect(first.geometry.type).toBe('LineString');
        expect(first.geometry.coordinates.length).toBeGreaterThan(1);
        expect(first.features).toBeDefined();
    }, 15000);
    it('uses selected Valhalla preferences and continues when Groq is disabled', async () => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        process.env.AI_ROUTE_RANKING_ENABLED = 'false';
        process.env.GROQ_ENABLED = 'false';
        const requests = [];
        vi.stubGlobal('fetch', vi.fn(async (_input, init) => {
            requests.push(init ?? {});
            const body = JSON.parse(String(init?.body));
            return new Response(JSON.stringify({
                trip: {
                    legs: [{
                            shape: mockRouteShape(3, body.locations[0].lat, body.locations[0].lon),
                            summary: { length: 3, time: 600 },
                        }],
                    summary: { length: 3, time: 600 },
                },
            }), { status: 200 });
        }));
        const response = await request(app)
            .post('/api/routes/generate')
            .send({
            activity: 'running',
            targetDistanceKm: 3,
            preferences: { preferSidewalks: true },
            additionalNotes: 'avoid hills',
            startLocation: { latitude: 14.5995, longitude: 120.9842 },
        });
        expect(response.status).toBe(200);
        expect(response.body.success).toBe(true);
        expect(response.body.meta.notesInterpreted).toBe(false);
        expect(JSON.parse(String(requests[0].body)).costing_options.pedestrian.sidewalk_factor).toBe(0.5);
        expect(response.body.routes[0].rankingSource).toBe('deterministic_fallback');
    });
    it('returns usable alternatives outside the preferred distance tolerance', async () => {
        vi.stubEnv('ROUTE_MAX_DISTANCE_DEVIATION_KM', '');
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        process.env.AI_ROUTE_RANKING_ENABLED = 'false';
        process.env.GROQ_ENABLED = 'false';
        vi.stubGlobal('fetch', vi.fn(async (_input, init) => {
            const body = JSON.parse(String(init?.body));
            return new Response(JSON.stringify({
                trip: {
                    legs: [{
                            shape: mockRouteShape(6, body.locations[0].lat, body.locations[0].lon),
                            summary: { length: 6, time: 1000 },
                        }],
                    summary: { length: 6, time: 1000 },
                },
            }), { status: 200 });
        }));
        const response = await request(app)
            .post('/api/routes/generate')
            .send({
            activity: 'running',
            targetDistanceKm: 5,
            preferences: {},
            startLocation: { latitude: 14.5995, longitude: 120.9842 },
        });
        expect(response.status).toBe(200);
        expect(response.body.routes[0].distanceKm).toBe(6);
        expect(response.body.meta.closeCandidateAvailable).toBe(false);
    });
    it.each([true, false, 'unavailable'])('returns 3?5 options for 7.5 km with all switches enabled (Groq=%s)', async (groqEnabled) => {
        process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
        process.env.GROQ_ENABLED = String(groqEnabled);
        process.env.GROQ_API_KEY = 'test-key';
        delete process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM;
        let adjustments = 0;
        let evaluations = 0;
        let alternatives = 0;
        vi.stubGlobal('fetch', vi.fn(async (input, init) => {
            const body = JSON.parse(String(init?.body));
            if (String(input).includes('localhost:8002')) {
                // Sparse network: all strict loops snap to the same route. Only the
                // final out-and-back pass exposes multiple distinct routable options.
                const alternative = body.locations.length === 3;
                const distance = alternative ? 6.5 + (++alternatives % 8) * 0.14 : 9;
                return new Response(JSON.stringify({ trip: {
                        legs: [{ shape: mockRouteShape(distance, body.locations[0].lat, body.locations[0].lon) }],
                        summary: { length: distance, time: distance * 360 },
                    } }), { status: 200 });
            }
            const prompt = body.messages.at(-1).content;
            if (groqEnabled === 'unavailable') {
                if (prompt.includes('additional route construction scale'))
                    adjustments++;
                else
                    evaluations++;
                return new Response('{}', { status: 503 });
            }
            let result;
            if (prompt.includes('additional route construction scale')) {
                adjustments++;
                expect(prompt).toContain('[9]');
                result = { additionalScales: [0.5, 0.9], explanation: 'Try shorter construction distances.', suggestions: [] };
            }
            else {
                evaluations++;
                const candidates = JSON.parse(prompt.split('\n').at(-1));
                expect(candidates.length).toBeGreaterThanOrEqual(3);
                expect(candidates.length).toBeLessThanOrEqual(8);
                expect(candidates.some((candidate) => candidate.generationNote?.includes('relaxed'))).toBe(true);
                const ids = candidates.map((candidate) => candidate.id).reverse();
                result = {
                    rankedRouteIds: ids,
                    candidateReasons: ids.map((routeId) => ({ routeId, reason: 'A solid alternative near your 7.5 km target.' })),
                    distanceInsight: 'Loop preferences were relaxed to provide more options.',
                };
            }
            return new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify(result) } }] }), { status: 200 });
        }));
        const response = await request(app).post('/api/routes/generate').send({
            activity: 'walking', targetDistanceKm: 7.5,
            preferences: { preferLoop: true, avoidMajorRoads: true, preferSidewalks: true },
            startLocation: { latitude: 14.5995, longitude: 120.9842 },
        });
        expect(response.status).toBe(200);
        expect(response.body.routes.length).toBeGreaterThanOrEqual(3);
        expect(response.body.routes.length).toBeLessThanOrEqual(5);
        expect(new Set(response.body.routes.map((route) => route.id)).size).toBe(response.body.routes.length);
        expect(response.body.meta.fallbackNotes.join(' ')).toContain('relaxed');
        expect(adjustments).toBe(groqEnabled ? 1 : 0);
        expect(evaluations).toBe(groqEnabled ? 1 : 0);
        expect(response.body.routes.every((route) => route.rankingSource === (groqEnabled === true ? 'ai_assisted' : 'deterministic_fallback'))).toBe(true);
        if (groqEnabled === true) {
            expect(response.body.routes[0].reasoning).toContain('solid alternative');
            expect(response.body.meta.distanceInsight).toContain('Loop preferences were relaxed');
        }
    });
    it('ranks candidate routes by distance and preferences', async () => {
        process.env.AI_ROUTE_RANKING_ENABLED = 'false';
        process.env.ROUTE_MAX_DISTANCE_DEVIATION_KM = '5';
        const mockCandidates = [
            {
                id: 'route-1',
                name: 'Route Alpha',
                activityType: 'running',
                distanceKm: 5.1,
                distanceMeters: 5100,
                durationSeconds: 1800,
                geometry: { type: 'LineString', coordinates: [[120.98, 14.59], [120.99, 14.60]] },
                features: {
                    distanceDeltaKm: 0.1,
                    isLoop: true,
                    sidewalkRatio: 0.9,
                    majorRoadRatio: 0.05,
                    cyclingLaneRatio: 0.2,
                    roadTypes: ['Parkway', 'Residential'],
                },
            },
            {
                id: 'route-2',
                name: 'Route Beta',
                activityType: 'running',
                distanceKm: 8.5,
                distanceMeters: 8500,
                durationSeconds: 3000,
                geometry: { type: 'LineString', coordinates: [[120.98, 14.59], [121.00, 14.61], [121.02, 14.63], [121.04, 14.65]] },
                features: {
                    distanceDeltaKm: 3.5,
                    isLoop: false,
                    sidewalkRatio: 0.4,
                    majorRoadRatio: 0.6,
                    cyclingLaneRatio: 0.1,
                    roadTypes: ['Highway'],
                },
            },
        ];
        const ranked = await rankCandidateRoutes('running', 5.0, { preferLoop: true, avoidMajorRoads: true }, mockCandidates);
        expect(ranked).toBeDefined();
        expect(ranked.length).toBe(2);
        expect(ranked[0].id).toBe('route-1');
        expect(ranked[0].isTopRecommendation).toBe(true);
        expect(ranked[0].absoluteDistanceDeviationKm).toBeCloseTo(0.1);
        expect(ranked[0].percentageDistanceDeviation).toBeCloseTo(2);
        expect(ranked[0].score).toBeGreaterThan(ranked[1].score);
        expect(ranked[0].suitability).toBeDefined();
    });
});
describe('Full End-to-End API Suite', () => {
    const testEmail = `test-user-${Date.now()}@karipa.local`;
    const testPassword = 'Password123!';
    let authToken = '';
    let createdUserId = '';
    let createdActivityId = '';
    let createdRouteId = '';
    it('registers user, verifies account, and logs in', async () => {
        // 1. Register
        const regRes = await request(app)
            .post('/api/auth/register')
            .send({
            name: 'Test Runner',
            email: testEmail,
            password: testPassword,
        });
        expect(regRes.status).toBe(201);
        expect(regRes.body.success).toBe(true);
        // Direct verify for test runner
        const userInDb = await prisma.user.findUnique({ where: { email: testEmail } });
        expect(userInDb).toBeDefined();
        createdUserId = userInDb.id.toString();
        await prisma.user.update({
            where: { id: userInDb.id },
            data: { isVerified: true, otp: null },
        });
        // 2. Login
        const loginRes = await request(app)
            .post('/api/auth/login')
            .send({
            email: testEmail,
            password: testPassword,
        });
        expect(loginRes.status).toBe(200);
        expect(loginRes.body.success).toBe(true);
        expect(loginRes.body.token).toBeDefined();
        authToken = loginRes.body.token;
        // 3. Check /api/auth/me
        const meRes = await request(app)
            .get('/api/auth/me')
            .set('Authorization', `Bearer ${authToken}`);
        expect(meRes.status).toBe(200);
        expect(meRes.body.user.email).toBe(testEmail);
        expect(meRes.body.user.name).toBe('Test Runner');
    }, 30000);
    it('generates real routes via /api/routes/generate', async () => {
        process.env.AI_ROUTE_RANKING_ENABLED = 'false';
        const genRes = await request(app)
            .post('/api/routes/generate')
            .send({
            activity: 'running',
            targetDistanceKm: 3.5,
            preferences: { preferLoop: true, avoidMajorRoads: true },
            startLocation: { latitude: 14.5995, longitude: 120.9842 },
        });
        expect(genRes.status).toBe(200);
        expect(genRes.body.success).toBe(true);
        expect(genRes.body.routes.length).toBeGreaterThan(0);
        const topRoute = genRes.body.routes[0];
        expect(topRoute.geometry.coordinates.length).toBeGreaterThan(0);
        expect(topRoute.score).toBeGreaterThan(0);
    }, 15000);
    it('saves and retrieves routes', async () => {
        const saveRes = await request(app)
            .post('/api/routes')
            .set('Authorization', `Bearer ${authToken}`)
            .send({
            activityType: 'running',
            distanceKm: 5.2,
            durationSeconds: 1800,
            score: 91.5,
            routeData: { type: 'LineString', coordinates: [[120.98, 14.59], [120.99, 14.60]] },
        });
        expect(saveRes.status).toBe(201);
        createdRouteId = saveRes.body.route.id;
        const listRes = await request(app)
            .get('/api/routes')
            .set('Authorization', `Bearer ${authToken}`);
        expect(listRes.status).toBe(200);
        expect(listRes.body.routes.length).toBeGreaterThan(0);
        const getRes = await request(app)
            .get(`/api/routes/${createdRouteId}`)
            .set('Authorization', `Bearer ${authToken}`);
        expect(getRes.status).toBe(200);
        expect(getRes.body.route.id).toBe(createdRouteId);
    });
    it('records, retrieves, and deletes an activity', async () => {
        const createRes = await request(app)
            .post('/api/activities')
            .set('Authorization', `Bearer ${authToken}`)
            .send({
            activityType: 'running',
            distanceMeters: 5210,
            durationSeconds: 1820,
            averagePaceSecondsPerKm: 350,
            startedAt: new Date(Date.now() - 1820000).toISOString(),
            completedAt: new Date().toISOString(),
            gpsData: [{ latitude: 14.59, longitude: 120.98 }],
        });
        expect(createRes.status).toBe(201);
        expect(createRes.body.success).toBe(true);
        createdActivityId = createRes.body.activity.id;
        // List activities
        const listRes = await request(app)
            .get('/api/activities')
            .set('Authorization', `Bearer ${authToken}`);
        expect(listRes.status).toBe(200);
        expect(listRes.body.activities.some((a) => a.id === createdActivityId)).toBe(true);
        // Get single activity
        const getRes = await request(app)
            .get(`/api/activities/${createdActivityId}`)
            .set('Authorization', `Bearer ${authToken}`);
        expect(getRes.status).toBe(200);
        expect(getRes.body.activity.id).toBe(createdActivityId);
        expect(getRes.body.activity.distanceKm).toBeCloseTo(5.21, 1);
        // Delete activity
        const delRes = await request(app)
            .delete(`/api/activities/${createdActivityId}`)
            .set('Authorization', `Bearer ${authToken}`);
        expect(delRes.status).toBe(200);
        expect(delRes.body.success).toBe(true);
    });
    it('cleans up test user and associated records', async () => {
        if (createdUserId) {
            await prisma.user.delete({ where: { id: BigInt(createdUserId) } });
        }
    });
});
