import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { callValhalla } from '../services/valhallaService.js';
import type { RoutePreferences, StartLocation } from '../services/routingService.js';

beforeEach(() => vi.stubEnv('VALHALLA_BASE_URL', 'http://valhalla-transport.test'));
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); });
function routeValhalla(activity: string, _target: number, preferences: RoutePreferences, start: StartLocation) {
  return callValhalla(activity, [[start.latitude, start.longitude], [start.latitude + 0.01, start.longitude],
    [start.latitude, start.longitude]], preferences, 3800);
}

it.each(['walking', 'jogging', 'running', 'cycling'])('always avoids highways and restricts snapping for %s', async activity => {
  const fetchMock = vi.fn(async (_input: unknown, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    const costing = activity === 'cycling' ? 'bicycle' : 'pedestrian';
    expect(body.costing).toBe(costing);
    expect(body.costing_options[costing]).toMatchObject({
      use_highways: 0, use_tolls: 0, destination_only_penalty: 2800, alley_factor: 0.4, use_living_streets: 0.4,
    });
    expect(body.directions_type).toBe('maneuvers');
    expect(body.locations).toHaveLength(3);
    expect(body.locations[1].type).toBe('through');
    for (const location of body.locations) {
      expect(location).toMatchObject({ radius: 45, search_cutoff: 45,
        search_filter: { max_road_class: 'trunk', exclude_toll: true, exclude_ramp: true } });
    }
    return mockRouteResponse(5, 14.5995, 120.9842);
  });
  vi.stubGlobal('fetch', fetchMock);
  await routeValhalla(activity, 5, { avoidMajorRoads: false }, { latitude: 14.5995, longitude: 120.9842 });
  expect(fetchMock).toHaveBeenCalledTimes(1);
});

it.each(['walking', 'jogging', 'running', 'cycling'])('rejects every unsafe Valhalla road attribute for %s', async activity => {
  for (const metadata of [{ toll: true }, { highway: true }, { road_class: 'motorway' },
    { road_class: 'motorway_link' }, { road_class: 0 }, { use: 'ramp' },
    { street_names: ['Metro Manila Skyway'] }, { street_names: ['SLEX'] }, { has_toll: true }]) {
    vi.stubGlobal('fetch', vi.fn(async () => {
      const payload = await mockRouteResponse(5, 14.5995, 120.9842).json();
      payload.trip.legs.push({ maneuvers: [{ street_names: ['Local Road'] }, metadata] });
      return new Response(JSON.stringify(payload));
    }));
    await expect(routeValhalla(activity, 5, { avoidMajorRoads: false }, { latitude: 14.5995, longitude: 120.9842 }))
      .rejects.toMatchObject({ providerStatus: 'UNSAFE_ROAD', provider: 'valhalla' });
  }
});

it('rejects a waypoint snapped to a forbidden road', async () => {
  vi.stubGlobal('fetch', vi.fn(async () => {
    const payload = await mockRouteResponse(5, 14.5995, 120.9842).json();
    payload.trip.locations = [{ road_class: 'motorway_link' }];
    return new Response(JSON.stringify(payload));
  }));
  await expect(routeValhalla('cycling', 5, { avoidMajorRoads: false }, { latitude: 14.5995, longitude: 120.9842 }))
    .rejects.toMatchObject({ providerStatus: 'UNSAFE_ROAD' });
});

it.each([undefined, []])('rejects missing Valhalla safety maneuvers: %j', async maneuvers => {
  vi.stubGlobal('fetch', vi.fn(async () => {
    const payload = await mockRouteResponse(5, 14.5995, 120.9842).json();
    payload.trip.legs[0].maneuvers = maneuvers;
    return new Response(JSON.stringify(payload));
  }));
  await expect(routeValhalla('running', 5, { avoidMajorRoads: false }, { latitude: 14.5995, longitude: 120.9842 }))
    .rejects.toMatchObject({ providerStatus: 'INVALID_SAFETY_METADATA' });
});

it('rejects route geometry that conflicts with the authoritative Valhalla distance', async () => {
  process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
  vi.stubGlobal('fetch', vi.fn(async (_input: string | URL | Request, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    return mockRouteResponse(1, body.locations[0].lat, body.locations[0].lon).json().then((payload) =>
      new Response(JSON.stringify({
        ...payload,
        trip: {
          ...payload.trip,
          summary: { length: 10, time: 900 },
          legs: [{ ...payload.trip.legs[0], summary: { length: 10, time: 900 } }],
        },
      }), { status: 200 })
    );
  }));

  await expect(routeValhalla(
    'walking',
    5,
    {},
    { latitude: 14.5995, longitude: 120.9842 },
  )).rejects.toMatchObject({
    name: 'RoutingServiceError',
    providerStatus: 'DISTANCE_GEOMETRY_MISMATCH',
  });
});

