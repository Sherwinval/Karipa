import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { createLocationRouteNamer } from '../services/routeLocationNaming.js';
import type { CandidateRoute } from '../services/routingService.js';

function route(id = 'a', name = 'Loop route'): CandidateRoute & { rank: number; isTopRecommendation: boolean } {
  return { id, name, rank: 1, isTopRecommendation: true, activityType: 'running', provider: 'ors',
    distanceKm: 5, distanceMeters: 5000, durationSeconds: 1800,
    geometry: { type: 'LineString', coordinates: [[121.148, 14.082], [121.15, 14.083],
      [121.15 + id.charCodeAt(0) / 10000, 14.085], [121.148, 14.082]] },
    features: { isLoop: true, isClosedLoop: true, distanceDeltaKm: 0, roadTypes: [] } };
}
function feature(properties: Record<string, unknown>) {
  return { type: 'Feature', geometry: { type: 'Point', coordinates: [121.148, 14.082] },
    properties: { distance: 0.067, ...properties } };
}
function response(features = [feature({ name: 'Sample Avenue', layer: 'street' })]) {
  return new Response(JSON.stringify({ type: 'FeatureCollection', features }));
}
let fetchMock: ReturnType<typeof vi.fn>;
beforeEach(() => {
  vi.stubEnv('ORS_API_KEY', 'test-ors-key');
  vi.stubEnv('ORS_BASE_URL', 'https://api.heigit.org/openrouteservice');
  fetchMock = vi.fn(async () => response());
  vi.stubGlobal('fetch', fetchMock);
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); vi.useRealTimers(); });

