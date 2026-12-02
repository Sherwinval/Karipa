import jwt from 'jsonwebtoken';
import { prisma } from '../lib/prisma.js';
export async function requireAuth(req, res, next) {
    const header = req.header('authorization');
    const token = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
    if (!token || !process.env.JWT_SECRET) {
        res.status(401).json({ success: false, message: 'Authentication required' });
        return;
    }
    let sessionVersion;
    try {
        const payload = jwt.verify(token, process.env.JWT_SECRET);
        if (typeof payload !== 'object' || payload === null || typeof payload.sub !== 'string') {
            throw new Error('Invalid token subject');
        }
        req.userId = BigInt(payload.sub);
        sessionVersion = payload.sessionVersion ?? 0;
    }
    catch {
        res.status(401).json({ success: false, message: 'Invalid or expired token' });
        return;
    }
    try {
        const user = await prisma.user.findUnique({ where: { id: req.userId }, select: { sessionVersion: true } });
        if (!user || sessionVersion !== user.sessionVersion) {
            res.status(401).json({ success: false, message: 'Invalid or expired token' });
            return;
        }
        next();
    }
    catch {
        res.status(503).json({ success: false, message: 'Sign-in service is temporarily unavailable. Please try again.' });
    }
}
