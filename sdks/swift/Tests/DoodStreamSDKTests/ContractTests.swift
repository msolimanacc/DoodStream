import Foundation
import Testing
@testable import DoodStreamSDK

@Suite("Contract & Fixture Tests")
struct ContractTests {
    @Test("All 33 canonical fixtures exist in spec/fixtures/manifest.json")
    func allManifestFixturesExist() throws {
        let manifestURL = TestFixtures.fixturesDirectory.appendingPathComponent("manifest.json")
        let manifestText = String(decoding: try Data(contentsOf: manifestURL), as: UTF8.self)
        let root = try #require(JSONValue.parse(manifestText)?.objectValue)
        let fixtures = try #require(root["fixtures"]?.arrayValue)
        #expect(fixtures.count == 33)
        for entry in fixtures {
            let fileName = try #require(entry.objectValue?["file"]?.stringValue)
            let url = TestFixtures.fixturesDirectory.appendingPathComponent(fileName)
            #expect(FileManager.default.fileExists(atPath: url.path), "Missing fixture: \(fileName)")
        }
    }

    @Test("Account fixtures: account_info, premium typo, unlimited storage, stats, dmca")
    func accountFixtures() async throws {
        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(
            try TestFixtures.response(fixture: "account_info.json"),
            try TestFixtures.response(fixture: "account_info_premium_typo_and_string_storage.json"),
            try TestFixtures.response(fixture: "account_info_unlimited_storage.json"),
            try TestFixtures.response(fixture: "account_stats.json"),
            try TestFixtures.response(fixture: "account_stats_empty_object.json"),
            try TestFixtures.response(fixture: "dmca_list.json")
        )

        let info1 = try await client.account.getInfo()
        #expect(info1.email == "email@test.com")
        #expect(info1.balance == "0.00000")
        #expect(info1.storageUsed == 24_186_265)
        #expect(info1.storageLeft == 128_824_832_615)
        #expect(info1.isStorageUnlimited == false)
        #expect(info1.premiumExpire == "2025-10-24 21:00:00")

        let info2 = try await client.account.getInfo()
        #expect(info2.storageLeft == 128_824_832_615)
        #expect(info2.isStorageUnlimited == false)

        let info3 = try await client.account.getInfo()
        #expect(info3.balance == "12.50000")
        #expect(info3.storageLeft == nil)
        #expect(info3.isStorageUnlimited == true)
        #expect(info3.premiumExpire == "2027-12-31 23:59:59")

        let stats = try await client.account.getStats(last: 7, fromDate: "2017-08-01", toDate: "2017-08-12")
        #expect(stats.count == 2)
        #expect(stats[0].day == "2017-08-11")
        #expect(stats[0].profitTotal == "0.00000")

        let emptyStats = try await client.account.getStats()
        #expect(emptyStats.isEmpty)

        let dmca = try await client.account.getDmcaList(perPage: 50, page: 1)
        #expect(dmca.count == 1)
        #expect(dmca[0].fileCode == "xxx")
        #expect(dmca[0].folderId == "0")
        #expect(dmca[0].protectedDownload == "yyy")

        #expect(transport.recordedGets.count == 6)
        #expect(transport.recordedGets.allSatisfy { $0.isIdempotent })
        #expect(transport.recordedGets[3].queryValue("from_date") == "2017-08-01")
        #expect(transport.recordedGets[3].queryValue("to_date") == "2017-08-12")
        #expect(transport.recordedGets[5].queryValue("per_page") == "50")
    }