describe('verified route location naming', () => {
  it('changes only names, leaves input untouched, and disambiguates paths independently of ranking order', async () => {
    const nameRoutes = createLocationRouteNamer();
    const originals = [route('b'), { ...route('a'), rank: 2, isTopRecommendation: false }];
    const snapshot = structuredClone(originals);
    const named = await nameRoutes(originals);
    expect(named.map(r => r.name).sort()).toEqual(['Near Sample Avenue Loop A', 'Near Sample Avenue Loop B']);
    expect(named.map(({ name, ...r }) => r)).toEqual(originals.map(({ name, ...r }) => r));
    expect(originals).toEqual(snapshot);
    const reversed = await nameRoutes([...originals].reverse());
    expect(reversed.map(r => [r.id, r.name])).toEqual(named.map(r => [r.id, r.name]).reverse());
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('prefers provider-supplied area hierarchy and preserves meaningful custom titles', async () => {
    fetchMock.mockResolvedValue(response([feature({ layer: 'street', name: 'Sample Avenue', neighbourhood: 'Barangay 7' })]));
    const custom = route('b', 'My Morning Loop');
    const named = await createLocationRouteNamer()([route(), custom]);
    expect(named[0].name).toBe('Barangay 7 Loop');
    expect(named[1]).toBe(custom);
  });

  it('qualifies a nearby administrative point instead of claiming containment', async () => {
    fetchMock.mockResolvedValue(response([feature({ layer: 'locality', name: 'Sample Town' })]));
    expect((await createLocationRouteNamer()([route()]))[0].name).toBe('Near Sample Town Loop');
  });

  it('never derives a barangay from a venue, and uses only a nearby street', async () => {
    fetchMock.mockResolvedValue(response([
      feature({ layer: 'venue', name: 'Poblacion 5 Barangay Hall', distance: 0.018 }),
      feature({ layer: 'street', name: 'Sample Avenue' }),
    ]));
    expect((await createLocationRouteNamer()([route()]))[0].name).toBe('Near Sample Avenue Loop');
  });

  it('uses an address street without including a house number', async () => {
    fetchMock.mockResolvedValue(response([feature({ layer: 'address', name: '123 Sample Avenue', street: 'Sample Avenue' })]));
    expect((await createLocationRouteNamer()([route()]))[0].name).toBe('Near Sample Avenue Loop');
  });

  it('computes proximity from GeoJSON when distance is absent', async () => {
    fetchMock.mockResolvedValue(response([feature({ layer: 'street', name: 'Sample Avenue', distance: undefined })]));
    expect((await createLocationRouteNamer()([route()]))[0].name).toBe('Near Sample Avenue Loop');
  });

  it.each([
    [feature({ layer: 'venue', name: 'Shop' })],
    [feature({ layer: 'street', name: 'Distant Road', distance: 0.4 })],
    [feature({ layer: 'street', name: '<unsafe>' })],
    [feature({ layer: 'street', name: 'Hidden\u202EText' })],
    [feature({ layer: 'street', name: 'x'.repeat(100) })],
    [feature({ layer: 'street', name: 'Invalid distance', distance: -1 })],
  ])('retains the honest fallback for unsuitable provider labels %j', async badFeature => {
    fetchMock.mockResolvedValue(response([badFeature]));
    const original = route();
    expect((await createLocationRouteNamer()([original]))[0]).toBe(original);
  });

  it('keeps confirmed shape, including out-and-back, without changing measured features', async () => {
    const original = { ...route('a', 'Exact-distance out-and-back'), features: { ...route().features, isLoop: false, isClosedLoop: false } };
    const named = await createLocationRouteNamer()([original]);
    expect(named[0].name).toBe('Near Sample Avenue Out-and-back');
    expect(named[0].features).toBe(original.features);
  });

  it('uses the existing public provider and authorization header, not query credentials', async () => {
    await createLocationRouteNamer()([route()]);
    const [url, options] = fetchMock.mock.calls[0] as unknown as [URL, RequestInit];
    expect(url.origin + url.pathname).toBe('https://api.heigit.org/pelias/v1/reverse');
    expect(url.searchParams.get('point.lon')).toBe('121.148');
    expect(url.searchParams.get('point.lat')).toBe('14.082');
    expect(url.searchParams.get('layers')).toContain('street');
    expect(String(url)).not.toContain('test-ors-key');
    expect(options.headers).toMatchObject({ Authorization: 'test-ors-key' });
  });

  it('supports the original public ORS host', async () => {
    vi.stubEnv('ORS_BASE_URL', 'https://api.openrouteservice.org');
    await createLocationRouteNamer()([route()]);
    expect(String(fetchMock.mock.calls[0][0])).toContain('https://api.openrouteservice.org/geocode/reverse?');
  });

  it.each(['http://ors.test', 'https://self-hosted.example/ors', 'https://api.heigit.org.evil.example', 'invalid'])('skips unsupported host %s', async base => {
    vi.stubEnv('ORS_BASE_URL', base);
    const original = route();
    expect((await createLocationRouteNamer()([original]))[0]).toBe(original);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('does not call the provider for custom names or absent credentials', async () => {
    await createLocationRouteNamer()([route('a', 'My Morning Route')]);
    vi.stubEnv('ORS_API_KEY', '');
    await createLocationRouteNamer()([route()]);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('deduplicates concurrent requests and refreshes successful labels after a day', async () => {
    vi.useFakeTimers();
    const nameRoutes = createLocationRouteNamer();
    await Promise.all([nameRoutes([route()]), nameRoutes([route('b')])]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(24 * 60 * 60 * 1000 + 1);
    await nameRoutes([route()]);
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it.each(['http', 'network', 'malformed'])('fails softly and caches %s failures briefly', async failure => {
    vi.useFakeTimers();
    if (failure === 'http') fetchMock.mockResolvedValue(new Response('', { status: 403 }));
    if (failure === 'network') fetchMock.mockRejectedValue(new Error('Unavailable'));
    if (failure === 'malformed') fetchMock.mockResolvedValue(new Response('not json'));
    const nameRoutes = createLocationRouteNamer();
    const original = route();
    expect((await nameRoutes([original]))[0]).toBe(original);
    await nameRoutes([original]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(60_001);
    fetchMock.mockImplementation(async () => response());
    expect((await nameRoutes([original]))[0].name).toBe('Near Sample Avenue Loop');
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it('bounds the entire lookup even when a provider ignores abort', async () => {
    vi.useFakeTimers();
    fetchMock.mockImplementation(() => new Promise(() => {}));
    const original = route();
    const pending = createLocationRouteNamer()([original]);
    await vi.advanceTimersByTimeAsync(1801);
    expect((await pending)[0]).toBe(original);
    const options = fetchMock.mock.calls[0][1] as RequestInit;
    expect(options.signal?.aborted).toBe(true);
  });
});
