/**
 * Deterministic canonical serialization used for state hashes and replay
 * verification. Object keys are sorted; array order is preserved.
 */
export function canonicalJson(value: unknown): string {
  return JSON.stringify(canonicalize(value));
}

function canonicalize(value: unknown): unknown {
  if (value === null || typeof value !== 'object') {
    if (typeof value === 'number' && !Number.isFinite(value)) {
      return 0;
    }
    return value;
  }
  if (Array.isArray(value)) {
    return value.map(canonicalize);
  }
  const object = value as Record<string, unknown>;
  const result: Record<string, unknown> = {};
  for (const key of Object.keys(object).sort()) {
    const entry = object[key];
    if (entry === undefined) continue;
    result[key] = canonicalize(entry);
  }
  return result;
}

/** 64-bit FNV-1a rendered as 16 hex characters. */
export function fnv1a64(input: string): string {
  let hash = 0xcbf29ce484222325n;
  const prime = 0x100000001b3n;
  const mask = 0xffffffffffffffffn;
  for (let i = 0; i < input.length; i += 1) {
    hash ^= BigInt(input.charCodeAt(i));
    hash = (hash * prime) & mask;
  }
  return hash.toString(16).padStart(16, '0');
}

export function hashValue(value: unknown): string {
  return fnv1a64(canonicalJson(value));
}

/** Hash of the mutable world state, used for determinism tests and replays. */
export function hashWorldState(state: unknown): string {
  return hashValue(state);
}
