import { withinDeadline } from '../services/deadline.js';
import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { decryptLocationData, encryptLocationData } from '../lib/locationEncryption.js';
import { requireAuth } from '../middleware/auth.js';
import { generateCandidateRoutes, getMaximumDistanceDeviationKm, validateAndDeduplicateCandidateRoutes, RoutingServiceError, } from '../services/routingService.js';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
import { interpretRoutePreferences, isGroqEnabled, } from '../services/groqService.js';
export const routeRouter = Router();
const generateSchema = z.object({
    activity: z.enum(['walking', 'jogging', 'running', 'cycling']).optional(),
    activityType: z.enum(['walking', 'jogging', 'running', 'cycling']).optional(),
    targetDistanceKm: z.number().finite().positive(),
    preferences: z.object({
        avoidMajorRoads: z.boolean().optional(),
        preferSidewalks: z.boolean().optional(),
        preferLoop: z.boolean().optional(),
        preferCyclingInfrastructure: z.boolean().optional(),
        avoidHills: z.boolean().optional(),
    }).default({}),
    additionalNotes: z.string().trim().max(500).optional(),
    startLocation: z.object({
        latitude: z.number().min(-90).max(90),
        longitude: z.number().min(-180).max(180),
    }),
}).refine((input) => input.activity !== undefined || input.activityType !== undefined, { message: 'Activity is required', path: ['activity'] });
// Generate and rank routes (can be accessed by authenticated user or guest)
routeRouter.post('/generate', async (req, res) => {
    const startedAt = Date.now();
    let stageStartedAt = startedAt;
    const logStage = (stage) => {
        const now = Date.now();
        console.info(JSON.stringify({ event: 'route_generation', stage, durationMs: now - stageStartedAt, totalMs: now - startedAt }));
        stageStartedAt = now;
    };
    const parsed = generateSchema.safeParse(req.body);
    if (!parsed.success) {
        res.status(400).json({
            success: false,
            message: 'Invalid route generation parameters',
            errors: parsed.error.flatten(),
        });
        return;
    }
    const { targetDistanceKm, preferences, startLocation, additionalNotes } = parsed.data;
    const activity = parsed.data.activity ?? parsed.data.activityType;
    if (!activity) {
        res.status(400).json({ success: false, message: 'Select an activity type' });
        return;
    }
    try {
        const effectivePreferences = { ...preferences };
        const unsupportedPreferences = [];
        let notesInterpreted = false;
        if (additionalNotes && isGroqEnabled()) {
            try {
                const interpretation = await withinDeadline(interpretRoutePreferences(additionalNotes), 1500);
                const interpretedPreferences = interpretation.constraints;
                for (const key of [
                    'avoidMajorRoads',
                    'preferSidewalks',
                    'preferLoop',
                    'preferCyclingInfrastructure',
                    'avoidHills',
                ]) {
                    if (effectivePreferences[key] === undefined && interpretedPreferences[key] !== null) {
                        effectivePreferences[key] = interpretedPreferences[key];
                    }
                }
                unsupportedPreferences.push(...interpretation.unsupportedPreferences);
                notesInterpreted = true;
            }
            catch (error) {
                const errorCode = typeof error === 'object' && error !== null && 'code' in error
                    ? String(error.code)
                    : 'PREFERENCE_INTERPRETATION_FAILED';
                console.warn(`Groq route preference interpretation unavailable (${errorCode}); using structured preferences only`);
            }
        }
        if (activity !== 'cycling' && effectivePreferences.avoidMajorRoads) {
            unsupportedPreferences.push('Avoiding major roads cannot currently be verified for pedestrian routes.');
        }
        if (activity !== 'cycling' && effectivePreferences.preferCyclingInfrastructure) {
            unsupportedPreferences.push('Cycling infrastructure preference applies only to cycling routes.');
        }
        logStage('preference_parsing');
        // Routing providers are the authority for geometry, access, and distance.
        const candidates = await generateCandidateRoutes(activity, targetDistanceKm, effectivePreferences, startLocation, { deadlineAt: startedAt + 12000 });
        logStage('candidate_generation');
        const maximumDistanceDeviationKm = getMaximumDistanceDeviationKm(targetDistanceKm);
        const validCandidates = validateAndDeduplicateCandidateRoutes(candidates, targetDistanceKm);
        logStage('validation');
        const rankedRoutes = await rankCandidateRoutes(activity, targetDistanceKm, effectivePreferences, validCandidates);
        logStage('ranking');
        if (rankedRoutes.length === 0) {
            const suggestions = ['Try a nearby distance or disable the loop preference.'];
            res.status(404).json({
                success: false,
                message: 'No routable geometry is available near this starting point. Try a nearby starting location.',
                suggestions,
                preferencesNotInterpreted: Boolean(additionalNotes) && !notesInterpreted,
                unsupportedPreferences,
            });
            return;
        }
        res.json({
            success: true,
            routes: rankedRoutes,
            meta: {
                totalGenerated: candidates.length,
                activity,
                targetDistanceKm,
                maximumDistanceDeviationKm,
                fallbackDistanceDeviationKm: getMaximumDistanceDeviationKm(targetDistanceKm, true),
                closeCandidateAvailable: rankedRoutes.some((route) => route.absoluteDistanceDeviationKm <= maximumDistanceDeviationKm),
                fallbackNotes: [...new Set(rankedRoutes.flatMap((route) => route.generationNote ? [route.generationNote] : []))],
                distanceInsight: rankedRoutes[0].distanceInsight,
                limitedDiversity: rankedRoutes.length < 3,
                rankingSource: rankedRoutes[0].rankingSource,
                providers: [...new Set(rankedRoutes.map((route) => route.provider ?? 'valhalla'))],
                notesInterpreted,
                unsupportedPreferences,
                startLocation,
            },
        });
    }
    catch (error) {
        logStage('failed');
        if (error instanceof RoutingServiceError) {
            console.error(`Route generation failed (${error.providerStatus ?? error.statusCode})`);
            res.status(error.statusCode).json({
                success: false,
                message: error.message,
                code: error.providerStatus,
                retryable: error.statusCode === 429 || error.statusCode >= 500,
                provider: error.provider,
            });
            return;
        }
        console.error('Route generation failed:', error);
        res.status(500).json({
            success: false,
            message: 'Route generation failed unexpectedly. Please retry.',
        });
    }
});
for (const endpoint of ['/evaluate', '/recommend']) {
    routeRouter.post(endpoint, (_req, res) => {
        res.status(410).json({
            success: false,
            message: 'Client-supplied route geometry is no longer accepted. Use POST /api/routes/generate to route and rank candidates through the configured provider.',
            code: 'VALHALLA_GENERATION_REQUIRED',
        });
    });
}
// Save a selected route to user's saved routes
routeRouter.post('/', requireAuth, async (req, res) => {
    try {
        const { activityType, distanceKm, durationSeconds, score } = req.body;
        const route = await prisma.route.create({
            data: {
                userId: req.userId,
                activityType: activityType || 'running',
                distance: Number(distanceKm || 0),
                duration: durationSeconds ? Math.round(Number(durationSeconds)) : null,
                score: score ? Number(score) : null,
                routeData: encryptLocationData({}),
            },
        });
        res.status(201).json({
            success: true,
            route: {
                id: route.id.toString(),
                userId: route.userId?.toString(),
                activityType: route.activityType,
                distanceKm: Number(route.distance),
                durationSeconds: route.duration,
                score: route.score ? Number(route.score) : null,
                routeData: decryptLocationData(route.routeData),
                createdAt: route.createdAt.toISOString(),
            },
        });
    }
    catch (error) {
        console.error('Route save error:', error);
        res.status(500).json({ success: false, message: 'Failed to save route' });
    }
});
// Get user's saved routes
routeRouter.get('/', requireAuth, async (req, res) => {
    try {
        const routes = await prisma.route.findMany({
            where: { userId: req.userId },
            orderBy: { createdAt: 'desc' },
        });
        res.json({
            success: true,
            routes: routes.map((r) => ({
                id: r.id.toString(),
                userId: r.userId?.toString(),
                activityType: r.activityType,
                distanceKm: Number(r.distance),
                durationSeconds: r.duration,
                score: r.score ? Number(r.score) : null,
                routeData: decryptLocationData(r.routeData),
                createdAt: r.createdAt.toISOString(),
            })),
        });
    }
    catch (error) {
        console.error('Saved routes load error:', error);
        res.status(500).json({ success: false, message: 'Failed to load routes' });
    }
});
// Get specific route by id
routeRouter.get('/:id', requireAuth, async (req, res) => {
    const rawId = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    if (!/^\d+$/.test(String(rawId))) {
        res.status(400).json({ success: false, message: 'Invalid route id' });
        return;
    }
    try {
        const routeId = BigInt(String(rawId));
        const route = await prisma.route.findFirst({
            where: { id: routeId, userId: req.userId },
        });
        if (!route) {
            res.status(404).json({ success: false, message: 'Route not found' });
            return;
        }
        res.json({
            success: true,
            route: {
                id: route.id.toString(),
                userId: route.userId?.toString(),
                activityType: route.activityType,
                distanceKm: Number(route.distance),
                durationSeconds: route.duration,
                score: route.score ? Number(route.score) : null,
                routeData: decryptLocationData(route.routeData),
                createdAt: route.createdAt.toISOString(),
            },
        });
    }
    catch (error) {
        console.error('Saved route load error:', error);
        res.status(500).json({ success: false, message: 'Failed to load route' });
    }
});
