import Foundation

/// Main entry point for the DoodStream Swift SDK (`v1.0.0`).
///
/// Safe to share across concurrent Swift tasks (`Sendable`). Always redacts API keys
/// from `description` and `debugDescription`.
public final class DoodStreamClient: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public static let sdkVersion = "1.0.0"

    public let config: DoodStreamConfig
    public let account: AccountService
    public let upload: UploadService
    public let remoteUpload: RemoteUploadService
    public let folders: FolderService
    public let files: FileService
    public let extras: ExtrasService

    private let transport: any HttpTransport

    /// Creates a client using default base URL, timeouts, retry policy, and `URLSessionTransport`.
    public convenience init(apiKey: String) throws {
        let config = try DoodStreamConfig(apiKey: apiKey)
        self.init(config: config)
    }

    /// Creates a client with the provided configuration and default `URLSessionTransport`.
    public convenience init(config: DoodStreamConfig) {
        let baseTransport = URLSessionTransport(config: config)
        self.init(config: config, transport: baseTransport, sleeper: SystemSleeper())
    }

    /// Creates a client with a custom `HttpTransport` and optional `Sleeper` (useful for tests).
    public init(
        config: DoodStreamConfig,
        transport: any HttpTransport,
        sleeper: any Sleeper = SystemSleeper()
    ) {
        self.config = config
        let wrappedTransport = RetryingHttpTransport(
            inner: transport,
            retryPolicy: config.retryPolicy,
            rateLimiter: config.rateLimiter,
            sleeper: sleeper
        )
        self.transport = wrappedTransport
        let maxRetryAfter = config.retryPolicy.maxRetryAfter
        self.account = AccountService(transport: wrappedTransport, apiKey: config.apiKey, maxRetryAfter: maxRetryAfter)
        self.upload = UploadService(transport: wrappedTransport, apiKey: config.apiKey, maxRetryAfter: maxRetryAfter)
        self.remoteUpload = RemoteUploadService(transport: wrappedTransport, apiKey: config.apiKey, maxRetryAfter: maxRetryAfter)
        self.folders = FolderService(transport: wrappedTransport, apiKey: config.apiKey, maxRetryAfter: maxRetryAfter)
        self.files = FileService(transport: wrappedTransport, apiKey: config.apiKey, maxRetryAfter: maxRetryAfter)
        // config.embedBaseUrl is already validated and normalized during DoodStreamConfig.init.
        do {
            self.extras = try ExtrasService(embedBaseUrl: config.embedBaseUrl)
        } catch {
            preconditionFailure("Validated embedBaseUrl unexpectedly failed ExtrasService initialization.")
        }
    }

    /// Releases underlying HTTP session resources.
    public func shutdown() {
        transport.shutdown()
    }

    public var description: String {
        "DoodStreamClient(version: \(Self.sdkVersion), config: \(config))"
    }

    public var debugDescription: String {
        description
    }
}
