import type { NextFunction, Request, Response } from 'express';
import { Prisma } from '@prisma/client';
import { prisma } from '../lib/prisma.js';
import { readSession, type SessionUser } from '../lib/sessionToken.js';

export type AuthenticatedRequest = Request & { userId?: bigint; sessionUser?: SessionUser };

const selectUser = { id: true, email: true, name: true, sessionVersion: true, isVerified: true } as const;

async function resolveUser(claims: ReturnType<typeof readSession>) {
  const { id, email, name, sessionVersion } = claims;
  const development = process.env.NODE_ENV !== 'production';
  let user = await prisma.user.findUnique({ where: { id }, select: selectUser });
  if (email && user?.email !== email) {
    if (!development) return null;
    user = await prisma.user.findUnique({ where: { email }, select: selectUser });
  }
  if (!user && development && email && name) {
    try {
      user = await prisma.user.upsert({
        where: { email },
        // A synced account starts without a usable password on this database.
        create: { email, name, sessionVersion, isVerified: true, passwordHash: '!' },
        update: {},
        select: selectUser,
      });
    } catch (error) {
      if (!(error instanceof Prisma.PrismaClientKnownRequestError) || error.code !== 'P2002') throw error;
      user = await prisma.user.findUnique({ where: { email }, select: selectUser });
    }
  }
  if (user?.isVerified === false && user.sessionVersion === sessionVersion && development && email && name) {
    // Scope the update to the same version so a concurrent reset stays authoritative.
    await prisma.user.updateMany({
      where: { id: user.id, sessionVersion, isVerified: false },
      data: { name, isVerified: true, otp: null, otpExpiresAt: null },
    });
    user = await prisma.user.findUnique({ where: { email }, select: selectUser });
  }
  return user;
}

function authenticate(refresh: boolean) {
  return async (req: AuthenticatedRequest, res: Response, next: NextFunction) => {
    const header = req.header('authorization');
    const token = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
    const invalid = { success: false, message: 'Invalid or expired token' };
    if (!token) {
      res.status(401).json({ success: false, message: 'Authentication required' });
      return;
    }

    let claims: ReturnType<typeof readSession>;
    try {
      claims = readSession(token, refresh);
    } catch {
      res.status(401).json(invalid);
      return;
    }

    try {
      const user = await resolveUser(claims);
      if (user && claims.sessionVersion !== user.sessionVersion) {
        res.status(401).json({ success: false, code: 'SESSION_REVOKED', message: 'Session revoked' });
        return;
      }
      if (!user || user.isVerified === false) {
        res.status(401).json(invalid);
        return;
      }
      req.userId = user.id;
      req.sessionUser = user;
      next();
    } catch {
      res.status(503).json({ success: false, message: 'Sign-in service is temporarily unavailable. Please try again.' });
    }
  };
}

export const requireAuth = authenticate(false);
export const requireRefreshAuth = authenticate(true);
