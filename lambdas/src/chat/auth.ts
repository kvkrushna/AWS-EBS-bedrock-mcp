/** Optional API key for public cloud dev (x-api-key header). */
export function chatApiKey(): string | undefined {
  const key = (process.env.CHAT_API_KEY ?? "").trim();
  return key || undefined;
}

export function requireApiKey(
  headers: Record<string, string | undefined>,
): string | null {
  const expected = chatApiKey();
  if (!expected) return null;

  const provided = headers["x-api-key"] ?? headers["X-Api-Key"];
  if (provided !== expected) {
    return "Unauthorized: invalid or missing API key";
  }
  return null;
}
