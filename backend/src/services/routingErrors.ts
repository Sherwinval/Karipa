export class RoutingServiceError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly providerStatus?: string,
    readonly provider: 'ors' | 'valhalla' | 'osrm' = 'valhalla',
  ) {
    super(message);
    this.name = 'RoutingServiceError';
  }
}
