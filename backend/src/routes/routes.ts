import { createHash } from 'node:crypto';
import type { Route } from '@prisma/client';
import { withinDeadline } from '../services/deadline.js';
import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { decryptLocationData, encryptLocationData } from '../lib/locationEncryption.js';
import { requireAuth, type AuthenticatedRequest } from '../middleware/auth.js';
import {
  generateCandidateRoutes,
  getMaximumDistanceDeviationKm,
  RoutingServiceError,
  type RoutePreferences,
} from '../services/routingService.js';
import { rankCandidateRoutes } from '../services/routeRankingService.js';
import { assignLocationRouteNames } from '../services/routeLocationNaming.js';
import {
  interpretRoutePreferences,
  isGroqEnabled,
  type RoutePreferenceInterpretation,
} from '../services/groqService.js';

import { popularRoutes } from './popularRoutes.js';
import { generateViaCorridor } from '../services/corridorRouting.js';

export const routeRouter = Router();
routeRouter.use(popularRoutes);

const generateSchema = z.object({
  corridorId: z.string().min(1).max(700).optional(),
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
  notes: z.string().trim().max(500).optional(),
  startLocation: z.object({
    latitude: z.number().min(-90).max(90),
    longitude: z.number().min(-180).max(180),
  }),
}).refine(
  (input) => input.activity !== undefined || input.activityType !== undefined,
  { message: 'Activity is required', path: ['activity'] },
);

