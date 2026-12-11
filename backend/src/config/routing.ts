export type RoutingProvider = 'ors' | 'valhalla';

// Read lazily: dotenv is initialized by the server after module imports.
export function getRoutingConfig() {
  return {
    provider: 'ors' as RoutingProvider,
    orsApiKey: process.env.ORS_API_KEY?.trim(),
    orsBaseUrl: (process.env.ORS_BASE_URL?.trim() || 'https://api.openrouteservice.org').replace(/\/+$/, ''),
    valhallaBaseUrl: process.env.VALHALLA_BASE_URL?.trim(),
  };
}

export function validateRoutingConfig(): void {
  const config = getRoutingConfig();
  if (!config.orsApiKey) throw new Error('ORS_API_KEY is required for primary routing');
  for (const [key, value] of Object.entries({ ORS_BASE_URL: config.orsBaseUrl,
    VALHALLA_BASE_URL: config.valhallaBaseUrl })) {
    if (!value) continue;
    const url = new URL(value);
    if (!['http:', 'https:'].includes(url.protocol)) throw new Error(`${key} must use HTTP or HTTPS`);
  }
}
