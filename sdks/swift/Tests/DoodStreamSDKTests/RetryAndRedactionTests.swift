import Foundation
import Testing
@testable import DoodStreamSDK

@Suite("Retry, Rate Limiter, and Redaction Tests")
struct RetryAndRedactionTests {
    @Test("Read GETs retry on 5xx and 429; mutating GETs retry only on 429")
    func retryMatrix() async throws {
        let limiter = CountingRateLimiter()
        let (client, transport, sleeper) = try makeTestClient(rateLimiter: limiter)

        // Idempotent read GET retries on 502 then succeeds
        transport.enqueueGet(
            HttpResponse(statusCode: 502, body: "Bad Gateway"),
            try TestFixtures.response(fixture: "account_info.json")
        )
        _ = try await client.account.getInfo()
        #expect(transport.recordedGets.count == 2)
        #expect(sleeper.delays.count == 1)
        #expect(limiter.count == 2)

        // Mutating GET does NOT retry on 500
        transport.enqueueGet(
            HttpResponse(statusCode: 500, body: "{\"status\":500,\"msg\":\"Boom\"}"),
            try TestFixtures.response(fixture: "folder_create.json")
        )
        do {
            _ = try await client.folders.create(name: "X")
            Issue.record("Expected 500 api error")
        } catch let error as DoodStreamError {
            if case let .api(code, _, _, _, _) = error {
                #expect(code == 500)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }
        #expect(transport.recordedGets.count == 3)
        #expect(limiter.count == 3)

        // Mutating GET DOES retry on 429 (API-level envelope)
        transport.enqueueGet(
            try TestFixtures.response(fixture: "error_rate_limit_429_string_status.json", statusCode: 200, retryAfter: 1.5),
            try TestFixtures.response(fixture: "folder_rename.json")
        )
        #expect(try await client.folders.rename(folderId: "1", name: "Y") == true)
        #expect(transport.recordedGets.count == 5)
        #expect(sleeper.delays.last == 1.5)
        #expect(limiter.count == 5)
    }

    @Test("Contradictory non-2xx envelopes respect {401, 403, 404, 429} override allowlist")
    func contradictoryNon2xxEnvelopes() async throws {
        let nonRetryableCases: [(Int, Int)] = [
            (401, 500),
            (403, 500),
            (404, 500),
            (302, 500),
            (429, 401),
            (429, 403),
            (429, 404),
            (500, 403),
            (200, 500)
        ]

        for (httpStatus, bodyStatus) in nonRetryableCases {
            let (client, transport, _) = try makeTestClient()
            transport.enqueueGet(
                HttpResponse(statusCode: httpStatus, body: "{\"status\":\(bodyStatus),\"msg\":\"err\"}"),
                try TestFixtures.response(fixture: "account_info.json")
            )
            do {
                _ = try await client.account.getInfo()
                Issue.record("Expected error for HTTP \(httpStatus) + body \(bodyStatus)")
            } catch {}
            #expect(transport.recordedGets.count == 1, "HTTP \(httpStatus) + body \(bodyStatus) must NOT be retried")
        }

        // Non-2xx HTTP 500 with body 429 IS retried (429 is in override allowlist)
        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(
            HttpResponse(statusCode: 500, body: "{\"status\":429,\"msg\":\"Slow down\"}"),
            try TestFixtures.response(fixture: "account_info.json")
        )
        _ = try await client.account.getInfo()
        #expect(transport.recordedGets.count == 2)
    }

    @Test("Retry-After guards NaN, Inf, -Inf, negative, non-ASCII, overflow, and IMF-fixdate")
    func retryAfterEdgeCases() {
        let now: Int64 = 1_700_000_000_000 // 2023-11-14T22:13:20Z
        #expect(ApiKeyRedactor.parseRetryAfter("NaN", nowEpochMillis: now, maxRetryAfter: 60) == nil)
        #expect(ApiKeyRedactor.parseRetryAfter("Inf", nowEpochMillis: now, maxRetryAfter: 60) == nil)
        #expect(ApiKeyRedactor.parseRetryAfter("Infinity", nowEpochMillis: now, maxRetryAfter: 60) == nil)
        #expect(ApiKeyRedactor.parseRetryAfter("-Infinity", nowEpochMillis: now, maxRetryAfter: 60) == nil)
        #expect(ApiKeyRedactor.parseRetryAfter("-5", nowEpochMillis: now, maxRetryAfter: 60) == 0)
        #expect(ApiKeyRedactor.parseRetryAfter("١٢", nowEpochMillis: now, maxRetryAfter: 60) == nil) // Arabic-Indic digits
        #expect(ApiKeyRedactor.parseRetryAfter("1e999", nowEpochMillis: now, maxRetryAfter: 60) == 60)
        #expect(ApiKeyRedactor.parseRetryAfter("120", nowEpochMillis: now, maxRetryAfter: 45) == 45)
        #expect(ApiKeyRedactor.parseRetryAfter("2.5", nowEpochMillis: now, maxRetryAfter: 60) == 2.5)
        // IMF-fixdate 10 seconds ahead
        #expect(ApiKeyRedactor.parseRetryAfter("Tue, 14 Nov 2023 22:13:30 GMT", nowEpochMillis: now, maxRetryAfter: 60) == 10.0)
        // IMF-fixdate in the past clamps to 0
        #expect(ApiKeyRedactor.parseRetryAfter("Tue, 14 Nov 2023 22:13:00 GMT", nowEpochMillis: now, maxRetryAfter: 60) == 0)
        // Invalid calendar date returns nil
        #expect(ApiKeyRedactor.parseRetryAfter("Tue, 31 Feb 2023 22:13:30 GMT", nowEpochMillis: now, maxRetryAfter: 60) == nil)
    }

    @Test("API key redaction protects config, client, services, transports, JSON, query, and bare URLs")
    func redactionRules() throws {
        let secret = "super-secret-key-999"
        let (client, _, _) = try makeTestClient(apiKey: secret)
        let urlTransport = URLSessionTransport(config: client.config)
        let retryingTransport = RetryingHttpTransport(inner: urlTransport, retryPolicy: .default)

        let descriptions = [
            client.config.description,
            client.config.debugDescription,
            client.description,
            client.debugDescription,
            client.account.description,
            client.upload.description,
            client.remoteUpload.description,
            client.folders.description,
            client.files.description,
            client.extras.description,
            urlTransport.description,
            retryingTransport.description
        ]
        for desc in descriptions {
            #expect(!desc.contains(secret))
        }

        // JSON preserves closing quote
        let jsonIn = "{\"api_key\":\"my\\\"val\",\"key\":\"other\",\"ok\":true}"
        #expect(ApiKeyRedactor.redact(jsonIn) == "{\"api_key\":\"[REDACTED]\",\"key\":\"[REDACTED]\",\"ok\":true}")

        // Bare ?{api_key} preserves '&', leaves ?page=1 and ?key=[REDACTED] intact
        #expect(ApiKeyRedactor.redact("https://cdn.example/upload?mysecret&foo=1") == "https://cdn.example/upload?[REDACTED]&foo=1")
        #expect(ApiKeyRedactor.redact("https://doodapi.co/api/file/list?page=1&key=abc123") == "https://doodapi.co/api/file/list?page=1&key=[REDACTED]")
        #expect(ApiKeyRedactor.redact("https://doodapi.co/api/file/list?key=[REDACTED]") == "https://doodapi.co/api/file/list?key=[REDACTED]")

        // Snippet redacts BEFORE truncating
        let longBody = "prefix " + String(repeating: "x", count: 10) + " api_key=verysecretvalue " + String(repeating: "y", count: 100)
        let snippet = ApiKeyRedactor.createSnippet(longBody, apiKey: "verysecretvalue", maxLength: 40)
        #expect(!snippet.contains("verysecretvalue"))
        #expect(snippet.contains("[REDACTED]"))
        #expect(snippet == "prefix xxxxxxxxxx api_key=[REDACTED] yyy...")
    }
}
