import { AuthenticationError, REDACTED_MARKER, ValidationError } from "./errors.js";

export const DEFAULT_BASE_URL = "https://doodapi.co/api";
export const DEFAULT_EMBED_BASE_URL = "https://dood.so";
export const DEFAULT_TIMEOUT_MS = 30_000;
export const DEFAULT_UPLOAD_TIMEOUT_MS = 600_000;
export const DEFAULT_MAX_RETRIES = 3;
export const DEFAULT_BASE_DELAY_MS = 500;
export const DEFAULT_MAX_DELAY_MS = 30_000;
export const DEFAULT_JITTER_FACTOR = 0.25;

export type FetchLike = (input: string | URL | Request, init?: RequestInit) => Promise<Response>;

export type Sleeper = (ms: number, signal?: AbortSignal) => Promise<void>;

export interface RateLimiter {
  acquire(signal?: AbortSignal): Promise<void>;
}

export type FormDataFactory = () => FormData;

export interface RetryPolicy {
  readonly maxRetries?: number;
  readonly baseDelayMs?: number;
  readonly maxDelayMs?: number;
  readonly jitterFactor?: number;
}

export interface ResolvedRetryPolicy {
  readonly maxRetries: number;
  readonly baseDelayMs: number;
  readonly maxDelayMs: number;
  readonly jitterFactor: number;
}

export interface DoodStreamConfig {
  readonly apiKey: string;
  readonly baseUrl?: string;
  readonly embedBaseUrl?: string;
  readonly timeoutMs?: number;
  readonly uploadTimeoutMs?: number;
  readonly retryPolicy?: RetryPolicy;
  readonly userAgent?: string;
  readonly fetch?: FetchLike;
  readonly sleeper?: Sleeper;
  readonly random?: () => number;
  readonly rateLimiter?: RateLimiter;
  readonly formDataFactory?: FormDataFactory;
}

export class ResolvedDoodStreamConfig {
  readonly apiKey: string;
  readonly baseUrl: string;
  readonly embedBaseUrl: string;
  readonly timeoutMs: number;
  readonly uploadTimeoutMs: number;
  readonly retryPolicy: ResolvedRetryPolicy;
  readonly userAgent?: string;
  readonly fetch: FetchLike;
  readonly sleeper: Sleeper;
  readonly random: () => number;
  readonly rateLimiter?: RateLimiter;
  readonly formDataFactory: FormDataFactory;

  constructor(config: DoodStreamConfig) {
    if (!config || typeof config.apiKey !== "string" || config.apiKey.trim().length === 0) {
      throw new AuthenticationError("apiKey is required and cannot be empty or whitespace.");
    }

    this.apiKey = config.apiKey;
    this.baseUrl = normalizeHttpBaseUrl(config.baseUrl ?? DEFAULT_BASE_URL, "baseUrl");
    this.embedBaseUrl = normalizeHttpBaseUrl(
      config.embedBaseUrl ?? DEFAULT_EMBED_BASE_URL,
      "embedBaseUrl",
    );

    const timeoutMs = config.timeoutMs ?? DEFAULT_TIMEOUT_MS;
    if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
      throw new ValidationError("timeoutMs must be a positive finite number.");
    }
    this.timeoutMs = timeoutMs;

    const uploadTimeoutMs = config.uploadTimeoutMs ?? DEFAULT_UPLOAD_TIMEOUT_MS;
    if (!Number.isFinite(uploadTimeoutMs) || uploadTimeoutMs <= 0) {
      throw new ValidationError("uploadTimeoutMs must be a positive finite number.");
    }
    this.uploadTimeoutMs = uploadTimeoutMs;

    this.retryPolicy = resolveRetryPolicy(config.retryPolicy);
    this.userAgent = config.userAgent;

