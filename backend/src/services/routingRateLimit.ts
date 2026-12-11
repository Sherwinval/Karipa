import { RoutingServiceError } from './routingErrors.js';
import type { RoutingProvider } from '../config/routing.js';

const cooldowns = new Map<string, number>();

export function checkRoutingRateLimit(provider: RoutingProvider, identity: string): void {
  const key = `${provider}:${identity}`;
  const until = cooldowns.get(key);
  if (until && until > Date.now()) {
    throw new RoutingServiceError('The routing provider is busy. Please try again shortly.', 429, 'RATE_LIMITED', provider);
  }
  cooldowns.delete(key);
}

export function recordRoutingRateLimit(provider: RoutingProvider, identity: string, retryAfter: string | null): void {
  const seconds = retryAfter === null || retryAfter.trim() === '' ? NaN : Number(retryAfter);
  const delay = Number.isFinite(seconds) ? seconds * 1000 : Date.parse(retryAfter ?? '') - Date.now();
  const cooldownMs = Number.isFinite(delay) ? Math.max(1000, delay) : 60000;
  // Bounded memory, even when a deployment changes keys or provider URLs.
  const key = `${provider}:${identity}`;
  if (!cooldowns.has(key) && cooldowns.size >= 32) cooldowns.delete(cooldowns.keys().next().value!);
  cooldowns.set(key, Math.max(cooldowns.get(key) ?? 0, Date.now() + cooldownMs));
  console.warn(JSON.stringify({ event: 'routing_rate_limit', provider, cooldownMs }));
}
