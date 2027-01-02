import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `URLSessionTaskDelegate` that refuses HTTP redirects (prevents `307`/`308` from replaying
/// consumed upload streams or forwarding credentials across hosts).
final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    #if canImport(FoundationNetworking)
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
    #else
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
    #endif
}

/// Thread-safe cancellation box bridging `withTaskCancellationHandler` and `URLSessionTask`.
private final class CancellationTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var isCancelled = false

    func start(_ task: URLSessionTask) {
        lock.lock()
        let shouldCancel = isCancelled
        self.task = task
        lock.unlock()
        if shouldCancel {
            task.cancel()
        } else {
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let current = task
        lock.unlock()
        current?.cancel()
    }
}

/// Default Apple + Linux `HttpTransport` backed by `URLSession` callback APIs
/// wrapped in `withCheckedThrowingContinuation` (portable to Linux `FoundationNetworking`).
public final class URLSessionTransport: HttpTransport, @unchecked Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let config: DoodStreamConfig
    private let session: URLSession
    private let ownsSession: Bool
    private let delegate: NoRedirectDelegate

    public init(config: DoodStreamConfig, session: URLSession? = nil) {
        self.config = config
        let delegate = NoRedirectDelegate()
        self.delegate = delegate
        if let session {
            self.session = session
            self.ownsSession = false
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = config.requestTimeout
            configuration.timeoutIntervalForResource = max(config.requestTimeout, config.uploadTimeout)
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpShouldSetCookies = false
            self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
            self.ownsSession = true
        }
    }

    deinit {
        if ownsSession {
            session.invalidateAndCancel()
        }
    }

    public func shutdown() {
        if ownsSession {
            session.invalidateAndCancel()
        }
    }

    public func get(
        path: String,
        query: [(String, String)],
        isIdempotent: Bool
    ) async throws -> HttpResponse {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let encodedQuery = query
            .map { key, value in
                "\(DoodStreamError.percentEncodeComponent(key))=\(DoodStreamError.percentEncodeComponent(value))"
            }
            .joined(separator: "&")
        let fullURLString = encodedQuery.isEmpty
            ? "\(config.baseUrl)\(normalizedPath)"
            : "\(config.baseUrl)\(normalizedPath)?\(encodedQuery)"

        guard let url = URL(string: fullURLString) else {
            throw DoodStreamError.makeValidation(
                field: "url",
                message: "Constructed an invalid API request URL.",
                apiKey: config.apiKey
            )
        }

        var request = URLRequest(url: url, timeoutInterval: config.requestTimeout)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await performDataTask(request: request)
    }

    public func postMultipart(
        uploadURL: URL,
        isReplayable: Bool,
        bodyFactory: @escaping @Sendable () throws -> MultipartTempFile
    ) async throws -> HttpResponse {
        let tempFile = try bodyFactory()
        defer { tempFile.cleanup() }

        var request = URLRequest(url: uploadURL, timeoutInterval: config.uploadTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(tempFile.contentType, forHTTPHeaderField: "Content-Type")
        if tempFile.contentLength >= 0 {
            request.setValue(String(tempFile.contentLength), forHTTPHeaderField: "Content-Length")
        }

        return try await performUploadTask(request: request, fileURL: tempFile.fileURL)
    }

    private func performDataTask(request: URLRequest) async throws -> HttpResponse {
        let apiKey = config.apiKey
        let maxRetryAfter = config.retryPolicy.maxRetryAfter
        let box = CancellationTaskBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HttpResponse, Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    Self.complete(
                        data: data,
                        response: response,
                        error: error,
                        apiKey: apiKey,
                        maxRetryAfter: maxRetryAfter,
                        continuation: continuation
                    )
                }
                box.start(task)
            }
        } onCancel: {
            box.cancel()
        }
    }

    private func performUploadTask(request: URLRequest, fileURL: URL) async throws -> HttpResponse {
        let apiKey = config.apiKey
        let maxRetryAfter = config.retryPolicy.maxRetryAfter
        let box = CancellationTaskBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HttpResponse, Error>) in
                let task = session.uploadTask(with: request, fromFile: fileURL) { data, response, error in
                    Self.complete(
                        data: data,
                        response: response,
                        error: error,
                        apiKey: apiKey,
                        maxRetryAfter: maxRetryAfter,
                        continuation: continuation
                    )
                }
                box.start(task)
            }
        } onCancel: {
            box.cancel()
        }
    }

    private static func complete(
        data: Data?,
        response: URLResponse?,
        error: (any Error)?,
        apiKey: String,
        maxRetryAfter: TimeInterval,
        continuation: CheckedContinuation<HttpResponse, Error>
    ) {
        if let error {
            let isTimeout: Bool
            if let urlError = error as? URLError {
                isTimeout = urlError.code == .timedOut
            } else {
                let nsError = error as NSError
                isTimeout = nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorTimedOut
            }
            let message = isTimeout
                ? "HTTP request timed out."
                : "HTTP transport error: \(error.localizedDescription)"
            continuation.resume(
                throwing: DoodStreamError.makeNetwork(
                    message: message,
                    isTimeout: isTimeout,
                    apiKey: apiKey
                )
            )
            return
        }

        guard let http = response as? HTTPURLResponse else {
            continuation.resume(
                throwing: DoodStreamError.makeNetwork(
                    message: "Received non-HTTP response.",
                    isTimeout: false,
                    apiKey: apiKey
                )
            )
            return
        }

        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            headers[String(describing: key).lowercased()] = String(describing: value)
        }
        let body = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
        let nowMillis = Int64((Date().timeIntervalSince1970 * 1000.0).rounded())
        let retryAfter = ApiKeyRedactor.parseRetryAfter(
            headers["retry-after"],
            nowEpochMillis: nowMillis,
            maxRetryAfter: maxRetryAfter
        )

        continuation.resume(
            returning: HttpResponse(
                statusCode: http.statusCode,
                body: body,
                headers: headers,
                retryAfter: retryAfter
            )
        )
    }

    public var description: String {
        "URLSessionTransport(baseUrl: \(config.baseUrl), requestTimeout: \(config.requestTimeout)s, uploadTimeout: \(config.uploadTimeout)s)"
    }

    public var debugDescription: String {
        description
    }
}
