function delay(milliseconds) {
  return new Promise((resolveDelay) => setTimeout(resolveDelay, milliseconds));
}

export function getDiscoveryConfiguration() {
  const endpoint = process.env.KARIPA_TUNNEL_DISCOVERY_URL?.trim();
  const token = process.env.KARIPA_TUNNEL_DISCOVERY_TOKEN?.trim();
  if (!endpoint && !token) return null;
  if (!endpoint || !token) {
    throw new Error(
      'Set both KARIPA_TUNNEL_DISCOVERY_URL and KARIPA_TUNNEL_DISCOVERY_TOKEN in backend/.env.',
    );
  }
  const parsedEndpoint = new URL(endpoint);
  if (parsedEndpoint.protocol !== 'https:') {
    throw new Error('KARIPA_TUNNEL_DISCOVERY_URL must use HTTPS.');
  }
  return { endpoint: parsedEndpoint.toString(), token };
}

export async function publishTunnelUrl(configuration, url, method = 'POST') {
  if (!configuration) return;
  const response = await fetch(configuration.endpoint, {
    method,
    headers: {
      Authorization: `Bearer ${configuration.token}`,
      ...(method === 'POST' ? { 'Content-Type': 'application/json' } : {}),
    },
    ...(method === 'POST' ? { body: JSON.stringify({ url }) } : {}),
    signal: AbortSignal.timeout(5000),
  });
  console.info(`DISCOVERY STATUS: ${method} returned HTTP ${response.status}.`);
  if (!response.ok) {
    throw new Error(`Discovery service returned HTTP ${response.status}.`);
  }
}

export async function updateDiscoveryUntilPublished(configuration, url, isCurrent, isShuttingDown) {
  for (let attempt = 0; attempt < 5 && isCurrent() && !isShuttingDown(); attempt += 1) {
    try {
      await publishTunnelUrl(configuration, url);
      console.log('DISCOVERY STATUS: Current tunnel URL published.');
      return;
    } catch (error) {
      console.warn(`DISCOVERY STATUS: Publish attempt ${attempt + 1} failed: ${error.cause?.code ?? error.name}: ${error.message}`);
      if (attempt === 4) {
        console.error(`Could not publish tunnel URL to the discovery service: ${error.message}`);
        return;
      }
      await delay(1000);
    }
  }
}

export async function waitForTunnelHealth(
  url,
  isCurrentTunnel,
  isShuttingDown,
  maxAttempts = 4,
  retryDelayMilliseconds = 1000,
  isRegistered = () => false,
  timeoutMilliseconds = 4000,
) {
  for (let attempt = 0; attempt < maxAttempts && isCurrentTunnel() && !isShuttingDown(); attempt += 1) {
    try {
      const response = await fetch(`${url}/api/health`, {
        signal: AbortSignal.timeout(timeoutMilliseconds),
      });
      if (response.ok) {
        const body = await response.json();
        if (body.success === true) {
          console.log(`TUNNEL STATUS: CONNECTED (${response.status} health check)`);
          return true;
        }
      }
      console.warn(`TUNNEL STATUS: Health attempt ${attempt + 1} failed: HTTP ${response.status}, invalid or unsuccessful health response.`);
    } catch (error) {
      console.warn(`TUNNEL STATUS: Health attempt ${attempt + 1} failed: ${error.cause?.code ?? error.name}: ${error.message}`);
    }
    if (attempt + 1 < maxAttempts && isCurrentTunnel() && !isShuttingDown()) {
      await delay(retryDelayMilliseconds);
    }
  }
  if (isRegistered() && isCurrentTunnel() && !isShuttingDown()) {
    console.warn('TUNNEL STATUS: Cloudflare registered the tunnel, but local health checks failed (possibly cached DNS NXDOMAIN). Publishing the URL after the retry grace period; public reachability is unverified.');
    return true;
  }
  return false;
}

