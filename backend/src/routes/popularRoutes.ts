import { Router } from 'express';
import { z } from 'zod';
import { findPopularCorridors } from '../services/popularCorridorQuery.js';
import { corridorActivityTypes } from '../services/popularCorridorPrivacy.js';
export const popularRoutes = Router();
const number = z.string().trim().min(1).transform(Number).pipe(z.number().finite());
const query = z.object({
    activityType: z.enum(['all', ...corridorActivityTypes]).default('all'),
    limit: number.pipe(z.number().int().min(1).max(100)).default('15'),
    radiusKm: number.pipe(z.number().positive().max(25)).default('5'),
    lat: number.pipe(z.number().min(-90).max(90)).optional(),
    lng: number.pipe(z.number().min(-180).max(180)).optional(),
    bbox: z.string().transform(s => s.split(',')).pipe(z.tuple([number, number, number, number])).refine(([w, s, e, n]) => w >= -180 && e <= 180 && s >= -90 && n <= 90 && w < e && s < n).optional(),
}).refine(p => p.bbox || (p.lat !== undefined && p.lng !== undefined));
popularRoutes.get('/popular', async (req, res) => {
    const parsed = query.safeParse(req.query);
    if (!parsed.success) {
        res.status(400).json({ message: 'Invalid corridor search area or filter' });
        return;
    }
    const { activityType, limit, bbox, lat, lng, radiusKm } = parsed.data;
    try {
        res.set('Cache-Control', 'no-store').json(await findPopularCorridors(activityType, limit, bbox ? { bbox } : { lat: lat!, lng: lng!, radiusKm }));
    }
    catch {
        res.status(503).json({ message: 'Community corridors are temporarily unavailable' });
    }
});
