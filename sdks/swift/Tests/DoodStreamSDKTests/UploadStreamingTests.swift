import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import DoodStreamSDK

@Suite("Upload Streaming & Sanitization Tests")
struct UploadStreamingTests {
    @Test("Streams local file > 64 KiB into temp file, sanitizes multipart headers, and cleans up temp file")
    func fileURLStreamingAndCleanup() async throws {
        let payloadSize = MultipartFileBuilder.chunkSize + 1_234
        let payload = Data((0..<payloadSize).map { UInt8($0 % 251) })
        let tempSource = FileManager.default.temporaryDirectory
            .appendingPathComponent("doodstream-src-\(UUID().uuidString).bin")
        try payload.write(to: tempSource)
        defer { try? FileManager.default.removeItem(at: tempSource) }

        let (client, transport, _) = try makeTestClient(apiKey: "key+with&special#chars")
        transport.enqueueGet(try TestFixtures.response(fixture: "upload_server.json"))
        transport.enqueuePost(try TestFixtures.response(fixture: "upload_local_file.json"))

        let result = try await client.upload.uploadFile(
            at: tempSource,
            folderId: "7\r\nInjected: yes",
            fileName: "a\\b\"c\r\n\u{0007}.mp4",
            contentType: "video/mp4\r\nX-Evil: 1"
        )
        #expect(result.fileCode == "xxx")
        #expect(transport.recordedPosts.count == 1)

        let post = transport.recordedPosts[0]
        #expect(post.isReplayable == true)
        #expect(post.uploadURL.absoluteString == "https://xxx.cloudatacdn.com/upload/01?key%2Bwith%26special%23chars")
        // Verify temp file was deleted after upload finished
        #expect(!FileManager.default.fileExists(atPath: post.tempFileURL.path))

        let bodyString = String(decoding: post.bodyBytes, as: UTF8.self)
        #expect(bodyString.contains("filename=\"a\\\\b\\\"c.mp4\""))
        #expect(bodyString.contains("Content-Type: video/mp4X-Evil: 1"))
        #expect(!bodyString.contains("Content-Type: video/mp4\r\nX-Evil"))
        #expect(bodyString.contains("7Injected: yes"))
        #expect(post.bodyBytes.range(of: payload) != nil)
    }

    @Test("Non-replayable InputStream upload is never retried on 429 or 5xx")
    func nonReplayableStreamNotRetried() async throws {
        let (client, transport, sleeper) = try makeTestClient()
        transport.enqueueGet(try TestFixtures.response(fixture: "upload_server.json"))
        transport.enqueuePost(try TestFixtures.response(fixture: "error_rate_limit_429_string_status.json", statusCode: 429))

        do {
            _ = try await client.upload.uploadFile(
                stream: InputStream(data: Data("stream-bytes".utf8)),
                fileName: "live.mp4"
            )
            Issue.record("Expected rateLimit error")
        } catch let error as DoodStreamError {
            guard case .rateLimit = error else { Issue.record("Unexpected: \(error)"); return }
        }

        #expect(transport.recordedPosts.count == 1)
        #expect(transport.recordedPosts[0].isReplayable == false)
        #expect(sleeper.delays.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: transport.recordedPosts[0].tempFileURL.path))
    }

    @Test("Replayable streamFactory reuses uploadServerUrl on 429 retry and never retries on 5xx")
    func replayableStreamFactoryRetry() async throws {
        let (client, transport, sleeper) = try makeTestClient()
        let factoryCalls = CallCounter()
        let payload = Data("replayable-payload".utf8)

        transport.enqueueGet(try TestFixtures.response(fixture: "upload_server.json"))
        transport.enqueuePost(
            HttpResponse(statusCode: 429, body: "{\"status\":\"429\",\"msg\":\"Too Many Requests\"}", retryAfter: 2.0),
            try TestFixtures.response(fixture: "upload_local_file.json")
        )

        let uploaded = try await client.upload.uploadFile(
            fileName: "replay.mp4",
            streamFactory: {
                factoryCalls.increment()
                return InputStream(data: payload)
            }
        )
        #expect(uploaded.fileCode == "xxx")
        #expect(transport.recordedGets.count == 1) // uploadServerUrl fetched once and reused
        #expect(transport.recordedPosts.count == 2)
        #expect(factoryCalls.count == 2)
        #expect(sleeper.delays == [2.0])

        // 5xx must NOT retry even for replayable streamFactory
        transport.enqueueGet(try TestFixtures.response(fixture: "upload_server.json"))
        transport.enqueuePost(try TestFixtures.response(fixture: "upload_cdn_html_error.txt", statusCode: 502))
        do {
            _ = try await client.upload.uploadFile(
                fileName: "fail.mp4",
                streamFactory: { InputStream(data: payload) }
            )
            Issue.record("Expected 502 api error")
        } catch let error as DoodStreamError {
            if case let .api(code, _, _, _, _) = error {
                #expect(code == 502)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        #expect(transport.recordedPosts.count == 3)
    }

    @Test("NoRedirectDelegate refuses automatic redirect following")
    func noRedirectDelegateReturnsNil() async throws {
        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let url = try #require(URL(string: "https://cdn.example/upload"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 307, httpVersion: "HTTP/1.1", headerFields: nil))
        let task = session.dataTask(with: url)
        defer { task.cancel() }

        let captureBox = RequestCaptureBox(initial: URLRequest(url: url))
        delegate.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: url)) { request in
            captureBox.set(request)
        }
        #expect(captureBox.request == nil)
    }
}
