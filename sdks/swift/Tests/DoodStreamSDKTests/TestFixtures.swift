import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import DoodStreamSDK

enum TestFixtures {
    static let testApiKey = "test-api-key-placeholder"

    static var fixturesDirectory: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        return url
            .appendingPathComponent("spec", isDirectory: true)
            .appendingPathComponent("fixtures", isDirectory: true)
    }

    static func load(_ fileName: String) throws -> String {
        let fileURL = fixturesDirectory.appendingPathComponent(fileName)
        let data = try Data(contentsOf: fileURL)
        return String(decoding: data, as: UTF8.self)
    }

    static func response(
        fixture fileName: String,
        statusCode: Int = 200,
        headers: [String: String] = [:],
        retryAfter: TimeInterval? = nil
    ) throws -> HttpResponse {
        HttpResponse(
            statusCode: statusCode,
            body: try load(fileName),
            headers: headers,
            retryAfter: retryAfter
        )
    }
}

struct RecordedGetRequest: Sendable, Equatable {
    let path: String
    let query: [(String, String)]
    let isIdempotent: Bool

    static func == (lhs: RecordedGetRequest, rhs: RecordedGetRequest) -> Bool {
        lhs.path == rhs.path && lhs.isIdempotent == rhs.isIdempotent
            && lhs.query.count == rhs.query.count
            && zip(lhs.query, rhs.query).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    func queryValue(_ name: String) -> String? {
        query.first { $0.0 == name }?.1
    }
}

struct RecordedPostRequest: Sendable {
    let uploadURL: URL
    let isReplayable: Bool
    let contentType: String
    let contentLength: Int64
    let bodyBytes: Data
    let tempFileURL: URL
}

final class MockHttpTransport: HttpTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var getQueue: [HttpResponse] = []
    private var postQueue: [HttpResponse] = []
    private var defaultGetResponse = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":[]}")
    private var defaultPostResponse = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":[]}")
    private var _recordedGets: [RecordedGetRequest] = []
    private var _recordedPosts: [RecordedPostRequest] = []
    private var _shutdownCalled = false

    func enqueueGet(_ responses: HttpResponse...) {
        lock.lock()
        getQueue.append(contentsOf: responses)
        lock.unlock()
    }

    func enqueuePost(_ responses: HttpResponse...) {
        lock.lock()
        postQueue.append(contentsOf: responses)
        lock.unlock()
    }

    func setDefaultGet(_ response: HttpResponse) {
        lock.lock()
        defaultGetResponse = response
        lock.unlock()
    }

    var recordedGets: [RecordedGetRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _recordedGets
    }

    var recordedPosts: [RecordedPostRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _recordedPosts
    }

    var shutdownCalled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _shutdownCalled
    }

    func shutdown() {
        lock.lock()
        _shutdownCalled = true
        lock.unlock()
    }

    func get(
        path: String,
        query: [(String, String)],
        isIdempotent: Bool
    ) async throws -> HttpResponse {
        lock.lock()
        _recordedGets.append(RecordedGetRequest(path: path, query: query, isIdempotent: isIdempotent))
        let response = getQueue.isEmpty ? defaultGetResponse : getQueue.removeFirst()
        lock.unlock()
        return response
    }

    func postMultipart(
        uploadURL: URL,
        isReplayable: Bool,
        bodyFactory: @escaping @Sendable () throws -> MultipartTempFile
    ) async throws -> HttpResponse {
        let tempFile = try bodyFactory()
        defer { tempFile.cleanup() }
        let bodyBytes = (try? Data(contentsOf: tempFile.fileURL)) ?? Data()

        lock.lock()
        _recordedPosts.append(
            RecordedPostRequest(
                uploadURL: uploadURL,
                isReplayable: isReplayable,
                contentType: tempFile.contentType,
                contentLength: tempFile.contentLength,
                bodyBytes: bodyBytes,
                tempFileURL: tempFile.fileURL
            )
        )
        let response = postQueue.isEmpty ? defaultPostResponse : postQueue.removeFirst()
        lock.unlock()
        return response
    }
}

final class FakeSleeper: Sleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var _delays: [TimeInterval] = []

    var delays: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return _delays
    }

    func sleep(seconds: TimeInterval) async throws {
        lock.lock()
        _delays.append(seconds)
        lock.unlock()
    }
}

final class CountingRateLimiter: RateLimiter, @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _count
    }

    func acquire() async throws {
        lock.lock()
        _count += 1
        lock.unlock()
    }
}

final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _count
    }

    @discardableResult
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        _count += 1
        return _count
    }
}

func makeTestClient(
    apiKey: String = TestFixtures.testApiKey,
    retryPolicy: RetryPolicy = RetryPolicy(maxRetries: 3, baseDelay: 0.01, maxDelay: 1.0, maxRetryAfter: 60.0, jitterFraction: 0.0),
    rateLimiter: (any RateLimiter)? = nil,
    transport: MockHttpTransport = MockHttpTransport(),
    sleeper: FakeSleeper = FakeSleeper()
) throws -> (DoodStreamClient, MockHttpTransport, FakeSleeper) {
    let config = try DoodStreamConfig(
        apiKey: apiKey,
        retryPolicy: retryPolicy,
        rateLimiter: rateLimiter
    )
    let client = DoodStreamClient(config: config, transport: transport, sleeper: sleeper)
    return (client, transport, sleeper)
}
