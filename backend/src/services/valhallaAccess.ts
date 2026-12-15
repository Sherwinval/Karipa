import { rejectAccess, type AccessInterval } from './routeAccess.js';

const restricted = /^(private|destination(?:[_ -]only)?|gate|gated|restricted)$/i;
const forbidden = /^(no|customers|permit|delivery|forbidden)$/i;
const softFlags = ['private', 'is_private', 'private_access', 'has_private_access', 'destination_only',
  'dest_only', 'is_destination_only', 'gate', 'gated', 'has_gate', 'restricted'];
const hardFlags = ['access_restriction', 'has_access_restriction', 'access_prohibited', 'is_access_prohibited',
  'restricted_access'];
const accessFields = ['access', 'road_access', 'road_class', 'use', 'barrier', 'node_type'];

function accessKind(value: unknown, activity: string): AccessInterval['kind'] | undefined {
  if (!value || typeof value !== 'object') return;
  const data = value as Record<string, unknown>;
  const mode = data[activity === 'cycling' ? 'bicycle' : 'foot'];
  const flagged = (flag: unknown) => flag === true || flag === 1 || flag === 'true' || flag === 'yes';
  const fields = [...accessFields.map(key => data[key]), mode];
  if (mode === false || hardFlags.some(key => flagged(data[key])) ||
      fields.some(field => typeof field === 'string' && forbidden.test(field))) return 'forbidden';
  if (softFlags.some(key => flagged(data[key])) ||
      fields.some(field => typeof field === 'string' && restricted.test(field))) return 'restricted';
}

export function readValhallaAccess(
  leg: { maneuvers?: unknown[]; edges?: unknown[]; summary?: unknown },
  activity: string, offset: number, lastIndex: number,
): AccessInterval[] {
  const intervals: AccessInterval[] = [];
  for (const item of [leg, ...(leg.maneuvers ?? []), ...(Array.isArray(leg.edges) ? leg.edges : [])]) {
    const kind = accessKind(item, activity);
    if (!kind) continue;
    if (kind === 'forbidden') rejectAccess('valhalla');
    const { begin_shape_index: from, end_shape_index: to } =
      item as { begin_shape_index: number; end_shape_index: number };
    if (!Number.isInteger(from) || !Number.isInteger(to) || from < 0 || to < from ||
        to > lastIndex || lastIndex < 1) rejectAccess('valhalla');
    // Gate nodes can be reported at a single vertex.
    const start = Math.min(from, lastIndex - 1);
    intervals.push({ from: offset + start, to: offset + Math.max(to, start + 1), kind });
  }
  const summaryKind = accessKind(leg.summary, activity);
  if (summaryKind === 'forbidden' || (summaryKind && intervals.length === 0)) rejectAccess('valhalla');
  return intervals;
}
