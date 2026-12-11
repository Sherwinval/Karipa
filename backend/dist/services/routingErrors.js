export class RoutingServiceError extends Error {
    statusCode;
    providerStatus;
    provider;
    constructor(message, statusCode, providerStatus, provider = 'valhalla') {
        super(message);
        this.statusCode = statusCode;
        this.providerStatus = providerStatus;
        this.provider = provider;
        this.name = 'RoutingServiceError';
    }
}