// Generate and rank routes (can be accessed by authenticated user or guest)
routeRouter.post('/generate', async (req, res) => {
  const startedAt = Date.now();
  let stageStartedAt = startedAt;
  const logStage = (stage: string) => {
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

  const { targetDistanceKm, preferences, startLocation } = parsed.data;
  const additionalNotes = parsed.data.additionalNotes ?? parsed.data.notes;
  const activity = parsed.data.activity ?? parsed.data.activityType;
  if (!activity) {
    res.status(400).json({ success: false, message: 'Select an activity type' });
    return;
  }

  try {
    const effectivePreferences: RoutePreferences = { ...preferences };
    const unsupportedPreferences: string[] = [];
    let notesInterpreted = false;
    let parsedPreferences: RoutePreferenceInterpretation['constraints'] | undefined;
    if (additionalNotes && isGroqEnabled()) {
      try {
        const interpretation = await withinDeadline(interpretRoutePreferences(additionalNotes), 1500);
        const interpretedPreferences = interpretation.constraints;
        parsedPreferences = interpretedPreferences;
        for (const key of [
          'avoidMajorRoads',
          'preferSidewalks',
          'preferLoop',
          'preferCyclingInfrastructure',
          'avoidHills',
        ] as const) {
          if (effectivePreferences[key] === undefined && interpretedPreferences[key] !== null) {
            effectivePreferences[key] = interpretedPreferences[key];
          }
        }
        unsupportedPreferences.push(...interpretation.unsupportedPreferences);
        notesInterpreted = true;
      } catch (error) {
        const errorCode = typeof error === 'object' && error !== null && 'code' in error
          ? String(error.code)
          : 'PREFERENCE_INTERPRETATION_FAILED';
        console.warn(`Groq route preference interpretation unavailable (${errorCode}); using structured preferences only`);
      }
    }
    if (activity !== 'cycling' && effectivePreferences.avoidMajorRoads) {
      unsupportedPreferences.push(
        'Avoiding major roads cannot currently be verified for pedestrian routes.',
      );
    }
    if (activity !== 'cycling' && effectivePreferences.preferCyclingInfrastructure) {
      unsupportedPreferences.push(
        'Cycling infrastructure preference applies only to cycling routes.',
      );
    }

    logStage('preference_parsing');

    // Routing providers are the authority for geometry, access, and distance.
    const guided = parsed.data.corridorId ? await generateViaCorridor(parsed.data.corridorId, activity,
      targetDistanceKm, effectivePreferences, startLocation, startedAt + 9000) : undefined;
    const candidates = guided?.candidates ?? await generateCandidateRoutes(
      activity,
      targetDistanceKm,
      effectivePreferences,
      startLocation,
      { deadlineAt: startedAt + 12000 },
    );
    logStage('candidate_generation');

    const maximumDistanceDeviationKm = guided?.tolerance ?? getMaximumDistanceDeviationKm(targetDistanceKm);
    const rankedRoutes = await rankCandidateRoutes(
      activity,
      targetDistanceKm,
      effectivePreferences,
      candidates,
      undefined,
      guided ? undefined : additionalNotes,
      { userPreferences: preferences, parsedPreferences, deadlineAt: guided ? startedAt + 11700 : undefined },
    );

    logStage('ranking');
    if (rankedRoutes.length === 0) {
      const suggestions = ['Try a nearby distance or disable the loop preference.'];
      res.status(guided ? 422 : 404).json({
        success: false,
        message:
          guided?.corridorNotice ?? 'No routable geometry is available near this starting point. Try a nearby starting location.',
        suggestions,
        ...(guided && { corridorNotice: guided.corridorNotice, suggestedMinDistanceKm: guided.suggestedMinDistanceKm }),
        preferencesNotInterpreted: Boolean(additionalNotes) && !notesInterpreted,
        unsupportedPreferences,
      });
      return;
    }
    const naming = assignLocationRouteNames(rankedRoutes);
    const namedRoutes = guided ? await withinDeadline(naming, Math.max(1, startedAt + 11900 - Date.now())).catch(() => rankedRoutes) : await naming;
    logStage('location_naming');
    res.json({
      success: true,
      routes: namedRoutes,
      meta: {
        corridorNotice: guided?.corridorNotice,
        suggestedMinDistanceKm: guided?.suggestedMinDistanceKm,
        totalGenerated: candidates.length,
        activity,
        targetDistanceKm,
        maximumDistanceDeviationKm,
        fallbackDistanceDeviationKm: getMaximumDistanceDeviationKm(targetDistanceKm, true),
        closeCandidateAvailable: rankedRoutes.some((route) => route.absoluteDistanceDeviationKm <= maximumDistanceDeviationKm),
        fallbackNotes: [...new Set(rankedRoutes.flatMap(route =>
          [route.fallbackNote, route.generationNote].filter((note): note is string => Boolean(note))))],
        distanceInsight: rankedRoutes[0].distanceInsight,
        comparisonInsight: rankedRoutes[0].comparisonInsight,
        overallInsight: rankedRoutes[0].overallInsight,
        rankedIds: rankedRoutes.map(route => route.id),
        limitedDiversity: rankedRoutes.length < 3,
        rankingSource: rankedRoutes[0].rankingSource,
        providers: [...new Set(rankedRoutes.map((route) => route.provider ?? 'ors'))],
        notesInterpreted,
        unsupportedPreferences,
        startLocation,
      },
    });
  } catch (error: unknown) {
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

// Saved routes use kilometres, seconds, and GeoJSON [longitude, latitude].
const geometrySchema = z.object({
  type: z.literal('LineString'),
  coordinates: z.array(z.tuple([
    z.number().finite().min(-180).max(180),
    z.number().finite().min(-90).max(90),
  ])).min(2).max(100000),
});
const saveSchema = z.object({
  id: z.union([z.string(), z.number()]).optional(),
  name: z.string().trim().min(1).max(120).optional(),
  activityType: z.enum(['walking', 'jogging', 'running', 'cycling']),
  distanceKm: z.number().finite().positive().max(99999999).optional(),
  distance: z.number().finite().positive().max(99999999).optional(),
  durationSeconds: z.number().int().nonnegative().max(2147483647).optional(),
  duration: z.number().int().nonnegative().max(2147483647).optional(),
  score: z.number().finite().min(0).max(100).nullable().optional(),
  targetDistanceKm: z.number().finite().positive().optional(),
  targetDistance: z.number().finite().positive().optional(),
  geometry: geometrySchema.optional(),
  routeData: z.union([z.object({ geometry: geometrySchema }).passthrough(),
    geometrySchema.transform(geometry => ({ geometry }))]).optional(),
  routeJson: z.object({ geometry: geometrySchema }).passthrough().optional(),
  features: z.record(z.unknown()).optional(),
  preferences: z.record(z.unknown()).optional(),
  isLoop: z.boolean().optional(),
}).passthrough().refine(v => v.distanceKm !== undefined || v.distance !== undefined,
  { message: 'Distance in kilometres is required', path: ['distanceKm'] })
  .refine(v => v.geometry || v.routeData || v.routeJson,
    { message: 'LineString geometry is required', path: ['geometry'] });

function serializeRoute(route: Route) {
  const decrypted = decryptLocationData(route.routeData);
  const data = decrypted && typeof decrypted === 'object' && !Array.isArray(decrypted)
    ? decrypted as Record<string, unknown> : {};
  return {
    ...data,
    geometry: data.geometry ?? (data.type === 'LineString' ? data : undefined),
    id: route.id.toString(), userId: route.userId?.toString(),
    name: route.name ?? data.name ?? `${Number(route.distance).toFixed(2)} km ${route.activityType} Route`,
    activityType: route.activityType, distanceKm: Number(route.distance),
    durationSeconds: route.duration, score: route.score === null ? null : Number(route.score),
    routeData: decrypted, createdAt: route.createdAt.toISOString(),
  };
}

routeRouter.post('/', requireAuth, async (req: AuthenticatedRequest, res) => {
  const parsed = saveSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ success: false, message: 'Invalid saved route', errors: parsed.error.flatten() });
    return;
  }
  try {
    const input = parsed.data;
    if (input.id !== undefined && /^\d+$/.test(String(input.id))) {
      const saved = await prisma.route.findFirst({ where: { id: BigInt(input.id), userId: req.userId! } });
      if (saved) {
        res.status(200).json({ success: true, route: serializeRoute(saved) });
        return;
      }
    }
    const payload = { ...input.routeJson, ...input.routeData, ...input };
    const geometry = input.geometry ?? input.routeData?.geometry ?? input.routeJson!.geometry;
    const geometryHash = createHash('sha256').update(JSON.stringify(geometry.coordinates)).digest('hex');
    const distance = input.distanceKm ?? input.distance!;
    const activityTitle = input.activityType[0].toUpperCase() + input.activityType.slice(1);
    const name = input.name ?? `${distance.toFixed(2)} km ${activityTitle} ${input.isLoop || input.features?.isLoop ? 'Loop' : 'Route'}`;
    const routeData = { ...payload, geometry, name, distanceKm: distance,
      durationSeconds: input.durationSeconds ?? input.duration,
      targetDistanceKm: input.targetDistanceKm ?? input.targetDistance };
    // Match pre-migration rows too, whose hash has not been populated yet.
    const legacy = await prisma.route.findMany({ where: { userId: req.userId!, geometryHash: null } });
    const existing = legacy.find(row => {
      const data = decryptLocationData(row.routeData) as { geometry?: unknown } | null;
      const savedGeometry = data && 'type' in data && data.type === 'LineString' ? data : data?.geometry;
      return JSON.stringify((savedGeometry as { coordinates?: unknown } | undefined)?.coordinates) === JSON.stringify(geometry.coordinates);
    });
    if (existing) {
      res.status(200).json({ success: true, route: serializeRoute(existing) });
      return;
    }
    const where = { userId_geometryHash: { userId: req.userId!, geometryHash } };
    const previous = await prisma.route.findUnique({ where });
    if (previous) {
      res.status(200).json({ success: true, route: serializeRoute(previous) });
      return;
    }
    try {
      const route = await prisma.route.create({ data: {
        userId: req.userId!, geometryHash, name, activityType: input.activityType,
        distance, duration: input.durationSeconds ?? input.duration ?? null,
        score: input.score ?? null, routeData: encryptLocationData(routeData),
      } });
      res.status(201).json({ success: true, route: serializeRoute(route) });
    } catch (error) {
      // Another request may have saved the same geometry after our lookup.
      if (typeof error === 'object' && error !== null && 'code' in error && error.code === 'P2002') {
        const existing = await prisma.route.findUnique({ where });
        if (existing) {
          res.status(200).json({ success: true, route: serializeRoute(existing) });
          return;
        }
      }
      throw error;
    }
  } catch (error) {
    console.error('Route save error:', error);
    res.status(500).json({ success: false, message: 'Failed to save route' });
  }
});

routeRouter.get('/', requireAuth, async (req: AuthenticatedRequest, res) => {
  try {
    const routes = await prisma.route.findMany({ where: { userId: req.userId! }, orderBy: { createdAt: 'desc' } });
    res.json({ success: true, routes: routes.map(serializeRoute) });
  } catch {
    res.status(500).json({ success: false, message: 'Failed to load routes' });
  }
});

routeRouter.all('/:id', requireAuth, async (req: AuthenticatedRequest, res) => {
  const id = String(req.params.id);
  if (!/^\d+$/.test(id)) {
    res.status(400).json({ success: false, message: 'Invalid route id' });
    return;
  }
  try {
    const where = { id: BigInt(id), userId: req.userId! };
    const route = await prisma.route.findFirst({ where });
    if (!route) {
      res.status(404).json({ success: false, message: 'Route not found' });
      return;
    }
    if (req.method === 'DELETE') {
      await prisma.route.deleteMany({ where });
      res.json({ success: true });
    } else if (req.method === 'PATCH') {
      const parsed = z.object({ name: z.string().trim().min(1).max(120) }).safeParse(req.body);
      if (!parsed.success) {
        res.status(400).json({ success: false, message: 'A name of 1-120 characters is required' });
        return;
      }
      const updated = await prisma.route.update({ where: { id: route.id }, data: parsed.data });
      res.json({ success: true, route: serializeRoute(updated) });
    } else if (req.method === 'GET') {
      res.json({ success: true, route: serializeRoute(route) });
    } else res.sendStatus(405);
  } catch {
    res.status(500).json({ success: false, message: 'Saved route operation failed' });
  }
});
