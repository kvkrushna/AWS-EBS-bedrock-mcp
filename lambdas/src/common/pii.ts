/**
 * Defence-in-depth PII masking for tool responses (SCOPE.md §6). The Bedrock
 * Guardrail masks at the model layer; this masks in the Lambda so raw PII never
 * even reaches the Gateway. Toggle with MASK_PII=false.
 */

// Order matters: match the most specific patterns first.
const PATTERNS: Array<[RegExp, string]> = [
  [/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, "[EMAIL]"],
  [/\b\d{3}-\d{2}-\d{4}\b/g, "[SSN]"],
  [/\b(?:\d[ -]?){13,16}\b/g, "[CARD]"],
  [/\b(?:\+?1[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}\b/g, "[PHONE]"],
];

function maskString(value: string): string {
  return PATTERNS.reduce((acc, [re, repl]) => acc.replace(re, repl), value);
}

/** Recursively mask PII in strings within an arbitrary JSON-like value. */
export function maskPii<T>(value: T): T {
  if (typeof value === "string") return maskString(value) as unknown as T;
  if (Array.isArray(value)) return value.map((v) => maskPii(v)) as unknown as T;
  if (value && typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) out[k] = maskPii(v);
    return out as T;
  }
  return value;
}