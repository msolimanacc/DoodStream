package io.github.msolimanacc.doodstream

import io.github.msolimanacc.doodstream.domain.ApiException
import io.github.msolimanacc.doodstream.domain.AuthenticationException
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.NotFoundException
import io.github.msolimanacc.doodstream.domain.RateLimitException
import io.github.msolimanacc.doodstream.domain.RetryPolicy
import kotlinx.coroutines.test.runTest
import kotlinx.io.Buffer
import kotlinx.io.writeString
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds

class ContractTest {

    private fun clientWith(
        policy: RetryPolicy = RetryPolicy.NONE,
        getHandler: suspend (RecordedGet) -> HttpResponse = { error("Unexpected GET ${it.path}") },
        postHandler: suspend (RecordedPost) -> HttpResponse = { error("Unexpected POST ${it.absoluteUrl}") },
    ): Pair<DoodStreamClient, MockHttpTransport> {
        val mock = MockHttpTransport(getHandler = getHandler, postHandler = postHandler)
        val client = DoodStreamClient(
            DoodStreamConfig(
                apiKey = TEST_API_KEY,
                retryPolicy = policy,
                transport = mock,
                sleeper = { },
                randomProvider = { 0.0 },
            ),
        )
        return client to mock
    }

    @Test
    fun accountInfoStandardAndQuirks() = runTest {
        val (c1, m1) = clientWith(getHandler = { okResponse(readFixture("account_info.json")) })
        val info1 = c1.account.getInfo()
        assertEquals("/account/info", m1.recordedGets.single().path)
        assertTrue(m1.recordedGets.single().isIdempotent)
        assertEquals("email@test.com", info1.email)
        assertEquals("0.00000", info1.balance)
        assertEquals(24186265L, info1.storageUsed)
        assertEquals(128824832615L, info1.storageLeft)
        assertFalse(info1.isStorageUnlimited)
        assertEquals("2025-10-24 21:00:00", info1.premiumExpire)

        val (c2, _) = clientWith(getHandler = { okResponse(readFixture("account_info_premium_typo_and_string_storage.json")) })
        val info2 = c2.account.getInfo()
        assertEquals(128824832615L, info2.storageLeft)
        assertFalse(info2.isStorageUnlimited)
        assertEquals("2025-10-24 21:00:00", info2.premiumExpire)

        val (c3, _) = clientWith(getHandler = { okResponse(readFixture("account_info_unlimited_storage.json")) })
        val info3 = c3.account.getInfo()
        assertEquals("12.50000", info3.balance)
        assertNull(info3.storageLeft)
        assertTrue(info3.isStorageUnlimited)
        assertEquals("2027-12-31 23:59:59", info3.premiumExpire)
    }

    @Test
    fun accountInfoPremimExpireEmptyFallsBackToPremiumExpire() = runTest {
        val body = """
            {"msg":"OK","server_time":"2026-01-01 00:00:00","status":200,"result":{
              "email":"a@b.com","balance":"1.00000","storage_used":"10","storage_left":20,
              "premim_expire":"","premium_expire":"2028-05-06 07:08:09"
            }}
        """.trimIndent()
        val (client, _) = clientWith(getHandler = { okResponse(body) })
        val info = client.account.getInfo()
        assertEquals("2028-05-06 07:08:09", info.premiumExpire)

        val bodyMissing = """
            {"msg":"OK","status":200,"result":{
              "email":"a@b.com","balance":"1.00000","storage_used":"10","storage_left":20,
              "premium_expire":"2029-01-02 03:04:05"
            }}
        """.trimIndent()
        val (client2, _) = clientWith(getHandler = { okResponse(bodyMissing) })
        assertEquals("2029-01-02 03:04:05", client2.account.getInfo().premiumExpire)

        val bodyBothEmpty = """
            {"msg":"OK","status":200,"result":{
              "email":"a@b.com","balance":"1.00000","storage_used":"10","storage_left":20,
              "premim_expire":"","premium_expire":""
            }}
        """.trimIndent()
        val (client3, _) = clientWith(getHandler = { okResponse(bodyBothEmpty) })
        assertNull(client3.account.getInfo().premiumExpire)
    }

