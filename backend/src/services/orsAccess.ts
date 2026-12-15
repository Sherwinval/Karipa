import { rejectAccess, type AccessInterval } from './routeAccess.js';
import { RoutingServiceError } from './routingErrors.js';

export function readOrsAccess(properties: unknown, lastIndex: number): AccessInterval[] {
  const extra = (properties as { extras?: { roadaccessrestrictions?: { values?: unknown; summary?: unknown } } })
    ?.extras?.roadaccessrestrictions;
  if (extra === undefined) return [];
  const invalid = () => new RoutingServiceError('OpenRouteService returned invalid access intervals.',
    502, 'INVALID_SAFETY_METADATA', 'ors');
  if (!Array.isArray(extra?.values)) throw invalid();

  let reportedBits = 0;
  const intervals: AccessInterval[] = [];
  for (const row of extra.values) {
    if (!Array.isArray(row) || row.length !== 3 || !row.every(Number.isSafeInteger)) throw invalid();
    const [from, to, code] = row as [number, number, number];
    if (from < 0 || to <= from || to > lastIndex || code < 0 || code > 127) throw invalid();
    reportedBits |= code;
    // Private and destination access can describe home roads. No access,
    // customer-only, delivery and permit restrictions do not establish home access.
    if ((code & ~(4 | 16 | 32)) !== 0) rejectAccess('ors');
    if ((code & (4 | 16)) !== 0) intervals.push({ from, to, kind: 'restricted' });
  }
  if (Array.isArray(extra.summary) && extra.summary.some(row =>
    Number.isSafeInteger(row?.value) && (row.value & ~(reportedBits | 32)) !== 0)) throw invalid();
  return intervals;
}
