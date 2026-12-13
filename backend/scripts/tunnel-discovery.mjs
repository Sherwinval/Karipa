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

export async function publishTunnelUrl(configuration, url) {
  if (!configuration) return;
  const response = await fetch(configuration.endpoint, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${configuration.token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ url }),
    signal: AbortSignal.timeout(5000),
  });
  console.info(`DISCOVERY STATUS: POST returned HTTP ${response.status}.`);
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
      await delay(Math.min(1000 * 2 ** attempt, 5000));
    }
  }
}

export async function waitForTunnelHealth(
  url,
  isCurrentTunnel,
  isShuttingDown,
  maxAttempts = 4,
  retryDelayMilliseconds = 1000,
  timeoutMilliseconds = 4000,
) {
  const target = new URL(url).protocol === 'https:' ? 'Public' : 'Local';
  for (let attempt = 0; attempt < maxAttempts && isCurrentTunnel() && !isShuttingDown(); attempt += 1) {
    try {
      const response = await fetch(`${url}/api/health`, {
        signal: AbortSignal.timeout(timeoutMilliseconds),
        redirect: 'error',
      });
      if (response.status === 200) {
        const body = await response.json();
        if (body?.status === 'ok' && body.service === 'karipa-backend') {
          console.log(`TUNNEL STATUS: ${target} API ready (${response.status} health check).`);
          return true;
        }
      }
      console.warn(`TUNNEL STATUS: ${target} health attempt ${attempt + 1} failed: HTTP ${response.status} without the Karipa health signature.`);
    } catch (error) {
      console.warn(`TUNNEL STATUS: ${target} health attempt ${attempt + 1} failed: ${error.cause?.code ?? error.name}: ${error.message}`);
    }
    if (attempt + 1 < maxAttempts && isCurrentTunnel() && !isShuttingDown()) {
      await delay(Math.min(retryDelayMilliseconds * 2 ** attempt, 3000));
    }
  }
  return false;
}