    @Test("account/info premim_expire falls back to premium_expire when missing, null, or empty string")
    func premiumExpireFallback() throws {
        let missing = HttpResponse(
            statusCode: 200,
            body: "{\"status\":200,\"msg\":\"OK\",\"result\":{\"email\":\"a@b.c\",\"balance\":\"0\",\"storage_used\":\"0\",\"storage_left\":0,\"premium_expire\":\"2028-01-01 00:00:00\"}}"
        )
        let nullTypo = HttpResponse(
            statusCode: 200,
            body: "{\"status\":200,\"msg\":\"OK\",\"result\":{\"email\":\"a@b.c\",\"balance\":\"0\",\"storage_used\":\"0\",\"storage_left\":0,\"premim_expire\":null,\"premium_expire\":\"2028-02-02 00:00:00\"}}"
        )
        let emptyTypo = HttpResponse(
            statusCode: 200,
            body: "{\"status\":200,\"msg\":\"OK\",\"result\":{\"email\":\"a@b.c\",\"balance\":\"0\",\"storage_used\":\"0\",\"storage_left\":0,\"premim_expire\":\"\",\"premium_expire\":\"2028-03-03 00:00:00\"}}"
        )
        #expect(try DoodStreamJSON.parseAccountInfo(missing, apiKey: "k").premiumExpire == "2028-01-01 00:00:00")
        #expect(try DoodStreamJSON.parseAccountInfo(nullTypo, apiKey: "k").premiumExpire == "2028-02-02 00:00:00")
        #expect(try DoodStreamJSON.parseAccountInfo(emptyTypo, apiKey: "k").premiumExpire == "2028-03-03 00:00:00")
    }

    @Test("Upload and clone fixtures")
    func uploadAndCloneFixtures() async throws {
        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(
            try TestFixtures.response(fixture: "upload_server.json"),
            try TestFixtures.response(fixture: "upload_server.json"),
            try TestFixtures.response(fixture: "file_clone.json")
        )
        transport.enqueuePost(try TestFixtures.response(fixture: "upload_local_file.json"))

        let server = try await client.upload.getUploadServer()
        #expect(server.url == "https://xxx.cloudatacdn.com/upload/01")

        let uploaded = try await client.upload.uploadFile(
            fileName: "sample.mp4",
            folderId: "42",
            streamFactory: { InputStream(data: Data("hello".utf8)) }
        )
        #expect(uploaded.fileCode == "xxx")
        #expect(uploaded.size == 123_456)
        #expect(uploaded.canPlay == true)
        #expect(uploaded.protectedDownload == "https://dood.to/d/zzz")

        let cloned = try await client.upload.cloneFile(fileCode: "xxx", folderId: "99")
        #expect(cloned.fileCode == "xxx")
        #expect(cloned.protectedDownload == "https://dood.la/d/yyy")
        #expect(transport.recordedGets[0].isIdempotent == true)
        #expect(transport.recordedGets[2].isIdempotent == false)
        #expect(transport.recordedGets[2].queryValue("fld_id") == "99")
    }

    @Test("Remote upload fixtures and convenience action helpers")
    func remoteUploadFixtures() async throws {
        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(
            try TestFixtures.response(fixture: "remote_upload_add.json"),
            try TestFixtures.response(fixture: "remote_upload_list.json"),
            try TestFixtures.response(fixture: "remote_upload_status.json"),
            try TestFixtures.response(fixture: "remote_upload_slots.json"),
            try TestFixtures.response(fixture: "remote_upload_actions.json"),
            try TestFixtures.response(fixture: "remote_upload_actions.json"),
            try TestFixtures.response(fixture: "remote_upload_actions.json"),
            try TestFixtures.response(fixture: "remote_upload_actions.json")
        )

        let added = try await client.remoteUpload.add(url: "https://example.com/v.mp4", folderId: "1", newTitle: "My Video")
        #expect(added.fileCode == "98zukoh5jqiw")
        #expect(added.totalSlots == 100)
        #expect(added.usedSlots == 0)

        let list = try await client.remoteUpload.list()
        #expect(list.count == 1)
        #expect(list[0].fileCode == "98zukoh5jqiw")

        let status = try await client.remoteUpload.getStatus(fileCode: "hjsnr087johj")
        #expect(status.count == 1)
        #expect(status[0].fileCode == "hjsnr087johj")

        let slots = try await client.remoteUpload.getSlots()
        #expect(slots.totalSlots == 100)
        #expect(slots.usedSlots == 10)

        let restarted = try await client.remoteUpload.restartErrors()
        #expect(restarted.msg == "Errors restarted")
        #expect(restarted.status == 200)
        #expect(restarted.serverTime == "2017-08-11 04:30:07")

        _ = try await client.remoteUpload.clearErrors()
        _ = try await client.remoteUpload.clearAll()
        _ = try await client.remoteUpload.deleteTransfer(fileCode: "abc123")

        #expect(transport.recordedGets[0].isIdempotent == false)
        #expect(transport.recordedGets[1].isIdempotent == true)
        #expect(transport.recordedGets[2].isIdempotent == true)
        #expect(transport.recordedGets[3].isIdempotent == true)
        #expect(transport.recordedGets[4].queryValue("restart_errors") == "1")
        #expect(transport.recordedGets[5].queryValue("clear_errors") == "1")
        #expect(transport.recordedGets[6].queryValue("clear_all") == "1")
        #expect(transport.recordedGets[7].queryValue("delete_code") == "abc123")
    }

