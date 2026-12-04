import { z } from 'zod';
import { GroqServiceError } from './groqClient.js';
export const routePreferenceInterpretationSchema = {
    type: 'object',
    properties: {
        constraints: {
            type: 'object',
            properties: {
                avoidMajorRoads: { type: ['boolean', 'null'] },
                preferSidewalks: { type: ['boolean', 'null'] },
                preferLoop: { type: ['boolean', 'null'] },
                preferCyclingInfrastructure: { type: ['boolean', 'null'] },
                avoidHills: { type: ['boolean', 'null'] },
            },
            required: [
                'avoidMajorRoads',
                'preferSidewalks',
                'preferLoop',
                'preferCyclingInfrastructure',
                'avoidHills',
            ],
            additionalProperties: false,
        },
        unsupportedPreferences: {
            type: 'array',
            items: { type: 'string' },
        },
    },
    required: ['constraints', 'unsupportedPreferences'],
    additionalProperties: false,
};
export const routeCandidateEvaluationSchema = {
    type: 'object',
    properties: {
        rankedIds: { type: 'array', items: { type: 'string' } },
        routeReasons: {
            type: 'array',
            items: {
                type: 'object',
                properties: {
                    routeId: { type: 'string' },
                    reason: { type: 'string' },
                },
                required: ['routeId', 'reason'],
                additionalProperties: false,
            },
        },
        overallInsight: { type: 'string' },
    },
    required: ['rankedIds', 'routeReasons', 'overallInsight'],
    additionalProperties: false,
};
export const candidateAdjustmentSchema = {
    type: 'object',
    properties: {
        additionalScales: {
            type: 'array',
            items: { type: 'number', enum: [0.5, 0.75, 0.9, 1.1, 1.25, 1.5] },
        },
        explanation: { type: 'string' },
        suggestions: { type: 'array', items: { type: 'string' } },
    },
    required: ['additionalScales', 'explanation', 'suggestions'],
    additionalProperties: false,
};
export const routeRecommendationResultValidator = z.object({
    summary: z.string().min(1),
    reasoning: z.string().min(1),
    routePreferences: z.object({
        suggestedDistanceKm: z.number().positive(),
        activityType: z.enum(['walking', 'jogging', 'running', 'cycling']),
        preferredTerrain: z.string().min(1),
        suggestedPaceMinPerKm: z.number().positive().nullable(),
        avoidHills: z.boolean(),
        preferScenic: z.boolean(),
        preferShade: z.boolean(),
        preferLoop: z.boolean(),
    }),
    fitnessInsight: z.string().min(1),
    warnings: z.array(z.string()),
    tips: z.array(z.string()),
});
export const fitnessInsightsResultValidator = z.object({
    summary: z.string().min(1),
    weeklyStats: z.object({
        totalDistanceKm: z.number().nonnegative(),
        totalActivities: z.number().int().nonnegative(),
        averagePaceMinPerKm: z.number().positive().nullable(),
        totalCalories: z.number().nonnegative().nullable(),
    }),
    trends: z.string().min(1),
    strengths: z.array(z.string()),
    areasToImprove: z.array(z.string()),
    nextGoalSuggestion: z.string().min(1),
    warnings: z.array(z.string()),
});
export const routePreferenceInterpretationValidator = z.object({
    constraints: z.object({
        avoidMajorRoads: z.boolean().nullable(),
        preferSidewalks: z.boolean().nullable(),
        preferLoop: z.boolean().nullable(),
        preferCyclingInfrastructure: z.boolean().nullable(),
        avoidHills: z.boolean().nullable(),
    }),
    unsupportedPreferences: z.array(z.string().min(1).max(100)).max(8),
});
export const routeCandidateEvaluationValidator = z.object({
    rankedIds: z.array(z.string().min(1)).min(1).max(8),
    routeReasons: z.array(z.object({
        routeId: z.string().min(1),
        reason: z.string().trim().min(1).max(240),
    }).strict()).min(1).max(8),
    overallInsight: z.string().trim().min(1).max(500),
}).strict();
export const candidateAdjustmentValidator = z.object({
    additionalScales: z.array(z.number().refine((scale) => [0.5, 0.75, 0.9, 1.1, 1.25, 1.5].includes(scale))).max(2),
    explanation: z.string().min(1).max(500),
    suggestions: z.array(z.string().min(1).max(200)).max(4),
}).superRefine((value, context) => {
    if (new Set(value.additionalScales).size !== value.additionalScales.length) {
        context.addIssue({
            code: z.ZodIssueCode.custom,
            message: 'Candidate scales must be unique',
            path: ['additionalScales'],
        });
    }
});
export const unavailableDistanceSchema = {
    type: 'object',
    properties: {
        explanation: { type: 'string' },
        suggestions: { type: 'array', items: { type: 'string' } },
    },
    required: ['explanation', 'suggestions'],
    additionalProperties: false,
};
export const unavailableDistanceValidator = z.object({
    explanation: z.string().min(1).max(500),
    suggestions: z.array(z.string().min(1).max(200)).max(4),
});
export const routeRecommendationJsonSchema = {
    type: 'object',
    properties: {
        summary: { type: 'string' },
        reasoning: { type: 'string' },
        routePreferences: {
            type: 'object',
            properties: {
                suggestedDistanceKm: { type: 'number' },
                activityType: { type: 'string', enum: ['walking', 'jogging', 'running', 'cycling'] },
                preferredTerrain: { type: 'string' },
                suggestedPaceMinPerKm: { type: ['number', 'null'] },
                avoidHills: { type: 'boolean' },
                preferScenic: { type: 'boolean' },
                preferShade: { type: 'boolean' },
                preferLoop: { type: 'boolean' },
            },
            required: [
                'suggestedDistanceKm',
                'activityType',
                'preferredTerrain',
                'suggestedPaceMinPerKm',
                'avoidHills',
                'preferScenic',
                'preferShade',
                'preferLoop',
            ],
            additionalProperties: false,
        },
        fitnessInsight: { type: 'string' },
        warnings: { type: 'array', items: { type: 'string' } },
        tips: { type: 'array', items: { type: 'string' } },
    },
    required: ['summary', 'reasoning', 'routePreferences', 'fitnessInsight', 'warnings', 'tips'],
    additionalProperties: false,
};
export const fitnessInsightsJsonSchema = {
    type: 'object',
    properties: {
        summary: { type: 'string' },
        weeklyStats: {
            type: 'object',
            properties: {
                totalDistanceKm: { type: 'number' },
                totalActivities: { type: 'integer' },
                averagePaceMinPerKm: { type: ['number', 'null'] },
                totalCalories: { type: ['number', 'null'] },
            },
            required: ['totalDistanceKm', 'totalActivities', 'averagePaceMinPerKm', 'totalCalories'],
            additionalProperties: false,
        },
        trends: { type: 'string' },
        strengths: { type: 'array', items: { type: 'string' } },
        areasToImprove: { type: 'array', items: { type: 'string' } },
        nextGoalSuggestion: { type: 'string' },
        warnings: { type: 'array', items: { type: 'string' } },
    },
    required: [
        'summary',
        'weeklyStats',
        'trends',
        'strengths',
        'areasToImprove',
        'nextGoalSuggestion',
        'warnings',
    ],
    additionalProperties: false,
};
export function parseModelResponse(text, validator) {
    let value;
    try {
        value = JSON.parse(text);
    }
    catch {
        throw new GroqServiceError('Groq returned invalid JSON', 'INVALID_RESPONSE', 502);
    }
    const result = validator.safeParse(value);
    if (!result.success) {
        throw new GroqServiceError('Groq returned data that does not match the expected response format', 'INVALID_RESPONSE', 502);
    }
    return result.data;
}
