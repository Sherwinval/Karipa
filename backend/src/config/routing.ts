import { RoutingServiceError } from '../services/routingErrors.js';

export type RoutingProvider = 'ors' | 'valhalla' | 'osrm';

// Read lazily: dotenv is initialized by the server after module imports.
export function getRoutingConfig() {
  const orsApiKey = process.env.ORS_API_KEY?.trim();
  const requested = process.env.ROUTING_PROVIDER?.trim().toLowerCase();
  if (requested && requested !== 'ors' && requested !== 'valhalla' && requested !== 'osrm') {
    throw new RoutingServiceError('ROUTING_PROVIDER must be ors or valhalla or osrm.', 503, 'INVALID_CONFIGURATION');
  }
  return {
    provider: (requested || (orsApiKey ? 'ors' : 'valhalla')) as RoutingProvider,
    osrmFootBaseUrl: process.env.OSRM_FOOT_BASE_URL?.trim(),
    osrmBicycleBaseUrl: process.env.OSRM_BICYCLE_BASE_URL?.trim(),
    osrmFootProfile: process.env.OSRM_FOOT_PROFILE?.trim() || 'foot',
    osrmBicycleProfile: process.env.OSRM_BICYCLE_PROFILE?.trim() || 'bicycle',
    orsApiKey,
    orsBaseUrl: (process.env.ORS_BASE_URL?.trim() || 'https://api.heigit.org/openrouteservice').replace(/\/+$/, ''),
    valhallaBaseUrl: process.env.VALHALLA_BASE_URL?.trim(),
  };
}