it('rejects fabricated route geometry that is materially inconsistent with Valhalla summary values', async () => {
  process.env.VALHALLA_BASE_URL = 'http://localhost:8002';
  vi.stubGlobal('fetch', vi.fn(async (_input: string | URL | Request, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    const startLat = body.locations[0].lat;
    const startLon = body.locations[0].lon;
    const shortShape = encodePolyline([
      [startLat, startLon],
      [startLat + 0.002, startLon],
      [startLat + 0.003, startLon + 0.002],
      [startLat, startLon + 0.002],
      [startLat, startLon],
    ]);

    return new Response(JSON.stringify({
      trip: {
        legs: [{ shape: shortShape, summary: { length: 5, time: 900 }, maneuvers: [{ highway: false, toll: false }] }],
        summary: { length: 5, time: 900 },
      },
    }), { status: 200 });
  }));

  await expect(routeValhalla(
    'walking',
    5,
    {},
    { latitude: 14.5995, longitude: 120.9842 },
  )).rejects.toMatchObject({
    name: 'RoutingServiceError',
    providerStatus: 'DISTANCE_GEOMETRY_MISMATCH',
  });
});

function encodePolyline(points: [number, number][]): string {
  let previousLat = 0;
  let previousLon = 0;
  let encoded = '';
  for (const [lat, lon] of points) {
    const scaledLat = Math.round(lat * 1e6);
    const scaledLon = Math.round(lon * 1e6);
    for (const delta of [scaledLat - previousLat, scaledLon - previousLon]) {
      let value = delta < 0 ? ~(delta << 1) : delta << 1;
      while (value >= 0x20) {
        encoded += String.fromCharCode((0x20 | (value & 0x1f)) + 63);
        value >>= 5;
      }
      encoded += String.fromCharCode(value + 63);
    }
    previousLat = scaledLat;
    previousLon = scaledLon;
  }
  return encoded;
}

function mockRouteResponse(distanceKm: number, lat: number, lon: number): Response {
  const sideKm = distanceKm / 4;
  const latOffset = sideKm / 111.32;
  const lonOffset = sideKm / (111.32 * Math.cos(lat * Math.PI / 180));
  const shape = encodePolyline([
    [lat, lon],
    [lat + latOffset, lon],
    [lat + latOffset, lon + lonOffset],
    [lat, lon + lonOffset],
    [lat, lon],
  ]);
  return new Response(JSON.stringify({
    trip: {
      legs: [{ shape, summary: { length: distanceKm, time: 900 }, maneuvers: [{ highway: false, toll: false }] }],
      summary: { length: distanceKm, time: 900 },
    },
  }), { status: 200 });
}


it.each(['malformed', 'disconnected', 'wrong-start', 'bad-duration'])('rejects invalid Valhalla %s responses', async scenario => {
  vi.stubGlobal('fetch', vi.fn(async () => {
    const payload = await mockRouteResponse(5, 14.5995, 120.9842).json();
    if (scenario === 'malformed') payload.trip.legs[0].shape = '?';
    if (scenario === 'disconnected') payload.trip.legs.push({ shape: encodePolyline([[15, 121], [15.01, 121]]) });
    if (scenario === 'wrong-start') payload.trip.legs[0].shape = (await mockRouteResponse(5, 14.6995, 120.9842).json()).trip.legs[0].shape;
    if (scenario === 'bad-duration') payload.trip.summary.time = -1;
    return new Response(JSON.stringify(payload));
  }));
  await expect(routeValhalla('walking', 5, {}, { latitude: 14.5995, longitude: 120.9842 })).rejects.toThrow();
});

it('uses bicycle preference controls only for cycling', async () => {
  const fetchMock = vi.fn(async (_input: unknown, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    expect(body.costing).toBe('bicycle');
    expect(body.costing_options.bicycle).toMatchObject({ use_highways: 0, use_tolls: 0, use_hills: 0.2, use_roads: 0.2 });
    return mockRouteResponse(5, 14.5995, 120.9842);
  });
  vi.stubGlobal('fetch', fetchMock);
  await routeValhalla('cycling', 5, { avoidHills: true, avoidMajorRoads: true,
    preferSidewalks: true, preferCyclingInfrastructure: true }, { latitude: 14.5995, longitude: 120.9842 });
  expect(fetchMock).toHaveBeenCalledTimes(1);
});

it.each(['walking', 'cycling'])('checks shape-indexed gates and access for %s', async activity => {
  const start = { latitude: 14.5995, longitude: 120.9842 };
  const gate = { gate: true, begin_shape_index: 3, end_shape_index: 4 };
  const outbound = { destination_only: true, begin_shape_index: 0, end_shape_index: 1 };
  const middle = { private_access: true, begin_shape_index: 2, end_shape_index: 3 };
  const useManeuvers = (maneuvers: object[]) => vi.stubGlobal('fetch', vi.fn(async () => {
    const payload = await mockRouteResponse(5, start.latitude, start.longitude).json();
    payload.trip.legs[0].maneuvers = maneuvers;
    return new Response(JSON.stringify(payload));
  }));
  useManeuvers([outbound, gate]);
  await expect(routeValhalla(activity, 5, {}, start)).resolves.toMatchObject({
    access: { startsInHome: true, externalKm: 0 },
  });
  for (const maneuvers of [[middle], [gate], [outbound, middle], [{ ...outbound, access: 'no' }]]) {
    useManeuvers(maneuvers);
    await expect(routeValhalla(activity, 5, {}, start)).rejects.toMatchObject({ providerStatus: 'UNSAFE_ROAD' });
  }
});