    @Test("Folder fixtures: create, rename bool/string, list full & missing files")
    func folderFixtures() async throws {
        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(
            try TestFixtures.response(fixture: "folder_create.json"),
            try TestFixtures.response(fixture: "folder_rename.json"),
            try TestFixtures.response(fixture: "folder_rename_string_true.json"),
            try TestFixtures.response(fixture: "folder_list.json"),
            try TestFixtures.response(fixture: "folder_list_only_folders_missing_files.json")
        )

        let created = try await client.folders.create(name: "Movies", parentId: "0")
        #expect(created.folderId == "1234567")

        #expect(try await client.folders.rename(folderId: "123", name: "Series") == true)
        #expect(try await client.folders.rename(folderId: "123", name: "Clips") == true)

        let contents = try await client.folders.list()
        #expect(contents.folders.count == 1)
        #expect(contents.files.count == 1)
        #expect(contents.files[0].isPublic == true)

        let onlyFolders = try await client.folders.list(folderId: "0", onlyFolders: true)
        #expect(onlyFolders.folders.count == 1)
        #expect(onlyFolders.files.isEmpty)
        #expect(transport.recordedGets[4].queryValue("only_folders") == "1")
    }

    @Test("File fixtures: list, public field, check, info, image, rename, move, search")
    func fileFixtures() async throws {
        let (client, transport, _) = try makeTestClient()
        transport.enqueueGet(
            try TestFixtures.response(fixture: "file_list.json"),
            try TestFixtures.response(fixture: "file_list_public_field.json"),
            try TestFixtures.response(fixture: "file_check.json"),
            try TestFixtures.response(fixture: "file_info.json"),
            try TestFixtures.response(fixture: "file_image.json"),
            try TestFixtures.response(fixture: "file_rename.json"),
            try TestFixtures.response(fixture: "file_move.json"),
            try TestFixtures.response(fixture: "search_videos.json"),
            try TestFixtures.response(fixture: "search_videos_live_array.json"),
            try TestFixtures.response(fixture: "search_videos_doc_string_true.json")
        )

        let page1 = try await client.files.list(page: 1, perPage: 100, folderId: "0", created: "2024-02-29 12:00:00")
        #expect(page1.totalPages == 1)
        #expect(page1.resultsTotal == 1)
        #expect(page1.files[0].isPublic == true)

        let page2 = try await client.files.list(createdMinutesAgo: 30)
        #expect(page2.files.count == 2)
        #expect(page2.files[0].isPublic == true)
        #expect(page2.files[1].isPublic == false)

        let checks = try await client.files.checkStatus(fileCodes: ["xxx", "yyy"])
        #expect(checks.count == 1)
        #expect(checks[0].status == "Active")
        #expect(transport.recordedGets[2].queryValue("file_code") == "xxx,yyy")

        let infos = try await client.files.getInfo(fileCode: "xxx")
        #expect(infos.count == 1)
        #expect(infos[0].lastView == nil)
        #expect(infos[0].protectedDownload == "/d/zzz")

        let images = try await client.files.getImages(fileCode: "xxx")
        #expect(images.count == 1)
        #expect(images[0].thumbImg == "https://img.doodcdn.io/thumbnails/xxx.jpg")

        #expect(try await client.files.rename(fileCode: "xxx", title: "New Title") == true)
        #expect(try await client.files.move(fileCode: "xxx") == true)

        let search1 = try await client.files.searchVideos(searchTerm: "test")
        #expect(search1.count == 1)
        let search2 = try await client.files.searchVideos(searchTerm: "test")
        #expect(search2.count == 1)
        let search3 = try await client.files.searchVideos(searchTerm: "empty")
        #expect(search3.isEmpty)
    }

