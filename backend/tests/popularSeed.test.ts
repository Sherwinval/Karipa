import { expect, it, vi } from 'vitest';
import { cleanPopularRoutes } from '../prisma/seedPopularRoutes.js';
const mocks = vi.hoisted(() => ({
    activity: { deleteMany: vi.fn() }, user: { deleteMany: vi.fn() }, popularCorridorSegment: { deleteMany: vi.fn() }, $executeRaw: vi.fn(),
}));
vi.mock('../src/lib/prisma.js', () => ({ prisma: { $transaction: async (fn: (tx: typeof mocks) => unknown) => fn(mocks) } }));
it('cleanup scopes every delete to owned fixtures and preserves non-fixture relations', async () => {
    await cleanPopularRoutes();
    const { where } = mocks.activity.deleteMany.mock.calls[0][0];
    expect(where.user.email.in).toHaveLength(8);
    expect(where.user.email.in.every((s: string) => s.endsWith('@karipa.mock'))).toBe(true);
    expect(where.idempotencyKey.in).toHaveLength(41);
    expect(where.idempotencyKey.in.every((s: string) => s.startsWith('mock_popular_'))).toBe(true);
    expect(mocks.user.deleteMany).toHaveBeenCalledWith({ where: { ...where.user, activities: { none: {} }, routes: { none: {} } } });
    expect(mocks.popularCorridorSegment.deleteMany).toHaveBeenCalledWith({ where: { isSeededDemo: true } });
});
