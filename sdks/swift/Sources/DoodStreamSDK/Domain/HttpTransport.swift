import Foundation

/// Immutable HTTP response returned by `HttpTransport`.
public struct HttpResponse: Sendable, Equatable {
    public let statusCode: Int
    public let body: String
    public let headers: [String: String]
    public let retryAfter: TimeInterval?

    public init(
        statusCode: Int,
        body: String,
        headers: [String: String] = [:],
        retryAfter: TimeInterval? = nil
    ) {
        self.statusCode = statusCode
        self.body = body
        self.headers = headers
        self.retryAfter = retryAfter
    }
}

/// Temporary multipart body assembled on disk (never buffered in RAM).
public struct MultipartTempFile: Sendable {
    public let fileURL: URL
    public let contentType: String
    public let contentLength: Int64

    public init(fileURL: URL, contentType: String, contentLength: Int64) {
        self.fileURL = fileURL
        self.contentType = contentType
        self.contentLength = contentLength
    }

    public func cleanup() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Transport abstraction allowing custom HTTP stacks and deterministic contract tests.
public protocol HttpTransport: Sendable {
    /// Executes a `GET` request against `path` relative to `baseUrl`.
    func get(
        path: String,
        query: [(String, String)],
        isIdempotent: Bool
    ) async throws -> HttpResponse

    /// Executes a streaming `POST` multipart upload to `uploadURL`.
    ///
    /// When `isReplayable` is `true`, `bodyFactory` may be called again on `429` retry
    /// while reusing the same `uploadURL`. Each returned `MultipartTempFile` is cleaned up
    /// immediately after the attempt finishes.
    func postMultipart(
        uploadURL: URL,
        isReplayable: Bool,
        bodyFactory: @escaping @Sendable () throws -> MultipartTempFile
    ) async throws -> HttpResponse

    /// Releases any underlying resources (e.g., `URLSession`).
    func shutdown()
}

public extension HttpTransport {
    func shutdown() {}
}
