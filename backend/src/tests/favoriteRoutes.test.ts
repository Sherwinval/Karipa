import express from 'express';
import request from 'supertest';
import jwt from 'jsonwebtoken';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { decryptLocationData, encryptLocationData, isEncryptedLocationData } from '../lib/locationEncryption.js';

const mocks = vi.hoisted(() => ({
  user: vi.fn(), findMany: vi.fn(), findFirst: vi.fn(), findUnique: vi.fn(),
  create: vi.fn(), deleteMany: vi.fn(), update: vi.fn(),
}));
vi.mock('../lib/prisma.js', () => ({ prisma: {
  user: { findUnique: mocks.user },
  route: { findMany: mocks.findMany, findFirst: mocks.findFirst,
    findUnique: mocks.findUnique, create: mocks.create,
    deleteMany: mocks.deleteMany, update: mocks.update },
} }));
import { routeRouter } from '../routes/routes.js';
const app = express(); app.use(express.json()); app.use('/api/routes', routeRouter);
const geometry = { type: 'LineString', coordinates: [[121, 25], [121.01, 25.01]] };
const payload = { activityType: 'running', distanceKm: 7.5, durationSeconds: 2400,
  score: 0, targetDistanceKm: 8, geometry, features: { isLoop: true },
  preferences: { avoidHills: true } };
const row = (routeData: unknown = encryptLocationData(payload)) => ({
  id: 12n, userId: 7n, name: '7.50 km Running Loop', activityType: 'running',
  distance: 7.5, duration: 2400, score: 0, routeData, createdAt: new Date('2026-12-01'), geometryHash: 'hash',
});
let token: string;
beforeEach(() => {
  vi.resetAllMocks();
  vi.stubEnv('JWT_SECRET', 'test-secret');
  vi.stubEnv('LOCATION_DATA_ENCRYPTION_KEY', Buffer.alloc(32, 5).toString('base64'));
  token = jwt.sign({}, process.env.JWT_SECRET!, { subject: '7' });
  mocks.user.mockResolvedValue({ id: 7n, sessionVersion: 0 });
  mocks.findMany.mockResolvedValue([]);
  mocks.findUnique.mockResolvedValue(null);
  mocks.findFirst.mockResolvedValue(null);
  mocks.create.mockImplementation(async ({ data }) => ({ ...row(), ...data }));
});

afterEach(() => vi.unstubAllEnvs());

