import { REDACTED_MARKER, redactApiKeyPatterns } from "../domain/errors.js";

export { REDACTED_MARKER };

/**
 * Redacts the exact API key (raw and URL-encoded) plus known query/JSON/bare-URL secret patterns.
 */
export function redactApiKey(input: string | undefined, apiKey?: string): string {
  if (!input) {
    return "";
  }

  let result = input;
  if (apiKey) {
    result = result.split(apiKey).join(REDACTED_MARKER);
    const encoded = encodeURIComponent(apiKey);
    if (encoded !== apiKey) {
      result = result.split(encoded).join(REDACTED_MARKER);
    }
  }

  return redactApiKeyPatterns(result);
}

/**
 * Normalizes whitespace, scrubs API keys, and truncates response body snippets for error reporting.
 */
export function createRedactedSnippet(
  body: string | undefined,
  apiKey?: string,
  maxLength = 256,
): string {
  if (!body || body.trim().length === 0) {
    return "";
  }

  const normalized = body.replace(/\s+/g, " ").trim();
  const redacted = redactApiKey(normalized, apiKey);
  if (redacted.length <= maxLength) {
    return redacted;
  }
  return `${redacted.slice(0, maxLength)}...`;
}
