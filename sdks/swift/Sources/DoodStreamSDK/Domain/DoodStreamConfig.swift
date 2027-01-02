import Foundation

/// Sleep abstraction enabling deterministic retry and rate-limiter tests.
public protocol Sleeper: Sendable {
    func sleep(seconds: TimeInterval) async throws
}

/// Default `Sleeper` backed by `Task.sleep(nanoseconds:)` (compatible with iOS 15+, macOS 12+, Linux).
public struct SystemSleeper: Sleeper {
    public init() {}

    public func sleep(seconds: TimeInterval) async throws {
        guard seconds.isFinite, seconds > 0 else {
            return
        }
        let maxSeconds = Double(UInt64.max) / 1_000_000_000.0
        let clamped = min(seconds, maxSeconds)
        let nanosDouble = clamped * 1_000_000_000.0
        let nanos = nanosDouble >= Double(UInt64.max) ? UInt64.max : UInt64(nanosDouble)
        try await Task.sleep(nanoseconds: nanos)
    }
}

/// Client-side rate limiter invoked once per HTTP attempt inside `RetryingHttpTransport`.
public protocol RateLimiter: Sendable {
    func acquire() async throws
}

/// Monotonic spacing rate limiter (default 10 req/s when enabled).
public actor FixedRateLimiter: RateLimiter {
    private let minInterval: TimeInterval
    private let sleeper: any Sleeper
    private let clock: @Sendable () -> TimeInterval
    private var nextAllowedTime: TimeInterval?

    public init(
        requestsPerSecond: Double = 10.0,
        sleeper: any Sleeper = SystemSleeper(),
        clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) throws {
        guard requestsPerSecond.isFinite, requestsPerSecond > 0 else {
            throw DoodStreamError.makeValidation(
                field: "requestsPerSecond",
                message: "requestsPerSecond must be a finite number greater than 0."
            )
        }
        self.minInterval = 1.0 / requestsPerSecond
        self.sleeper = sleeper
        self.clock = clock
    }

    public func acquire() async throws {
        let now = clock()
        let scheduled = max(now, nextAllowedTime ?? now)
        nextAllowedTime = scheduled + minInterval
        let wait = scheduled - now
        if wait > 0 {
            try await sleeper.sleep(seconds: wait)
        }
    }
}

/// Retry and backoff configuration for transient `429` and idempotent `5xx` responses.
public struct RetryPolicy: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    public let maxRetries: Int
    public let baseDelay: TimeInterval
    public let maxDelay: TimeInterval
    public let maxRetryAfter: TimeInterval
    public let jitterFraction: Double

    public static let `default` = RetryPolicy()

    public init(
        maxRetries: Int = 3,
        baseDelay: TimeInterval = 0.5,
        maxDelay: TimeInterval = 30.0,
        maxRetryAfter: TimeInterval = 3600.0,
        jitterFraction: Double = 0.25
    ) {
        self.maxRetries = max(0, maxRetries)
        self.baseDelay = (baseDelay.isFinite && baseDelay >= 0) ? baseDelay : 0.5
        self.maxDelay = (maxDelay.isFinite && maxDelay >= 0) ? maxDelay : 30.0
        self.maxRetryAfter = (maxRetryAfter.isFinite && maxRetryAfter >= 0) ? maxRetryAfter : 3600.0
        self.jitterFraction = (jitterFraction.isFinite && jitterFraction >= 0 && jitterFraction <= 1.0)
            ? jitterFraction
            : 0.25
    }

    /// Computes exponential backoff delay with optional jitter, clamped to `maxDelay`.
    public func computeBackoffDelay(
        attempt: Int,
        randomUnit: Double = Double.random(in: 0.0...1.0)
    ) -> TimeInterval {
        let safeAttempt = max(0, min(attempt, 30))
        var scale = 1.0
        for _ in 0..<safeAttempt {
            scale *= 2.0
        }
        let exponential = baseDelay * scale
        let cappedBase = (!exponential.isFinite || exponential > maxDelay) ? maxDelay : exponential
        guard jitterFraction > 0, cappedBase > 0 else {
            return cappedBase
        }
        let clampedRandom = randomUnit.isFinite ? min(max(randomUnit, 0.0), 1.0) : 0.5
        let spread = cappedBase * jitterFraction
        let jittered = cappedBase - spread + (2.0 * spread * clampedRandom)
        if !jittered.isFinite || jittered < 0 {
            return 0
        }
        return min(jittered, maxDelay)
    }

    public var description: String {
        "RetryPolicy(maxRetries: \(maxRetries), baseDelay: \(baseDelay)s, maxDelay: \(maxDelay)s, maxRetryAfter: \(maxRetryAfter)s)"
    }

    public var debugDescription: String {
        description
    }
}

/// Immutable configuration for `DoodStreamClient`.
///
/// Always redacts `apiKey` in `description` and `debugDescription`.
public struct DoodStreamConfig: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public static let defaultBaseUrl = "https://doodapi.co/api"
    public static let defaultEmbedBaseUrl = "https://dood.so"
    public static let defaultRequestTimeout: TimeInterval = 30.0
    public static let defaultUploadTimeout: TimeInterval = 600.0

    public let apiKey: String
    public let baseUrl: String
    public let embedBaseUrl: String
    public let requestTimeout: TimeInterval
    public let uploadTimeout: TimeInterval
    public let retryPolicy: RetryPolicy
    public let rateLimiter: (any RateLimiter)?

    public init(
        apiKey: String,
        baseUrl: String = DoodStreamConfig.defaultBaseUrl,
        embedBaseUrl: String = DoodStreamConfig.defaultEmbedBaseUrl,
        requestTimeout: TimeInterval = DoodStreamConfig.defaultRequestTimeout,
        uploadTimeout: TimeInterval = DoodStreamConfig.defaultUploadTimeout,
        retryPolicy: RetryPolicy = .default,
        rateLimiter: (any RateLimiter)? = nil
    ) throws {
        let cleanKey = try Validation.requireNonEmpty(apiKey, field: "apiKey")
        let cleanBase = try Validation.normalizeHttpBaseUrl(baseUrl, field: "baseUrl")
        let cleanEmbed = try Validation.normalizeHttpBaseUrl(embedBaseUrl, field: "embedBaseUrl")
        guard requestTimeout.isFinite, requestTimeout > 0 else {
            throw DoodStreamError.makeValidation(
                field: "requestTimeout",
                message: "requestTimeout must be a finite duration greater than 0."
            )
        }
        guard uploadTimeout.isFinite, uploadTimeout > 0 else {
            throw DoodStreamError.makeValidation(
                field: "uploadTimeout",
                message: "uploadTimeout must be a finite duration greater than 0."
            )
        }
        self.apiKey = cleanKey
        self.baseUrl = cleanBase
        self.embedBaseUrl = cleanEmbed
        self.requestTimeout = requestTimeout
        self.uploadTimeout = uploadTimeout
        self.retryPolicy = retryPolicy
        self.rateLimiter = rateLimiter
    }

    public var description: String {
        "DoodStreamConfig(apiKey: \(DoodStreamError.redactedMarker), baseUrl: \(baseUrl), embedBaseUrl: \(embedBaseUrl), requestTimeout: \(requestTimeout)s, uploadTimeout: \(uploadTimeout)s, retryPolicy: \(retryPolicy), rateLimiterEnabled: \(rateLimiter != nil))"
    }

    public var debugDescription: String {
        description
    }
}
