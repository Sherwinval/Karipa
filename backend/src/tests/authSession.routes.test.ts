import express from 'express';
import jwt from 'jsonwebtoken';
import request from 'supertest';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const user = vi.hoisted(() => ({ findUnique: vi.fn(), upsert: vi.fn(), updateMany: vi.fn() }));
vi.mock('../lib/prisma.js', () => ({ prisma: { user } }));

import { requireAuth, type AuthenticatedRequest } from '../middleware/auth.js';
import { authRouter } from '../routes/auth.js';

const app = express();
app.use('/api/auth', authRouter);
app.get('/protected', requireAuth, (req: AuthenticatedRequest, res) => {
  res.json({ id: req.userId?.toString() });
});

const secret = 'session-tests-secret';
const day = 86400;
const account = {
  id: 27n, email: 'runner@example.com', name: 'Runner', sessionVersion: 0, isVerified: true,
};

function token(expiresIn = day, sessionVersion = 0, signingKey = secret) {
  return jwt.sign({ email: account.email, name: account.name, sessionVersion }, signingKey, {
    subject: '9', expiresIn,
  });
}

function refresh(bearer: string) {
  return request(app).post('/api/auth/refresh').auth(bearer, { type: 'bearer' });
}

function protectedRoute(bearer: string) {
  return request(app).get('/protected').auth(bearer, { type: 'bearer' });
}

beforeEach(() => {
  vi.resetAllMocks();
  vi.stubEnv('NODE_ENV', 'development');
  vi.stubEnv('JWT_SECRET', secret);
  vi.stubEnv('JWT_EXPIRES_IN', undefined);
  user.findUnique.mockImplementation(async ({ where }) =>
    where.email === account.email ? account : null);
});

afterEach(() => vi.unstubAllEnvs());

describe('session refresh', () => {
  it.each([day, -6 * day])('renews an eligible token expiring in %s seconds', async expiresIn => {
    const response = await refresh(token(expiresIn));
    expect(response.status).toBe(200);
    expect(response.headers['cache-control']).toBe('no-store');
    const renewed = jwt.verify(response.body.token, secret) as jwt.JwtPayload;
    expect(renewed).toMatchObject({
      sub: '27', sessionVersion: 0, email: account.email, name: account.name,
    });
    expect(renewed.exp! - renewed.iat!).toBe(30 * day);
    expect((await protectedRoute(response.body.token)).status).toBe(200);
  });

  it('rejects tokens outside the grace window and tokens signed by another secret', async () => {
    expect((await refresh(token(-7 * day))).status).toBe(401);
    expect((await refresh(token(day, 0, 'different-secret'))).status).toBe(401);
    expect((await protectedRoute(token(-day))).status).toBe(401);
    expect(user.findUnique).not.toHaveBeenCalled();
  });

  it('rejects refresh after a password reset on the matching account', async () => {
    const response = await refresh(token(-day, 1));
    expect(response.status).toBe(401);
    expect(response.body.code).toBe('SESSION_REVOKED');
    expect(user.upsert).not.toHaveBeenCalled();
  });
});

describe('authentication across local databases', () => {
  it('resolves the signed email when the subject belongs to a different account', async () => {
    user.findUnique.mockResolvedValueOnce({
      ...account, id: 9n, email: 'someone-else@example.com', sessionVersion: 3,
    });
    const response = await protectedRoute(token());
    expect(response.status).toBe(200);
    expect(response.body.id).toBe('27');
    expect(user.upsert).not.toHaveBeenCalled();
  });

  it('provisions a verified account by email with the incoming session version', async () => {
    user.findUnique.mockResolvedValue(null);
    user.upsert.mockResolvedValue({ ...account, sessionVersion: 2 });
    const response = await protectedRoute(token(day, 2));
    expect(response.status).toBe(200);
    expect(response.body.id).toBe('27');
    expect(user.upsert).toHaveBeenCalledWith(expect.objectContaining({
      where: { email: account.email },
      create: expect.objectContaining({
        email: account.email, name: account.name, isVerified: true, sessionVersion: 2,
      }),
    }));
  });

  it('never provisions missing users in production', async () => {
    vi.stubEnv('NODE_ENV', 'production');
    user.findUnique.mockResolvedValue(null);
    const response = await protectedRoute(token());
    expect(response.status).toBe(401);
    expect(response.body.code).toBeUndefined();
    expect(user.upsert).not.toHaveBeenCalled();
  });

  it('verifies an existing local account without replacing its password', async () => {
    user.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ ...account, isVerified: false })
      .mockResolvedValueOnce(account);
    const response = await protectedRoute(token());
    expect(response.status).toBe(200);
    expect(user.updateMany).toHaveBeenCalledWith({
      where: { id: account.id, sessionVersion: 0, isVerified: false },
      data: { name: account.name, isVerified: true, otp: null, otpExpiresAt: null },
    });
  });
});
