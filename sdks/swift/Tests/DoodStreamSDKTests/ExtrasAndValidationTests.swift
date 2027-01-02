import Foundation
import Testing
@testable import DoodStreamSDK

@Suite("ExtrasService & Validation Tests")
struct ExtrasAndValidationTests {
    @Test("ExtrasService extracts codes, rewrites mirror origins, and builds poster/subtitle URLs")
    func extrasHappyPaths() throws {
        let extras = try ExtrasService(embedBaseUrl: "https://dood.so/")
        #expect(extras.embedBaseUrl == "https://dood.so")
        #expect(try extras.extractFileCode("abc123") == "abc123")
        #expect(try extras.extractFileCode("/e/abc123") == "abc123")
        #expect(try extras.extractFileCode("https://dood.re/e/abc123") == "abc123")
        #expect(try extras.extractFileCode("//dood.to/e/abc123") == "abc123")

        let splash = try extras.buildRemoteSplashUrl(
            fileCodeOrEmbedPath: "https://dood.re/e/abc123",
            posterUrl: "https://img.example/poster.jpg"
        )
        #expect(splash == "https://dood.so/e/abc123?c_poster=https%3A%2F%2Fimg.example%2Fposter.jpg")

        let subs = try extras.buildRemoteSubtitlesUrl(
            fileCodeOrEmbedPath: "abc123",
            subtitles: [
                SubtitleTrack(fileUrl: "https://subs.example/en.vtt", label: "English"),
                SubtitleTrack(fileUrl: "https://subs.example/ar.vtt", label: "Arabic")
            ]
        )
        #expect(subs == "https://dood.so/e/abc123?c1_file=https%3A%2F%2Fsubs.example%2Fen.vtt&c1_label=English&c2_file=https%3A%2F%2Fsubs.example%2Far.vtt&c2_label=Arabic")

        let jsonSubs = try extras.buildRemoteSubtitleJsonUrl(
            fileCodeOrEmbedPath: "/e/abc123",
            subtitleJsonUrl: "https://subs.example/tracks.json"
        )
        #expect(jsonSubs == "https://dood.so/e/abc123?subtitle_json=https%3A%2F%2Fsubs.example%2Ftracks.json")

        let combined = try extras.buildEmbedUrl(
            fileCodeOrEmbedPath: "abc 123".replacingOccurrences(of: " ", with: ""),
            options: EmbedUrlOptions(
                posterUrl: "https://img.example/p.jpg",
                subtitleJsonUrl: "https://subs.example/t.json"
            )
        )
        #expect(combined == "https://dood.so/e/abc123?c_poster=https%3A%2F%2Fimg.example%2Fp.jpg&subtitle_json=https%3A%2F%2Fsubs.example%2Ft.json")
    }

    @Test("ExtrasService rejects internal whitespace, query/fragment, extra segments, non-/e/, and conflicting options")
    func extrasRejections() throws {
        let extras = try ExtrasService()
        let invalidInputs = [
            "",
            "   ",
            "abc 123",
            "abc\t123",
            "abc123?",
            "abc123#",
            "https://dood.re/e/abc123?c_poster=1",
            "https://dood.re/e/abc123#frag",
            "https://dood.re/d/abc123",
            "https://dood.re/e/abc123/extra",
            "/d/abc123",
            "/e/",
            "ftp://dood.re/e/abc123"
        ]
        for input in invalidInputs {
            do {
                _ = try extras.extractFileCode(input)
                Issue.record("Expected validation error for \(input)")
            } catch let error as DoodStreamError {
                guard case .validation = error else { Issue.record("Unexpected: \(error)"); return }
            }
        }

        // Simultaneous subtitles and subtitleJsonUrl rejected
        do {
            _ = try extras.buildEmbedUrl(
                fileCodeOrEmbedPath: "abc123",
                options: EmbedUrlOptions(
                    subtitles: [SubtitleTrack(fileUrl: "https://example.com/a.vtt", label: "EN")],
                    subtitleJsonUrl: "https://example.com/tracks.json"
                )
            )
            Issue.record("Expected validation error for simultaneous subtitles + subtitleJsonUrl")
        } catch let error as DoodStreamError {
            guard case .validation = error else { Issue.record("Unexpected: \(error)"); return }
        }

        // Empty subtitles list rejected
        do {
            _ = try extras.buildRemoteSubtitlesUrl(fileCodeOrEmbedPath: "abc123", subtitles: [])
            Issue.record("Expected validation error for empty subtitles")
        } catch let error as DoodStreamError {
            guard case .validation = error else { Issue.record("Unexpected: \(error)"); return }
        }
    }

    @Test("created filter validates strict Gregorian calendar timestamps and non-negative minutes")
    func createdFilterValidation() throws {
        #expect(try Validation.validateCreatedFilter("0") == "0")
        #expect(try Validation.validateCreatedFilter("120") == "120")
        #expect(try Validation.validateCreatedFilter("2024-02-29 23:59:59") == "2024-02-29 23:59:59")

        let invalid = [
            "-1",
            "2025-02-29 12:00:00", // non-leap year
            "2024-13-01 00:00:00", // month 13
            "2024-02-30 00:00:00", // Feb 30
            "2024-05-10 24:00:00", // hour 24
            "2024-05-10 12:60:00", // minute 60
            "2024-05-10 12:00:60", // second 60
            "2024/05/10 12:00:00"
        ]
        for value in invalid {
            do {
                _ = try Validation.validateCreatedFilter(value)
                Issue.record("Expected validation error for created=\(value)")
            } catch let error as DoodStreamError {
                guard case .validation = error else { Issue.record("Unexpected: \(error)"); return }
            }
        }
    }

    @Test("Config and service parameter validation rejects invalid inputs")
    func configAndParameterValidation() async throws {
        do { _ = try DoodStreamConfig(apiKey: "   "); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", baseUrl: "ftp://example.com"); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", baseUrl: "https://doodapi.co/api?foo=1"); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", baseUrl: "https://doodapi.co/api#frag"); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", embedBaseUrl: "https://dood.so?"); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", embedBaseUrl: "https://dood.so#"); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", requestTimeout: 0); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamConfig(apiKey: "k", uploadTimeout: .nan); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }

        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(try TestFixtures.response(fixture: "dmca_list.json"))
        _ = try await client.account.getDmcaList(perPage: 500)
        #expect(transport.recordedGets.first?.queryValue("per_page") == "500")
        do { _ = try await client.account.getDmcaList(perPage: 0); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try await client.files.list(perPage: 201); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try await client.files.list(page: 0); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try await client.files.checkStatus(fileCodes: []); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try await client.remoteUpload.performActions(); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try await client.account.getStats(fromDate: "2025-02-29"); Issue.record() } catch let error as DoodStreamError { guard case .validation = error else { Issue.record("Unexpected: \(error)"); return } }
    }
}
