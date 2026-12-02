import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { checkHealth, getFitnessInsights, getGroqUsageMetrics, getRouteRecommendation, GroqServiceError, isGroqEnabled, suggestCandidateAdjustments, } from '../services/groqService.js';
function respond(value) {
    return new Response(JSON.stringify({
        choices: [{ message: { content: JSON.stringify(value) } }],
    }));
}
beforeEach(() => {
    vi.stubEnv('GROQ_API_KEY', 'test-key');
    vi.stubEnv('GROQ_ENABLED', 'true');
});
afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
    vi.useRealTimers();
});
describe('Groq public service compatibility', () => {
    it('keeps recommendation contracts and sanitizes notes and terrain', async () => {
        const recommendation = {
            summary: 'An easy activity', reasoning: 'Limited history',
            routePreferences: {
                suggestedDistanceKm: 3, activityType: 'walking', preferredTerrain: 'flat',
                suggestedPaceMinPerKm: null, avoidHills: true, preferScenic: false,
                preferShade: false, preferLoop: true,
            },
            fitnessInsight: 'Start gradually', warnings: [], tips: [],
        };
        const fetchMock = vi.fn(async (_url, init) => {
            const body = JSON.parse(String(init?.body));
            expect(body.response_format.json_schema.name).toBe('route_recommendation');
            expect(body.temperature).toBe(0.7);
            expect(body.max_tokens).toBe(2048);
            expect(body.messages[0].content).toContain('NEVER invent');
            expect(body.messages[1].content).toContain('Additional notes from user: easy');
            expect(body.messages[1].content).toContain('Preferred terrain: flat');
            expect(body.messages[1].content).toContain('no previous activity history');
            return respond(recommendation);
        });
        vi.stubGlobal('fetch', fetchMock);
        const request = {
            activityType: 'walking',
            additionalNotes: ' <easy>\0 ',
            routePreferences: { preferredTerrain: '<flat>' },
        };
        expect(await getRouteRecommendation(request, [])).toEqual(recommendation);
        expect(request.additionalNotes).toBe('easy');
        expect(request.routePreferences.preferredTerrain).toBe('flat');
    });
    it('computes weekly measurements from dated records, overriding model totals', async () => {
        vi.useFakeTimers();
        vi.setSystemTime(new Date('2026-12-02T12:00:00Z'));
        vi.stubGlobal('fetch', vi.fn(async () => respond({
            summary: 'Recent activity',
            weeklyStats: { totalDistanceKm: 999, totalActivities: 999, averagePaceMinPerKm: 1, totalCalories: 999 },
            trends: 'Limited history', strengths: [], areasToImprove: [],
            nextGoalSuggestion: 'Keep going gradually', warnings: [],
        })));
        const activity = (date, distanceKm, pace, calories) => ({
            activityType: 'walking', distanceKm, durationSeconds: 1200,
            averagePaceMinPerKm: pace, averageSpeedKmh: null, calories, date,
        });
        const result = await getFitnessInsights([
            activity('2026-11-26', 2, 10, 100),
            activity('2026-12-02', 4, 8, null),
            activity('2026-11-25', 20, 1, 500),
            activity('2026-12-03', 30, 1, 500),
        ]);
        expect(result.weeklyStats).toEqual({
            totalDistanceKm: 6, totalActivities: 2, averagePaceMinPerKm: 8.67, totalCalories: null,
        });
        expect((await getFitnessInsights([])).weeklyStats).toEqual({
            totalDistanceKm: 0, totalActivities: 0, averagePaceMinPerKm: null, totalCalories: null,
        });
    });
    it.each([[0.5, 0.5], [0.7], [0.5, 0.9, 1.1]])('rejects invalid adjustment scales %j', async (...scales) => {
        vi.stubGlobal('fetch', vi.fn(async () => respond({
            additionalScales: scales, explanation: 'Try alternatives', suggestions: [],
        })));
        await expect(suggestCandidateAdjustments('cycling', 10, 0.5, [8, 12]))
            .rejects.toMatchObject({ code: 'INVALID_RESPONSE', statusCode: 502 });
    });
    it('accepts the bounded adjustment contract', async () => {
        const adjustment = { additionalScales: [0.9, 1.1], explanation: 'Try alternatives', suggestions: [] };
        vi.stubGlobal('fetch', vi.fn(async () => respond(adjustment)));
        expect(await suggestCandidateAdjustments('cycling', 10, 0.5, [8, 12])).toEqual(adjustment);
    });
    it('preserves the public error class and rejects malformed response JSON', async () => {
        vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({
            choices: [{ message: { content: 'not json' } }],
        }))));
        await expect(getRouteRecommendation({ activityType: 'walking' }, []))
            .rejects.toBeInstanceOf(GroqServiceError);
    });
    it('reports disabled health without fetching and retains metrics', async () => {
        vi.stubEnv('GROQ_ENABLED', 'false');
        const fetchMock = vi.fn();
        vi.stubGlobal('fetch', fetchMock);
        const before = getGroqUsageMetrics();
        expect(isGroqEnabled()).toBe(false);
        expect(await checkHealth()).toMatchObject({ ok: false, error: 'Groq assistance is disabled' });
        expect(fetchMock).not.toHaveBeenCalled();
        const after = getGroqUsageMetrics();
        expect(after.operations).toBe(before.operations + 1);
        expect(after.failedRequests).toBe(before.failedRequests + 1);
        expect(after.requests).toBe(before.requests);
    });
});
