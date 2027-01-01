export const REDACTED_MARKER = "[REDACTED]";

/**
 * Redacts common API-key patterns (`key=...`, `api_key=...`, JSON fields, and bare `?{apiKey}` upload URLs).
 */
export function redactApiKeyPatterns(input: string): string {
  let result = input;
  // Query or delimiter-prefixed key=value / api_key=value
  result = result.replace(
    /([?&;,\s](?:api_key|key)\s*=\s*)([^&#\s;"',}]+)/gi,
    `$1${REDACTED_MARKER}`,
  );
  // Start-of-string key=value / api_key=value
  result = result.replace(
    /(^(?:api_key|key)\s*=\s*)([^&#\s;"',}]+)/gi,
    `$1${REDACTED_MARKER}`,
  );
  // JSON / object-literal "api_key": "..." or 'key': '...'
  result = result.replace(
    /(["'](?:api_key|key)["']\s*:\s*["'])([^"']+)(["'])/gi,
    `$1${REDACTED_MARKER}$3`,
  );
  // Bare query secret on absolute HTTP(S) URLs: https://cdn.example/upload/01?<secret>
  result = result.replace(
    /(https?:\/\/[^\s"'?#]+\?)([^=&#\s"']+)(?=$|[&#\s"'])/gi,
    `$1${REDACTED_MARKER}`,
  );
  // Bare query secret on relative /upload/... paths
  result = result.replace(
    /(\/upload\/[^\s"'?#]*\?)([^=&#\s"']+)(?=$|[&#\s"'])/gi,
    `$1${REDACTED_MARKER}`,
  );
  return result;
}

export interface DoodStreamErrorOptions {
  readonly status?: number;
  readonly apiMessage?: string;
  readonly serverTime?: string;
}

/**
 * Base error for all failures thrown by `@msolimanacc/doodstream-sdk`.
 *
 * Error messages are automatically scrubbed for API keys. Underlying transport errors
 * are intentionally not attached to `Error.cause` to avoid leaking raw secret URLs.
 */
export class DoodStreamError extends Error {
  readonly status?: number;
  readonly apiMessage?: string;
  readonly serverTime?: string;

  constructor(message: string, options: DoodStreamErrorOptions = {}) {
    super(redactApiKeyPatterns(message));
    this.name = new.target.name;
    Object.setPrototypeOf(this, new.target.prototype);
    this.status = options.status;
    this.apiMessage =
      options.apiMessage !== undefined ? redactApiKeyPatterns(options.apiMessage) : undefined;
    this.serverTime = options.serverTime;
  }
}

/**
 * Thrown when caller inputs fail boundary validation before any network request is made.
 */
export class ValidationError extends DoodStreamError {
  constructor(message: string) {
    super(message);
  }
}

/**
 * Thrown when the API key is missing, blank, or rejected with HTTP/API status `401` or `403`.
 */
export class AuthenticationError extends DoodStreamError {
  constructor(message: string, options: DoodStreamErrorOptions = {}) {
    super(message, options);
  }
}

export interface RateLimitErrorOptions extends DoodStreamErrorOptions {
  readonly retryAfterMs?: number;
}

/**
 * Thrown when DoodStream responds with HTTP or envelope status `429`.
 */
export class RateLimitError extends DoodStreamError {
  readonly retryAfterMs?: number;

  constructor(message: string, options: RateLimitErrorOptions = {}) {
    super(message, { ...options, status: options.status ?? 429 });
    this.retryAfterMs = options.retryAfterMs;
  }
}

/**
 * Thrown when DoodStream responds with HTTP or envelope status `404`.
 */
export class NotFoundError extends DoodStreamError {
  constructor(message: string, options: DoodStreamErrorOptions = {}) {
    super(message, { ...options, status: options.status ?? 404 });
  }
}

export interface ApiErrorOptions extends DoodStreamErrorOptions {
  readonly status: number;
  readonly bodySnippet?: string;
}

/**
 * Thrown for non-200 HTTP/envelope responses or non-JSON error payloads returned by the API or upload CDN.
 */
export class ApiError extends DoodStreamError {
  override readonly status: number;
  readonly bodySnippet?: string;

  constructor(message: string, options: ApiErrorOptions) {
    super(message, options);
    this.status = options.status;
    this.bodySnippet =
      options.bodySnippet !== undefined ? redactApiKeyPatterns(options.bodySnippet) : undefined;
  }
}

export interface NetworkErrorOptions {
  readonly isTimeout?: boolean;
}

/**
 * Thrown on timeouts, caller aborts, DNS/TLS issues, or transport-level `fetch` failures.
 */
export class NetworkError extends DoodStreamError {
  readonly isTimeout: boolean;

  constructor(message: string, options: NetworkErrorOptions = {}) {
    super(message);
    this.isTimeout = options.isTimeout ?? false;
  }
}