    @Test
    fun accountStatsFixturesAndStrictShape() = runTest {
        val (c1, m1) = clientWith(getHandler = { okResponse(readFixture("account_stats.json")) })
        val stats = c1.account.getStats(last = 7, fromDate = "2017-08-11", toDate = "2017-08-12")
        assertEquals("/account/stats", m1.recordedGets.single().path)
        assertEquals("7", m1.recordedGets.single().query["last"])
        assertEquals("2017-08-11", m1.recordedGets.single().query["from_date"])
        assertEquals("2017-08-12", m1.recordedGets.single().query["to_date"])
        assertEquals(2, stats.size)
        assertEquals("2017-08-11", stats[0].day)
        assertEquals(0L, stats[0].views)
        assertEquals("0.00000", stats[0].profitTotal)

        val (c2, _) = clientWith(getHandler = { okResponse(readFixture("account_stats_empty_object.json")) })
        assertEquals(emptyList(), c2.account.getStats())

        val (c3, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":{"unexpected":1}}""")
        })
        assertFailsWith<ApiException> { c3.account.getStats() }

        val (c4, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":"bad"}""")
        })
        assertFailsWith<ApiException> { c4.account.getStats() }
    }

    @Test
    fun dmcaListFixtureAndStrictShape() = runTest {
        val (c1, m1) = clientWith(getHandler = { okResponse(readFixture("dmca_list.json")) })
        val items = c1.account.getDmcaList(perPage = 100, page = 2)
        assertEquals("/dmca/list", m1.recordedGets.single().path)
        assertEquals("100", m1.recordedGets.single().query["per_page"])
        assertEquals("2", m1.recordedGets.single().query["page"])
        assertEquals(1, items.size)
        assertEquals("xxx", items[0].fileCode)
        assertEquals("0", items[0].folderId)
        assertEquals("yyy", items[0].protectedDownload)

        val (c2, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":{}}""")
        })
        assertFailsWith<ApiException> { c2.account.getDmcaList() }
    }

    @Test
    fun uploadAndCloneFixtures() = runTest {
        val (c1, m1) = clientWith(
            getHandler = { req ->
                when (req.path) {
                    "/upload/server" -> okResponse(readFixture("upload_server.json"))
                    "/file/clone" -> okResponse(readFixture("file_clone.json"))
                    else -> error("Unexpected GET ${req.path}")
                }
            },
            postHandler = { okResponse(readFixture("upload_local_file.json")) },
        )

        val server = c1.upload.getUploadServer()
        assertEquals("https://xxx.cloudatacdn.com/upload/01", server.url)
        assertTrue(m1.recordedGets[0].isIdempotent)

        val src = Buffer().apply { writeString("hello") }
        val uploaded = c1.upload.uploadFile(source = src, fileName = "demo.mp4", folderId = "42")
        assertEquals("xxx", uploaded.fileCode)
        assertEquals(123456L, uploaded.size)
        assertEquals(123456L, uploaded.length)
        assertTrue(uploaded.canPlay)
        assertEquals("https://dood.to/d/zzz", uploaded.protectedDownload)
        assertEquals("https://xxx.cloudatacdn.com/upload/01?$TEST_API_KEY", m1.recordedPosts.single().absoluteUrl)
        assertEquals(TEST_API_KEY, m1.recordedPosts.single().fields["api_key"])
        assertEquals("42", m1.recordedPosts.single().fields["fld_id"])

        val cloned = c1.upload.cloneFile(fileCode = "abc123", folderId = "7")
        assertEquals("xxx", cloned.fileCode)
        assertEquals("https://dood.la/d/yyy", cloned.protectedDownload)
        assertEquals("/file/clone", m1.recordedGets[2].path)
        assertFalse(m1.recordedGets[2].isIdempotent)
        assertEquals("abc123", m1.recordedGets[2].query["file_code"])
        assertEquals("7", m1.recordedGets[2].query["fld_id"])
    }

    @Test
    fun remoteUploadAll5OperationsAndHelpers() = runTest {
        val (client, mock) = clientWith(getHandler = { req ->
            when (req.path) {
                "/upload/url" -> okResponse(readFixture("remote_upload_add.json"))
                "/urlupload/list" -> okResponse(readFixture("remote_upload_list.json"))
                "/urlupload/status" -> okResponse(readFixture("remote_upload_status.json"))
                "/urlupload/slots" -> okResponse(readFixture("remote_upload_slots.json"))
                "/urlupload/actions" -> okResponse(readFixture("remote_upload_actions.json"))
                else -> error("Unexpected GET ${req.path}")
            }
        })

        val added = client.remoteUpload.add("https://example.com/video.mp4", folderId = "9", newTitle = "Clip")
        assertEquals("98zukoh5jqiw", added.fileCode)
        assertEquals(100L, added.totalSlots)
        assertEquals(0L, added.usedSlots)
        assertFalse(mock.recordedGets[0].isIdempotent)

        val list = client.remoteUpload.list()
        assertEquals(1, list.size)
        assertEquals("98zukoh5jqiw", list[0].fileCode)
        assertEquals("0", list[0].folderId)
        assertTrue(mock.recordedGets[1].isIdempotent)

        val status = client.remoteUpload.getStatus("hjsnr087johj")
        assertEquals(1, status.size)
        assertEquals("hjsnr087johj", status[0].fileCode)
        assertTrue(mock.recordedGets[2].isIdempotent)

        val slots = client.remoteUpload.getSlots()
        assertEquals(100L, slots.totalSlots)
        assertEquals(10L, slots.usedSlots)
        assertTrue(mock.recordedGets[3].isIdempotent)

        val act1 = client.remoteUpload.restartErrors()
        assertEquals("Errors restarted", act1.msg)
        assertEquals(200, act1.status)
        assertEquals("2017-08-11 04:30:07", act1.serverTime)
        assertFalse(mock.recordedGets[4].isIdempotent)
        assertEquals("1", mock.recordedGets[4].query["restart_errors"])

        client.remoteUpload.clearErrors()
        assertEquals("1", mock.recordedGets[5].query["clear_errors"])
        client.remoteUpload.clearAll()
        assertEquals("1", mock.recordedGets[6].query["clear_all"])
        client.remoteUpload.deleteTransfer("del123")
        assertEquals("del123", mock.recordedGets[7].query["delete_code"])
    }

    @Test
    fun folderAll3OperationsAndQuirks() = runTest {
        var renameCall = 0
        var listCall = 0
        val (client, mock) = clientWith(getHandler = { req ->
            when (req.path) {
                "/folder/create" -> okResponse(readFixture("folder_create.json"))
                "/folder/rename" -> okResponse(
                    if (renameCall++ == 0) readFixture("folder_rename.json")
                    else readFixture("folder_rename_string_true.json"),
                )
                "/folder/list" -> okResponse(
                    if (listCall++ == 0) readFixture("folder_list.json")
                    else readFixture("folder_list_only_folders_missing_files.json"),
                )
                else -> error("Unexpected GET ${req.path}")
            }
        })

        val created = client.folders.create("Movies", parentId = "5")
        assertEquals("1234567", created.folderId)
        assertFalse(mock.recordedGets[0].isIdempotent)
        assertEquals("5", mock.recordedGets[0].query["parent_id"])

        assertTrue(client.folders.rename("123", "Series"))
        assertTrue(client.folders.rename("123", "Series 2"))
        assertFalse(mock.recordedGets[1].isIdempotent)

        val full = client.folders.list()
        assertEquals("0", mock.recordedGets[3].query["fld_id"])
        assertTrue(mock.recordedGets[3].isIdempotent)
        assertEquals(1, full.folders.size)
        assertEquals(1, full.files.size)
        assertTrue(full.files[0].isPublic)
        assertTrue(full.files[0].canPlay)

        val onlyFolders = client.folders.list(folderId = "123", onlyFolders = true)
        assertEquals("1", mock.recordedGets[4].query["only_folders"])
        assertEquals(1, onlyFolders.folders.size)
        assertEquals(emptyList(), onlyFolders.files)
    }

    @Test
    fun fileAll7OperationsAndSearchQuirks() = runTest {
        var listCall = 0
        var searchCall = 0
        val (client, mock) = clientWith(getHandler = { req ->
            when (req.path) {
                "/file/list" -> okResponse(
                    if (listCall++ == 0) readFixture("file_list.json")
                    else readFixture("file_list_public_field.json"),
                )
                "/file/check" -> okResponse(readFixture("file_check.json"))
                "/file/info" -> okResponse(readFixture("file_info.json"))
                "/file/image" -> okResponse(readFixture("file_image.json"))
                "/file/rename" -> okResponse(readFixture("file_rename.json"))
                "/file/move" -> okResponse(readFixture("file_move.json"))
                "/search/videos" -> okResponse(
                    when (searchCall++) {
                        0 -> readFixture("search_videos.json")
                        1 -> readFixture("search_videos_live_array.json")
                        else -> readFixture("search_videos_doc_string_true.json")
                    },
                )
                else -> error("Unexpected GET ${req.path}")
            }
        })

        val p1 = client.files.list(page = 1, perPage = 50, folderId = "0", created = "2026-01-01 00:00:00")
        assertEquals(1, p1.totalPages)
        assertEquals(1L, p1.resultsTotal)
        assertEquals(1, p1.results)
        assertTrue(p1.files[0].isPublic)
        assertTrue(mock.recordedGets[0].isIdempotent)

        val p2 = client.files.list(createdMinutesAgo = 60)
        assertEquals("60", mock.recordedGets[1].query["created"])
        assertEquals(2, p2.files.size)
        assertTrue(p2.files[0].isPublic)
        assertFalse(p2.files[1].isPublic)
        assertFalse(p2.files[1].canPlay)

        val status = client.files.checkStatus(listOf("aaa", "bbb"))
        assertEquals("aaa,bbb", mock.recordedGets[2].query["file_code"])
        assertEquals("Active", status.single().status)

        val info = client.files.getInfo("xxx")
        assertNull(info.single().lastView)
        assertEquals("/d/zzz", info.single().protectedDownload)
        assertEquals(123456L, info.single().size)

        val imgs = client.files.getImages(listOf("xxx", "yyy"))
        assertEquals("xxx,yyy", mock.recordedGets[4].query["file_code"])
        assertEquals("https://img.doodcdn.io/thumbnails/xxx.jpg", imgs.single().thumbImg)

        assertTrue(client.files.rename("xxx", "New Title"))
        assertFalse(mock.recordedGets[5].isIdempotent)

        assertTrue(client.files.move("xxx"))
        assertEquals("0", mock.recordedGets[6].query["fld_id"])
        assertFalse(mock.recordedGets[6].isIdempotent)

        assertEquals(1, client.files.searchVideos("test").size)
        assertEquals(1, client.files.searchVideos("test").size)
        assertEquals(emptyList(), client.files.searchVideos("test"))
    }

    @Test
    fun searchVideosStrictShapeRejectsUnexpectedNonEmptyValues() = runTest {
        val (c1, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":"unexpected error key=$TEST_API_KEY"}""")
        })
        val err1 = assertFailsWith<ApiException> { c1.files.searchVideos("q") }
        assertFalse(err1.message!!.contains(TEST_API_KEY))
        assertTrue(err1.message!!.contains("[REDACTED]"))

        val (c2, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":{"bad":"value"}}""")
        })
        assertFailsWith<ApiException> { c2.files.searchVideos("q") }

        val (c3, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":"  FALSE  "}""")
        })
        assertEquals(emptyList(), c3.files.searchVideos("q"))

        val (c4, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":{}}""")
        })
        assertEquals(emptyList(), c4.files.searchVideos("q"))

        val (c5, _) = clientWith(getHandler = {
            okResponse("""{"msg":"OK","status":200,"result":""}""")
        })
        assertEquals(emptyList(), c5.files.searchVideos("q"))
    }

    @Test
    fun errorFixturesAndEnvelopeStatusPrecedence() = runTest {
        val (c403, _) = clientWith(getHandler = { okResponse(readFixture("error_invalid_key_403.json")) })
        val authErr = assertFailsWith<AuthenticationException> { c403.account.getInfo() }
        assertEquals(403, authErr.statusCode)

        val (c404, _) = clientWith(getHandler = { okResponse(readFixture("error_not_found_404.json")) })
        val notFound = assertFailsWith<NotFoundException> { c404.files.getInfo("nope") }
        assertEquals(404, notFound.statusCode)

        val (c429, _) = clientWith(getHandler = { okResponse(readFixture("error_rate_limit_429_string_status.json")) })
        val rateLimit = assertFailsWith<RateLimitException> { c429.account.getInfo() }
        assertEquals(429, rateLimit.statusCode)

        // HTTP 429 + body status 500 MUST stay RateLimitException (500 is NOT in override allowlist)
        val (cHttp429Body500, _) = clientWith(getHandler = {
            HttpResponse(statusCode = 429, body = """{"msg":"Server busy","status":500}""", retryAfter = 3.seconds)
        })
        val rl2 = assertFailsWith<RateLimitException> { cHttp429Body500.account.getInfo() }
        assertEquals(429, rl2.statusCode)
        assertEquals(3.seconds, rl2.retryAfter)

        // Non-2xx (302) with JSON status 200 MUST throw ApiException(302)
        val (c302, _) = clientWith(getHandler = {
            HttpResponse(statusCode = 302, body = """{"msg":"OK","status":200,"result":{}}""")
        })
        val e302 = assertFailsWith<ApiException> { c302.account.getInfo() }
        assertEquals(302, e302.statusCode)

        // Non-2xx (500) with body status "429" maps to RateLimitException and IS retried
        var attempts = 0
        val (c500Body429, _) = clientWith(
            policy = RetryPolicy(maxRetries = 1, baseDelay = 0.seconds, jitterFactor = 0.0),
            getHandler = {
                attempts++
                if (attempts == 1) {
                    HttpResponse(statusCode = 500, body = readFixture("error_rate_limit_429_string_status.json"))
                } else {
                    okResponse(readFixture("account_info.json"))
                }
            },
        )
        assertEquals("email@test.com", c500Body429.account.getInfo().email)
        assertEquals(2, attempts)

        // Missing/null status on HTTP 200: ONLY canonical 3 phrases map to AuthenticationException
        val (cAuthPhrase, _) = clientWith(getHandler = {
            okResponse("""{"msg":"Wrong auth token"}""")
        })
        assertFailsWith<AuthenticationException> { cAuthPhrase.account.getInfo() }

        val (cOtherMissing, _) = clientWith(getHandler = {
            okResponse("""{"msg":"Forbidden by WAF"}""")
        })
        val eMissing = assertFailsWith<ApiException> { cOtherMissing.account.getInfo() }
        assertFalse(eMissing is AuthenticationException)

        // Do NOT run auth-phrase matching on non-2xx statuses (404/500)
        val (c404Phrase, _) = clientWith(getHandler = {
            HttpResponse(statusCode = 404, body = """{"msg":"Invalid key endpoint not found"}""")
        })
        assertFailsWith<NotFoundException> { c404Phrase.account.getInfo() }

        val (c500Phrase, _) = clientWith(getHandler = {
            HttpResponse(statusCode = 500, body = """{"msg":"Invalid api key while querying db"}""")
        })
        val e500 = assertFailsWith<ApiException> { c500Phrase.account.getInfo() }
        assertFalse(e500 is AuthenticationException)
        assertEquals(500, e500.statusCode)
    }

    @Test
    fun nonJsonErrorMappingsAndCdnHtml502Fixture() = runTest {
        val html502 = readFixture("upload_cdn_html_error.txt")
        val (c502, _) = clientWith(
            getHandler = { okResponse(readFixture("upload_server.json")) },
            postHandler = { HttpResponse(statusCode = 502, body = html502) },
        )
        val err502 = assertFailsWith<ApiException> {
            c502.upload.uploadFile(Buffer().apply { writeString("x") }, "clip.mp4")
        }
        assertEquals(502, err502.statusCode)
        assertTrue(err502.responseSnippet.contains("502 Bad Gateway"))

        val (c401, _) = clientWith(getHandler = { HttpResponse(statusCode = 401, body = "<html>Unauthorized</html>") })
        assertFailsWith<AuthenticationException> { c401.account.getInfo() }

        val (c403, _) = clientWith(getHandler = { HttpResponse(statusCode = 403, body = "Forbidden") })
        assertFailsWith<AuthenticationException> { c403.account.getInfo() }

        val (c404, _) = clientWith(getHandler = { HttpResponse(statusCode = 404, body = "Not Found") })
        assertFailsWith<NotFoundException> { c404.account.getInfo() }

        val (c429, _) = clientWith(getHandler = { HttpResponse(statusCode = 429, body = "Rate limited") })
        assertFailsWith<RateLimitException> { c429.account.getInfo() }
    }
}