    const resolvedFetch = config.fetch ?? globalThis.fetch?.bind(globalThis);
    if (typeof resolvedFetch !== "function") {
      throw new ValidationError(
        "No global fetch implementation was found; provide config.fetch explicitly.",
      );
    }
    this.fetch = resolvedFetch;
    this.sleeper = config.sleeper ?? defaultSleep;
    this.random = config.random ?? Math.random;
    this.rateLimiter = config.rateLimiter;
    this.formDataFactory = config.formDataFactory ?? (() => new FormData());
  }

  toJSON(): Record<string, unknown> {
    return {
      apiKey: REDACTED_MARKER,
      baseUrl: this.baseUrl,
      embedBaseUrl: this.embedBaseUrl,
      timeoutMs: this.timeoutMs,
      uploadTimeoutMs: this.uploadTimeoutMs,
      retryPolicy: this.retryPolicy,
      userAgent: this.userAgent,
    };
  }

  toString(): string {
    return `DoodStreamConfig { baseUrl: "${this.baseUrl}", embedBaseUrl: "${this.embedBaseUrl}", apiKey: "${REDACTED_MARKER}" }`;
  }

  [Symbol.for("nodejs.util.inspect.custom")](): string {
    return this.toString();
  }
}

export function normalizeHttpBaseUrl(url: string, paramName: string): string {
  if (typeof url !== "string" || url.trim().length === 0) {
    throw new ValidationError(`${paramName} must be a valid absolute HTTP or HTTPS URL.`);
  }
  const trimmed = url.trim();
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    throw new ValidationError(`${paramName} must be a valid absolute HTTP or HTTPS URL.`);
  }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    throw new ValidationError(`${paramName} must be a valid absolute HTTP or HTTPS URL.`);
  }
  return trimmed.replace(/\/+$/, "");
}

function resolveRetryPolicy(policy?: RetryPolicy): ResolvedRetryPolicy {
  const maxRetries = policy?.maxRetries ?? DEFAULT_MAX_RETRIES;
  const baseDelayMs = policy?.baseDelayMs ?? DEFAULT_BASE_DELAY_MS;
  const maxDelayMs = policy?.maxDelayMs ?? DEFAULT_MAX_DELAY_MS;
  const jitterFactor = policy?.jitterFactor ?? DEFAULT_JITTER_FACTOR;

  if (!Number.isInteger(maxRetries) || maxRetries < 0) {
    throw new ValidationError("retryPolicy.maxRetries must be a non-negative integer.");
  }
  if (!Number.isFinite(baseDelayMs) || baseDelayMs < 0) {
    throw new ValidationError("retryPolicy.baseDelayMs must be a non-negative finite number.");
  }
  if (!Number.isFinite(maxDelayMs) || maxDelayMs < 0) {
    throw new ValidationError("retryPolicy.maxDelayMs must be a non-negative finite number.");
  }
  if (!Number.isFinite(jitterFactor) || jitterFactor < 0 || jitterFactor > 1) {
    throw new ValidationError("retryPolicy.jitterFactor must be between 0 and 1.");
  }

  return { maxRetries, baseDelayMs, maxDelayMs, jitterFactor };
}

function defaultSleep(ms: number, signal?: AbortSignal): Promise<void> {
  if (ms <= 0) {
    if (signal?.aborted) {
      return Promise.reject(createAbortError(signal));
    }
    return Promise.resolve();
  }

  return new Promise<void>((resolve, reject) => {
    if (signal?.aborted) {
      reject(createAbortError(signal));
      return;
    }

    const onAbort = () => {
      clearTimeout(timer);
      reject(createAbortError(signal!));
    };

    const timer = setTimeout(() => {
      signal?.removeEventListener("abort", onAbort);
      resolve();
    }, ms);

    signal?.addEventListener("abort", onAbort, { once: true });
  });
}

function createAbortError(signal: AbortSignal): Error {
  if (signal.reason instanceof Error) {
    return signal.reason;
  }
  const err = new Error("The operation was aborted.");
  err.name = "AbortError";
  return err;
}