    @Test("Error fixtures: invalid key 403, not found 404, rate limit 429 string status, HTML 502")
    func errorFixtures() throws {
        let invalidKey = try TestFixtures.response(fixture: "error_invalid_key_403.json", statusCode: 200)
        do {
            _ = try DoodStreamJSON.parseAccountInfo(invalidKey, apiKey: "secret")
            Issue.record("Expected authentication error")
        } catch let error as DoodStreamError {
            guard case let .authentication(statusCode, _, apiMessage, serverTime, _) = error else {
                Issue.record("Unexpected error: \(error)")
                return
            }
            #expect(statusCode == 403)
            #expect(apiMessage == "Invalid key")
            #expect(serverTime == "2017-08-11 04:30:07")
        }

        let notFound = try TestFixtures.response(fixture: "error_not_found_404.json", statusCode: 200)
        do {
            _ = try DoodStreamJSON.parseFileInfoList(notFound, apiKey: "secret")
            Issue.record("Expected notFound error")
        } catch let error as DoodStreamError {
            guard case let .notFound(statusCode, _, _, _, _) = error else {
                Issue.record("Unexpected error: \(error)")
                return
            }
            #expect(statusCode == 404)
        }

        let rateLimit = try TestFixtures.response(fixture: "error_rate_limit_429_string_status.json", statusCode: 200, retryAfter: 120)
        do {
            _ = try DoodStreamJSON.parseAccountInfo(rateLimit, apiKey: "secret", maxRetryAfter: 30)
            Issue.record("Expected rateLimit error")
        } catch let error as DoodStreamError {
            guard case let .rateLimit(statusCode, _, _, _, _, retryAfter) = error else {
                Issue.record("Unexpected error: \(error)")
                return
            }
            #expect(statusCode == 429)
            #expect(retryAfter == 30)
        }

        let html502 = try TestFixtures.response(fixture: "upload_cdn_html_error.txt", statusCode: 502)
        do {
            _ = try DoodStreamJSON.parseUploadedFile(html502, apiKey: "secret")
            Issue.record("Expected api error for HTML 502")
        } catch let error as DoodStreamError {
            guard case let .api(statusCode, _, _, _, snippet) = error else {
                Issue.record("Unexpected error: \(error)")
                return
            }
            #expect(statusCode == 502)
            #expect(snippet.contains("502 Bad Gateway"))
        }
    }

