import Foundation

/// Decorating transport enforcing client-side rate limiting once per attempt and the
/// idempotency-safe retry matrix aligned with `DoodStreamJSON.effectiveStatus(for:)`.
public final class RetryingHttpTransport: HttpTransport, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let inner: any HttpTransport
    private let retryPolicy: RetryPolicy
    private let rateLimiter: (any RateLimiter)?
    private let sleeper: any Sleeper

    public init(
        inner: any HttpTransport,
        retryPolicy: RetryPolicy = .default,
        rateLimiter: (any RateLimiter)? = nil,
        sleeper: any Sleeper = SystemSleeper()
    ) {
        self.inner = inner
        self.retryPolicy = retryPolicy
        self.rateLimiter = rateLimiter
        self.sleeper = sleeper
    }

    public func shutdown() {
        inner.shutdown()
    }

    public func get(
        path: String,
        query: [(String, String)],
        isIdempotent: Bool
    ) async throws -> HttpResponse {
        var attempt = 0
        while true {
            if let rateLimiter {
                try await rateLimiter.acquire()
            }
            let response = try await inner.get(path: path, query: query, isIdempotent: isIdempotent)
            let effective = DoodStreamJSON.effectiveStatus(for: response)
            let shouldRetry = effective == 429 || (isIdempotent && (500...599).contains(effective))
            if shouldRetry && attempt < retryPolicy.maxRetries {
                let delay = retryDelay(for: response, effectiveStatus: effective, attempt: attempt)
                try await sleeper.sleep(seconds: delay)
                attempt += 1
                continue
            }
            return response
        }
    }

    public func postMultipart(
        uploadURL: URL,
        isReplayable: Bool,
        bodyFactory: @escaping @Sendable () throws -> MultipartTempFile
    ) async throws -> HttpResponse {
        var attempt = 0
        while true {
            if let rateLimiter {
                try await rateLimiter.acquire()
            }
            let response = try await inner.postMultipart(
                uploadURL: uploadURL,
                isReplayable: isReplayable,
                bodyFactory: bodyFactory
            )
            let effective = DoodStreamJSON.effectiveStatus(for: response)
            // Retry POST ONLY on 429 AND ONLY when replayable. Never retry POST on 5xx.
            let shouldRetry = isReplayable && effective == 429
            if shouldRetry && attempt < retryPolicy.maxRetries {
                let delay = retryDelay(for: response, effectiveStatus: effective, attempt: attempt)
                try await sleeper.sleep(seconds: delay)
                attempt += 1
                continue
            }
            return response
        }
    }

    private func retryDelay(for response: HttpResponse, effectiveStatus: Int, attempt: Int) -> TimeInterval {
        if effectiveStatus == 429,
           let retryAfter = ApiKeyRedactor.capRetryAfter(response.retryAfter, maxRetryAfter: retryPolicy.maxRetryAfter) {
            return retryAfter
        }
        return retryPolicy.computeBackoffDelay(attempt: attempt)
    }

    public var description: String {
        "RetryingHttpTransport(maxRetries: \(retryPolicy.maxRetries), rateLimiterEnabled: \(rateLimiter != nil))"
    }

    public var debugDescription: String {
        description
    }
}