describe('favorite routes API', () => {
  it('preserves a resolved location name through saving and listing', async () => {
    const name = 'Near Sample Avenue Loop B';
    const saved = await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send({ ...payload, name });
    expect(saved.status).toBe(201);
    expect(saved.body.route.name).toBe(name);
    const data = mocks.create.mock.calls[0][0].data;
    expect(decryptLocationData(data.routeData)).toMatchObject({ name });
    mocks.findMany.mockResolvedValue([{ ...row(data.routeData), name }]);
    const listed = await request(app).get('/api/routes').auth(token, { type: 'bearer' });
    expect(listed.status).toBe(200);
    expect(listed.body.routes[0].name).toBe(name);
  });
  it('validates and encrypts complete geometry and metadata with a default title', async () => {
    const response = await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send(payload);
    expect(response.status).toBe(201);
    const data = mocks.create.mock.calls[0][0].data;
    expect(isEncryptedLocationData(data.routeData)).toBe(true);
    expect(JSON.stringify(data.routeData)).not.toContain('121.01');
    expect(decryptLocationData(data.routeData)).toMatchObject(payload);
    expect(response.body.route).toMatchObject({ name: '7.50 km Running Loop', geometry, score: 0, targetDistanceKm: 8 });
  });
  it.each([{}, { ...payload, geometry: undefined }, { ...payload, geometry: { ...geometry, coordinates: [[181, 25], [121, 25]] } },
    { ...payload, activityType: 'swimming' }, { ...payload, distanceKm: -1 }])('rejects invalid payload %j', async body => {
    expect((await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send(body)).status).toBe(400);
    expect(mocks.create).not.toHaveBeenCalled();
  });
  it('returns an existing geometry without creating a duplicate', async () => {
    mocks.findUnique.mockResolvedValue(row());
    const response = await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send(payload);
    expect(response.status).toBe(200); expect(response.body.route.id).toBe('12');
    expect(mocks.create).not.toHaveBeenCalled();
  });
  it('returns an owned saved ID without duplicating it', async () => {
    mocks.findFirst.mockResolvedValue(row());
    expect((await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send({ ...payload, id: '12' })).status).toBe(200);
    expect(mocks.findFirst).toHaveBeenCalledWith({ where: { id: 12n, userId: 7n } });
    expect(mocks.create).not.toHaveBeenCalled();
  });
  it('handles concurrent duplicate saves through the unique index', async () => {
    mocks.create.mockRejectedValue({ code: 'P2002' });
    mocks.findUnique.mockResolvedValueOnce(null).mockResolvedValueOnce(row());
    expect((await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send(payload)).status).toBe(200);
  });
  it('deduplicates legacy plaintext geometry too', async () => {
    mocks.findMany.mockResolvedValue([row(payload)]);
    expect((await request(app).post('/api/routes').auth(token, { type: 'bearer' }).send(payload)).status).toBe(200);
    expect(mocks.create).not.toHaveBeenCalled();
  });
  it('lists scoped, newest-first decrypted routes and handles empty/plaintext legacy rows', async () => {
    mocks.findMany.mockResolvedValue([row(), row(payload), row({})]);
    const response = await request(app).get('/api/routes').auth(token, { type: 'bearer' });
    expect(response.status).toBe(200);
    expect(mocks.findMany).toHaveBeenCalledWith({ where: { userId: 7n }, orderBy: { createdAt: 'desc' } });
    expect(response.body.routes[0].geometry).toEqual(geometry);
    expect(response.body.routes[1].routeData.geometry).toEqual(geometry);
    expect(response.body.routes[2].routeData).toEqual({});
  });
  it('reads decrypted geometry by ID', async () => {
    mocks.findFirst.mockResolvedValue(row());
    const response = await request(app).get('/api/routes/12').auth(token, { type: 'bearer' });
    expect(response.body.route.geometry).toEqual(geometry);
    expect(mocks.findFirst).toHaveBeenCalledWith({ where: { id: 12n, userId: 7n } });
  });
  it('requires authentication for writes and reads', async () => {
    expect((await request(app).get('/api/routes')).status).toBe(401);
    expect((await request(app).post('/api/routes').send(payload)).status).toBe(401);
    expect((await request(app).delete('/api/routes/12')).status).toBe(401);
  });
  it('never deletes or renames another user’s route', async () => {
    expect((await request(app).delete('/api/routes/12').auth(token, { type: 'bearer' })).status).toBe(404);
    expect((await request(app).patch('/api/routes/12').auth(token, { type: 'bearer' }).send({ name: 'New' })).status).toBe(404);
    expect(mocks.deleteMany).not.toHaveBeenCalled(); expect(mocks.update).not.toHaveBeenCalled();
    expect(mocks.findFirst).toHaveBeenCalledWith({ where: { id: 12n, userId: 7n } });
  });
  it('deletes an owned route with user scoping', async () => {
    mocks.findFirst.mockResolvedValue(row()); mocks.deleteMany.mockResolvedValue({ count: 1 });
    expect((await request(app).delete('/api/routes/12').auth(token, { type: 'bearer' })).status).toBe(200);
    expect(mocks.deleteMany).toHaveBeenCalledWith({ where: { id: 12n, userId: 7n } });
  });
  it('renames an owned route while retaining geometry', async () => {
    mocks.findFirst.mockResolvedValue(row()); mocks.update.mockResolvedValue({ ...row(), name: 'Park loop' });
    const response = await request(app).patch('/api/routes/12').auth(token, { type: 'bearer' }).send({ name: ' Park loop ' });
    expect(response.status).toBe(200); expect(response.body.route.name).toBe('Park loop');
    expect(response.body.route.geometry).toEqual(geometry);
  });
});