    @Test("Strict envelope validation: 2xx auth phrases, no auth-phrase on non-2xx, non-JSON status mapping")
    func strictEnvelopeValidation() throws {
        // HTTP 200 missing status with canonical auth phrase -> authentication
        for phrase in ["Invalid key", "INVALID API KEY", "wrong auth detected"] {
            let resp = HttpResponse(statusCode: 200, body: "{\"msg\":\"\(phrase)\"}")
            do {
                _ = try DoodStreamJSON.parseAccountInfo(resp, apiKey: "k")
                Issue.record("Expected auth error for \(phrase)")
            } catch let error as DoodStreamError {
                if case .authentication = error { } else {
                    Issue.record("Expected authentication for \(phrase), got \(error)")
                }
            }
        }

        // HTTP 200 missing status with non-canonical phrase -> api
        let nonCanonical = HttpResponse(statusCode: 200, body: "{\"msg\":\"forbidden resource\"}")
        do {
            _ = try DoodStreamJSON.parseAccountInfo(nonCanonical, apiKey: "k")
            Issue.record("Expected api error")
        } catch let error as DoodStreamError {
            if case .api = error { } else {
                Issue.record("Expected api error, got \(error)")
            }
        }

        // Non-2xx 404/500 mentioning "invalid key" / "forbidden" stays notFound / api
        let nf404 = HttpResponse(statusCode: 404, body: "{\"msg\":\"invalid key forbidden\"}")
        do {
            _ = try DoodStreamJSON.parseAccountInfo(nf404, apiKey: "k")
            Issue.record("Expected notFound")
        } catch let error as DoodStreamError {
            if case .notFound = error { } else {
                Issue.record("Expected notFound, got \(error)")
            }
        }

        let err500 = HttpResponse(statusCode: 500, body: "{\"msg\":\"wrong auth proxy crash\"}")
        do {
            _ = try DoodStreamJSON.parseAccountInfo(err500, apiKey: "k")
            Issue.record("Expected api")
        } catch let error as DoodStreamError {
            if case .api(let code, _, _, _, _) = error {
                #expect(code == 500)
            } else {
                Issue.record("Expected api 500, got \(error)")
            }
        }

        // Non-JSON 401/403/404/429 mappings
        let nonJson401 = HttpResponse(statusCode: 401, body: "Unauthorized")
        let nonJson403 = HttpResponse(statusCode: 403, body: "Forbidden")
        let nonJson404 = HttpResponse(statusCode: 404, body: "Missing")
        let nonJson429 = HttpResponse(statusCode: 429, body: "Slow down", retryAfter: 5)
        do { _ = try DoodStreamJSON.parseAccountInfo(nonJson401, apiKey: "k"); Issue.record() } catch let error as DoodStreamError { guard case .authentication = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamJSON.parseAccountInfo(nonJson403, apiKey: "k"); Issue.record() } catch let error as DoodStreamError { guard case .authentication = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamJSON.parseAccountInfo(nonJson404, apiKey: "k"); Issue.record() } catch let error as DoodStreamError { guard case .notFound = error else { Issue.record("Unexpected: \(error)"); return } }
        do { _ = try DoodStreamJSON.parseAccountInfo(nonJson429, apiKey: "k"); Issue.record() } catch let error as DoodStreamError { guard case .rateLimit = error else { Issue.record("Unexpected: \(error)"); return } }
    }

    @Test("Strict shapes reject non-empty objects and unexpected strings")
    func strictShapes() throws {
        let badStatsObj = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":{\"unexpected\":1}}")
        do {
            _ = try DoodStreamJSON.parseAccountStats(badStatsObj, apiKey: "k")
            Issue.record("Expected api error for non-empty stats object")
        } catch let error as DoodStreamError {
            guard case .api = error else { Issue.record("Unexpected: \(error)"); return }
        }

        let badStatsStr = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":\"oops\"}")
        do {
            _ = try DoodStreamJSON.parseAccountStats(badStatsStr, apiKey: "k")
            Issue.record("Expected api error for stats string")
        } catch let error as DoodStreamError {
            guard case .api = error else { Issue.record("Unexpected: \(error)"); return }
        }

        let badSearchStr = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":\"secret_leak_val\"}")
        do {
            _ = try DoodStreamJSON.parseSearchVideos(badSearchStr, apiKey: "secret_leak_val")
            Issue.record("Expected api error for unexpected search string")
        } catch let error as DoodStreamError {
            if case let .api(_, message, _, _, snippet) = error {
                #expect(!message.contains("secret_leak_val"))
                #expect(!snippet.contains("secret_leak_val"))
                #expect(snippet.contains("[REDACTED]"))
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        }

        let emptyObjSearch = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":{}}")
        #expect(try DoodStreamJSON.parseSearchVideos(emptyObjSearch, apiKey: "k").isEmpty)
        let falseStrSearch = HttpResponse(statusCode: 200, body: "{\"status\":200,\"msg\":\"OK\",\"result\":\" FALSE \"}")
        #expect(try DoodStreamJSON.parseSearchVideos(falseStrSearch, apiKey: "k").isEmpty)
    }
}
