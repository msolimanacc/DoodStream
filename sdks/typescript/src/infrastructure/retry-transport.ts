import type { RateLimiter, ResolvedRetryPolicy, Sleeper } from "../domain/config.js";
import type { HttpResponse, HttpTransport, MultipartUploadRequest } from "../domain/ports.js";
import { tryReadEnvelopeStatus } from "./parsers.js";

/**
 * Idempotency-safe retry decorator implementing exponential backoff + jitter, `Retry-After`,
 * and an optional client-side rate-limiter hook.
 */
export class RetryingHttpTransport implements HttpTransport {
  private readonly inner: HttpTransport;
  private readonly policy: ResolvedRetryPolicy;
  private readonly sleeper: Sleeper;
  private readonly random: () => number;
  private readonly rateLimiter?: RateLimiter;

  constructor(
    inner: HttpTransport,
    policy: ResolvedRetryPolicy,
    sleeper: Sleeper,
    random: () => number,
    rateLimiter?: RateLimiter,
  ) {
    this.inner = inner;
    this.policy = policy;
    this.sleeper = sleeper;
    this.random = random;
    this.rateLimiter = rateLimiter;
  }

  async get(
    path: string,
    query: Readonly<Record<string, string | undefined>>,
    isIdempotent: boolean,
    signal?: AbortSignal,
  ): Promise<HttpResponse> {
    for (let attempt = 0; ; attempt++) {
      if (this.rateLimiter) {
        await this.rateLimiter.acquire(signal);
      }

      const response = await this.inner.get(path, query, isIdempotent, signal);
      if (attempt >= this.policy.maxRetries || !shouldRetryGet(response, isIdempotent)) {
        return response;
      }

      const delayMs = this.computeDelayMs(attempt, response.retryAfterMs);
      await this.sleeper(delayMs, signal);
    }
  }

  async postMultipart(request: MultipartUploadRequest): Promise<HttpResponse> {
    for (let attempt = 0; ; attempt++) {
      if (this.rateLimiter) {
        await this.rateLimiter.acquire(request.signal);
      }

      const response = await this.inner.postMultipart(request);
      if (
        attempt >= this.policy.maxRetries ||
        !request.isReplayable ||
        !isRateLimited(response)
      ) {
        return response;
      }

      const delayMs = this.computeDelayMs(attempt, response.retryAfterMs);
      await this.sleeper(delayMs, request.signal);
    }
  }

  private computeDelayMs(attempt: number, retryAfterMs?: number): number {
    if (retryAfterMs !== undefined) {
      return Math.max(0, retryAfterMs);
    }
    if (this.policy.baseDelayMs <= 0) {
      return 0;
    }

    const expMs = this.policy.baseDelayMs * Math.pow(2, attempt);
    const jitter =
      this.policy.jitterFactor > 0 ? 1 + this.random() * this.policy.jitterFactor : 1;
    return Math.min(expMs * jitter, this.policy.maxDelayMs);
  }
}

function shouldRetryGet(response: HttpResponse, isIdempotent: boolean): boolean {
  if (isRateLimited(response)) {
    return true;
  }
  if (!isIdempotent) {
    return false;
  }
  if (response.statusCode >= 500 && response.statusCode <= 599) {
    return true;
  }
  const envelopeStatus = tryReadEnvelopeStatus(response.body);
  return envelopeStatus !== undefined && envelopeStatus >= 500 && envelopeStatus <= 599;
}

function isRateLimited(response: HttpResponse): boolean {
  if (response.statusCode === 429) {
    return true;
  }
  return tryReadEnvelopeStatus(response.body) === 429;
}
