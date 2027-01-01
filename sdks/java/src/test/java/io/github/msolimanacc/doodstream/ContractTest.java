package io.github.msolimanacc.doodstream;

import io.github.msolimanacc.doodstream.domain.*;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.*;

import static org.junit.jupiter.api.Assertions.*;

class ContractTest {

    private static final String API_KEY = "sk_test_contract_secret_987654";
    private static final Path FIXTURES_DIR = resolveFixturesDir();

    private static Path resolveFixturesDir() {
        Path direct = Path.of("../../spec/fixtures");
        if (Files.isDirectory(direct)) {
            return direct;
        }
        Path fromRoot = Path.of("spec/fixtures");
        if (Files.isDirectory(fromRoot)) {
            return fromRoot;
        }
        throw new IllegalStateException("Could not locate spec/fixtures directory from " + Path.of("").toAbsolutePath());
    }

    private static String fixture(String name) {
        try {
            return Files.readString(FIXTURES_DIR.resolve(name), StandardCharsets.UTF_8);
        } catch (IOException e) {
            throw new UncheckedIOExceptionWrapper(e);
        }
    }

    private static final class UncheckedIOExceptionWrapper extends RuntimeException {
        UncheckedIOExceptionWrapper(IOException cause) {
            super(cause);
        }
    }

    private static final class StubTransport implements HttpTransport {
        final Deque<HttpResponse> queue = new ArrayDeque<>();
        final List<RecordedCall> calls = new ArrayList<>();

        record RecordedCall(String method, String target, Map<String, String> params, boolean idempotent, MultipartFilePart filePart) {}

        StubTransport enqueue(int status, String body) {
            queue.addLast(new HttpResponse(status, body));
            return this;
        }

        @Override
        public HttpResponse get(String path, Map<String, String> query, boolean idempotent) {
            calls.add(new RecordedCall("GET", path, query == null ? Map.of() : Map.copyOf(query), idempotent, null));
            assertFalse(queue.isEmpty(), "Unexpected GET " + path);
            return queue.removeFirst();
        }

        @Override
        public HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart) {
            calls.add(new RecordedCall("POST", absoluteUrl, fields == null ? Map.of() : Map.copyOf(fields), false, filePart));
            assertFalse(queue.isEmpty(), "Unexpected POST " + absoluteUrl);
            return queue.removeFirst();
        }
    }

    private static DoodStreamClient clientWith(StubTransport transport) {
        return new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .httpTransport(transport)
                .retryPolicy(RetryPolicy.NO_RETRY)
                .build());
    }

    @Test
    void loadsAll33CanonicalFixtures() {
        List<String> files = List.of(
                "account_info.json",
                "account_info_premium_typo_and_string_storage.json",
                "account_info_unlimited_storage.json",
                "account_stats.json",
                "account_stats_empty_object.json",
                "dmca_list.json",
                "error_invalid_key_403.json",
                "error_not_found_404.json",
                "error_rate_limit_429_string_status.json",
                "file_check.json",
                "file_clone.json",
                "file_image.json",
                "file_info.json",
                "file_list.json",
                "file_list_public_field.json",
                "file_move.json",
                "file_rename.json",
                "folder_create.json",
                "folder_list.json",
                "folder_list_only_folders_missing_files.json",
                "folder_rename.json",
                "folder_rename_string_true.json",
                "remote_upload_actions.json",
                "remote_upload_add.json",
                "remote_upload_list.json",
                "remote_upload_slots.json",
                "remote_upload_status.json",
                "search_videos.json",
                "search_videos_doc_string_true.json",
                "search_videos_live_array.json",
                "upload_cdn_html_error.txt",
                "upload_local_file.json",
                "upload_server.json"
        );
        assertEquals(33, files.size());
        for (String name : files) {
            assertTrue(Files.exists(FIXTURES_DIR.resolve(name)), "Missing fixture: " + name);
        }
    }

    @Test
    void accountServiceParsesAllAccountFixturesIncludingQuirks() {
        StubTransport stub = new StubTransport()
                .enqueue(200, fixture("account_info.json"))
                .enqueue(200, fixture("account_info_premium_typo_and_string_storage.json"))
                .enqueue(200, fixture("account_info_unlimited_storage.json"))
                .enqueue(200, """
                        {"msg":"OK","server_time":"2026-01-01 00:00:00","status":200,"result":{
                          "email":"a@b.com","balance":"1.00000","storage_used":"10","storage_left":20,
                          "premim_expire":"","premium_expire":"2028-05-01 12:00:00"}}
                        """)
                .enqueue(200, fixture("account_stats.json"))
                .enqueue(200, fixture("account_stats_empty_object.json"))
                .enqueue(200, fixture("dmca_list.json"));

        try (DoodStreamClient client = clientWith(stub)) {
            AccountInfo info1 = client.account().getInfo();
            assertEquals("email@test.com", info1.email());
            assertEquals("0.00000", info1.balance());
            assertEquals(24186265L, info1.storageUsed());
            assertEquals(128824832615L, info1.storageLeft());
            assertFalse(info1.isStorageUnlimited());
            assertEquals("2025-10-24 21:00:00", info1.premiumExpire());

            AccountInfo info2 = client.account().getInfo();
            assertEquals(128824832615L, info2.storageLeft());
            assertFalse(info2.isStorageUnlimited());
            assertEquals("2025-10-24 21:00:00", info2.premiumExpire());

            AccountInfo info3 = client.account().getInfo();
            assertNull(info3.storageLeft());
            assertTrue(info3.isStorageUnlimited());
            assertEquals("12.50000", info3.balance());
            assertEquals("2027-12-31 23:59:59", info3.premiumExpire());

            AccountInfo infoFallback = client.account().getInfo();
            assertEquals("2028-05-01 12:00:00", infoFallback.premiumExpire());

            List<AccountStat> stats = client.account().getStats(new AccountStatsOptions(7, "2017-08-11", "2017-08-12"));
            assertEquals(2, stats.size());
            assertEquals("2017-08-11", stats.get(0).day());
            assertEquals("0.00000", stats.get(0).profitViews());
            assertEquals("0.00000", stats.get(0).profitTotal());
            assertEquals(0L, stats.get(0).downloads());
            assertEquals(0L, stats.get(0).views());

            List<AccountStat> emptyStats = client.account().getStats();
            assertTrue(emptyStats.isEmpty());

            List<DmcaItem> dmca = client.account().getDmcaList(new PaginationOptions(10, 1));
            assertEquals(1, dmca.size());
            assertEquals("xxx", dmca.get(0).fileCode());
            assertEquals("0", dmca.get(0).folderId());
            assertEquals("yyy", dmca.get(0).protectedDownload());
            assertEquals("zzz", dmca.get(0).protectedEmbed());
            assertEquals("2017-08-11 04:30:07", dmca.get(0).reportedOn());
            assertEquals("2017-08-11 05:00:07", dmca.get(0).disabledOn());
        }
        assertEquals(Map.of("last", "7", "from_date", "2017-08-11", "to_date", "2017-08-12"), stub.calls.get(4).params());
        assertEquals(Map.of("per_page", "10", "page", "1"), stub.calls.get(6).params());
    }

    @Test
    void uploadServiceParsesAllUploadFixturesAndHtmlError() {
        StubTransport stub = new StubTransport()
                .enqueue(200, fixture("upload_server.json"))
                .enqueue(200, fixture("upload_local_file.json"))
                .enqueue(200, fixture("file_clone.json"))
                .enqueue(502, fixture("upload_cdn_html_error.txt"));

        try (DoodStreamClient client = clientWith(stub)) {
            UploadServer server = client.upload().getUploadServer();
            assertEquals("https://xxx.cloudatacdn.com/upload/01", server.url());

            MultipartFilePart part = MultipartFilePart.fromStream(
                    new ByteArrayInputStream("video".getBytes(StandardCharsets.UTF_8)),
                    "demo.mp4",
                    "video/mp4");
            List<UploadedFile> uploaded = client.upload().uploadLocalFile(server.url(), part, "42");
            assertEquals(1, uploaded.size());
            UploadedFile f = uploaded.get(0);
            assertEquals(200, f.status());
            assertEquals("xxx", f.fileCode());
            assertEquals(123456L, f.size());
            assertEquals(123456L, f.length());
            assertTrue(f.canPlay());
            assertEquals("https://dood.to/d/zzz", f.protectedDownload());
            assertEquals("https://dood.to/e/yyy", f.protectedEmbed());
            assertEquals("42", stub.calls.get(1).params().get("fld_id"));
            assertEquals(API_KEY, stub.calls.get(1).params().get("api_key"));

            ClonedFile cloned = client.upload().cloneFile("xxx", "9");
            assertEquals("xxx", cloned.fileCode());
            assertEquals("https://dood.la/d/yyy", cloned.protectedDownload());
            assertEquals("https://dood.la/e/zzz", cloned.protectedEmbed());
            assertEquals(Map.of("file_code", "xxx", "fld_id", "9"), stub.calls.get(2).params());

            ApiException cdnErr = assertThrows(ApiException.class,
                    () -> client.upload().uploadLocalFile(server.url(), part, null));
            assertEquals(502, cdnErr.status());
            assertTrue(cdnErr.bodySnippet().contains("502 Bad Gateway"));
        }
    }

    @Test
    void remoteUploadServiceParsesAllFixturesAndHelpers() {
        StubTransport stub = new StubTransport()
                .enqueue(200, fixture("remote_upload_add.json"))
                .enqueue(200, fixture("remote_upload_list.json"))
                .enqueue(200, fixture("remote_upload_status.json"))
                .enqueue(200, fixture("remote_upload_slots.json"))
                .enqueue(200, fixture("remote_upload_actions.json"))
                .enqueue(200, fixture("remote_upload_actions.json"))
                .enqueue(200, fixture("remote_upload_actions.json"))
                .enqueue(200, fixture("remote_upload_actions.json"));

        try (DoodStreamClient client = clientWith(stub)) {
            RemoteUploadAdded added = client.remoteUpload().add(
                    "https://dropbox.com/hukbasd7k3fd",
                    new AddRemoteUploadOptions("5", "My Title"));
            assertEquals("98zukoh5jqiw", added.fileCode());
            assertEquals("", added.newTitle());
            assertEquals(100L, added.totalSlots());
            assertEquals(0L, added.usedSlots());

            List<RemoteUploadItem> list = client.remoteUpload().list();
            assertEquals(1, list.size());
            assertEquals("98zukoh5jqiw", list.get(0).fileCode());
            assertEquals("0", list.get(0).folderId());
            assertEquals(0L, list.get(0).bytesTotal());
            assertEquals(0L, list.get(0).bytesDownloaded());

            List<RemoteUploadItem> status = client.remoteUpload().getStatus("hjsnr087johj");
            assertEquals("hjsnr087johj", status.get(0).fileCode());

            RemoteUploadSlots slots = client.remoteUpload().getSlots();
            assertEquals(100L, slots.totalSlots());
            assertEquals(10L, slots.usedSlots());

            RemoteUploadActionResult r1 = client.remoteUpload().restartErrors();
            assertEquals("Errors restarted", r1.msg());
            assertEquals(200, r1.status());
            assertEquals("2017-08-11 04:30:07", r1.serverTime());
            assertEquals(Map.of("restart_errors", "1"), stub.calls.get(4).params());

            client.remoteUpload().clearErrors();
            assertEquals(Map.of("clear_errors", "1"), stub.calls.get(5).params());

            client.remoteUpload().clearAll();
            assertEquals(Map.of("clear_all", "1"), stub.calls.get(6).params());

            client.remoteUpload().deleteTransfer("abc123");
            assertEquals(Map.of("delete_code", "abc123"), stub.calls.get(7).params());
        }
    }

    @Test
    void folderServiceParsesAllFixtures() {
        StubTransport stub = new StubTransport()
                .enqueue(200, fixture("folder_create.json"))
                .enqueue(200, fixture("folder_rename.json"))
                .enqueue(200, fixture("folder_rename_string_true.json"))
                .enqueue(200, fixture("folder_list.json"))
                .enqueue(200, fixture("folder_list_only_folders_missing_files.json"));

        try (DoodStreamClient client = clientWith(stub)) {
            CreatedFolder created = client.folders().create("Movies", "0");
            assertEquals("1234567", created.folderId());
            assertEquals(Map.of("name", "Movies", "parent_id", "0"), stub.calls.get(0).params());

            assertTrue(client.folders().rename("123", "Renamed"));
            assertTrue(client.folders().rename("123", "Renamed2"));

            FolderContents contents = client.folders().list("0", false);
            assertEquals(1, contents.folders().size());
            assertEquals("123", contents.folders().get(0).folderId());
            assertEquals("67299gduj3", contents.folders().get(0).code());
            assertEquals(1, contents.files().size());
            assertTrue(contents.files().get(0).isPublic());
            assertTrue(contents.files().get(0).canPlay());
            assertEquals(1234L, contents.files().get(0).length());
            assertEquals("0", stub.calls.get(3).params().get("only_folders"));

            FolderContents onlyFolders = client.folders().list("0", true);
            assertEquals(1, onlyFolders.folders().size());
            assertTrue(onlyFolders.files().isEmpty());
            assertEquals("1", stub.calls.get(4).params().get("only_folders"));
        }
    }

    @Test
    void fileServiceParsesAllFixturesAndSearchQuirks() {
        StubTransport stub = new StubTransport()
                .enqueue(200, fixture("file_list.json"))
                .enqueue(200, fixture("file_list_public_field.json"))
                .enqueue(200, fixture("file_check.json"))
                .enqueue(200, fixture("file_info.json"))
                .enqueue(200, fixture("file_image.json"))
                .enqueue(200, fixture("file_rename.json"))
                .enqueue(200, fixture("file_move.json"))
                .enqueue(200, fixture("search_videos.json"))
                .enqueue(200, fixture("search_videos_live_array.json"))
                .enqueue(200, fixture("search_videos_doc_string_true.json"));

        try (DoodStreamClient client = clientWith(stub)) {
            FileListPage p1 = client.files().list(new ListFilesOptions(1, 50, "0", "2025-01-02 03:04:05"));
            assertEquals(1L, p1.totalPages());
            assertEquals(1L, p1.resultsTotal());
            assertEquals(1L, p1.results());
            assertEquals("xxx", p1.files().get(0).fileCode());
            assertTrue(p1.files().get(0).isPublic());

            FileListPage p2 = client.files().list();
            assertEquals(2, p2.files().size());
            assertTrue(p2.files().get(0).isPublic());
            assertFalse(p2.files().get(1).isPublic());
            assertFalse(p2.files().get(1).canPlay());

            List<FileStatusItem> checked = client.files().checkStatus(List.of("xxx", "yyy"));
            assertEquals("Active", checked.get(0).status());
            assertEquals("xxx", checked.get(0).fileCode());
            assertEquals("xxx,yyy", stub.calls.get(2).params().get("file_code"));

            List<FileInfoItem> infos = client.files().getInfo("xxx");
            assertEquals("xxx", infos.get(0).fileCode());
            assertNull(infos.get(0).lastView());
            assertEquals("/d/zzz", infos.get(0).protectedDownload());
            assertEquals(123456L, infos.get(0).size());

            List<FileImageItem> imgs = client.files().getImages("xxx");
            assertEquals("https://img.doodcdn.io/thumbnails/xxx.jpg", imgs.get(0).thumbImg());

            assertTrue(client.files().rename("xxx", "New Title"));
            assertTrue(client.files().move("xxx", "0"));

            assertEquals(1, client.files().search("test").size());
            assertEquals(1, client.files().search("live").size());
            assertTrue(client.files().search("empty").isEmpty());
        }
    }

    @Test
    void mapsEnvelopeErrorFixturesAndEnforcesStrictStatusAndOverrideRules() {
        StubTransport stub = new StubTransport()
                .enqueue(200, fixture("error_rate_limit_429_string_status.json"))
                .enqueue(200, fixture("error_invalid_key_403.json"))
                .enqueue(200, fixture("error_not_found_404.json"))
                // Missing status on HTTP 200 with auth message -> AuthenticationException
                .enqueue(200, "{\"msg\":\"Invalid api key for " + API_KEY + "\"}")
                // Missing status on HTTP 200 without auth message -> ApiException with redacted snippet
                .enqueue(200, "{\"msg\":\"weird\",\"api_key\":\"" + API_KEY + "\"}")
                // HTTP 429 + body status 500 -> HTTP 429 must NOT be downgraded
                .enqueue(429, "{\"msg\":\"Rate limited\",\"status\":500}")
                // HTTP 500 + body status 403 -> allowlisted override applies
                .enqueue(500, "{\"msg\":\"Forbidden\",\"status\":403}")
                // Unfollowed HTTP 307 + body status 200 -> stays 307 (not treated as 2xx)
                .enqueue(307, "{\"msg\":\"Temporary Redirect\",\"status\":200}")
                // Unfollowed HTTP 307 + body status 403 -> allowlisted override applies
                .enqueue(307, "{\"msg\":\"Forbidden\",\"status\":403}");

        try (DoodStreamClient client = clientWith(stub)) {
            RateLimitException rl = assertThrows(RateLimitException.class, () -> client.account().getInfo());
            assertEquals(429, rl.status());

            AuthenticationException auth = assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertEquals(403, auth.status());

            NotFoundException nf = assertThrows(NotFoundException.class, () -> client.account().getInfo());
            assertEquals(404, nf.status());

            AuthenticationException missingAuth = assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertFalse(missingAuth.getMessage().contains(API_KEY));

            ApiException missingStatus = assertThrows(ApiException.class, () -> client.account().getInfo());
            assertFalse(missingStatus.getMessage().contains(API_KEY));
            assertFalse(missingStatus.bodySnippet().contains(API_KEY));
            assertTrue(missingStatus.bodySnippet().contains("[REDACTED]"));

            RateLimitException noDowngrade = assertThrows(RateLimitException.class, () -> client.account().getInfo());
            assertEquals(429, noDowngrade.status());

            AuthenticationException allowlistedOverride = assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertEquals(403, allowlistedOverride.status());

            ApiException redirectErr = assertThrows(ApiException.class, () -> client.account().getInfo());
            assertEquals(307, redirectErr.status());

            AuthenticationException redirectOverride = assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertEquals(403, redirectOverride.status());
        }
    }

    @Test
    void authFailurePhraseMatchingIsStrictAndScopedToMissingOrNullStatusOn2xx() {
        StubTransport stub = new StubTransport()
                // Canonical phrases with missing/null status on HTTP 200 -> AuthenticationException
                .enqueue(200, "{\"msg\":\"Invalid key\"}")
                .enqueue(200, "{\"msg\":\"INVALID API KEY\",\"status\":null}")
                .enqueue(200, "{\"msg\":\"wrong auth provided\"}")
                // Over-broad phrases with missing/null status on HTTP 200 -> ApiException (not AuthenticationException)
                .enqueue(200, "{\"msg\":\"unauthorized access\"}")
                .enqueue(200, "{\"msg\":\"forbidden resource\"}")
                .enqueue(200, "{\"msg\":\"missing key header\",\"status\":null}")
                // Invalid non-null status on HTTP 200 with canonical phrase -> ApiException
                .enqueue(200, "{\"msg\":\"Invalid key\",\"status\":\"bad\"}")
                // Non-auth HTTP 404 / 500 mentioning forbidden or invalid key must NOT become AuthenticationException
                .enqueue(404, "{\"msg\":\"Folder forbidden\",\"status\":404}")
                .enqueue(500, "{\"msg\":\"Upstream forbidden error\",\"status\":500}")
                .enqueue(500, "{\"msg\":\"Invalid key mentioned in proxy log\",\"status\":500}")
                // Non-2xx missing status with canonical phrase must NOT become AuthenticationException
                .enqueue(500, "{\"msg\":\"Invalid key\"}")
                // Explicit HTTP 401 and 403 with missing status MUST remain AuthenticationException
                .enqueue(401, "{\"msg\":\"Denied\"}")
                .enqueue(403, "{\"msg\":\"Denied\"}");

        try (DoodStreamClient client = clientWith(stub)) {
            assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertThrows(AuthenticationException.class, () -> client.account().getInfo());

            for (int i = 0; i < 4; i++) {
                ApiException ex = assertThrows(ApiException.class, () -> client.account().getInfo());
                assertEquals(ApiException.class, ex.getClass());
            }

            NotFoundException nf = assertThrows(NotFoundException.class, () -> client.account().getInfo());
            assertEquals(404, nf.status());

            ApiException err500a = assertThrows(ApiException.class, () -> client.account().getInfo());
            assertEquals(ApiException.class, err500a.getClass());
            assertEquals(500, err500a.status());

            ApiException err500b = assertThrows(ApiException.class, () -> client.account().getInfo());
            assertEquals(ApiException.class, err500b.getClass());
            assertEquals(500, err500b.status());

            ApiException err500Missing = assertThrows(ApiException.class, () -> client.account().getInfo());
            assertEquals(ApiException.class, err500Missing.getClass());
            assertEquals(500, err500Missing.status());

            AuthenticationException auth401 = assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertEquals(401, auth401.status());

            AuthenticationException auth403 = assertThrows(AuthenticationException.class, () -> client.account().getInfo());
            assertEquals(403, auth403.status());
        }
    }

    @Test
    void rejectsUnexpectedShapesOnSearchStatsAndListsWithRedaction() {
        StubTransport stub = new StubTransport()
                // search/videos: allowed "", "true", "false", {}, null -> []
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":\"\"}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":\" TRUE \"}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":\"false\"}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":null}")
                // search/videos: rejected arbitrary string & non-empty object
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":\"error for " + API_KEY + "\"}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{\"key\":\"" + API_KEY + "\"}}")
                // account/stats: rejected non-empty object and string
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{\"unexpected\":1}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":\"bad\"}")
                // list parsers reject non-array non-null
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}")
                .enqueue(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{}}");

        try (DoodStreamClient client = clientWith(stub)) {
            assertTrue(client.files().search("q").isEmpty());
            assertTrue(client.files().search("q").isEmpty());
            assertTrue(client.files().search("q").isEmpty());
            assertTrue(client.files().search("q").isEmpty());
            assertTrue(client.files().search("q").isEmpty());

            ApiException s1 = assertThrows(ApiException.class, () -> client.files().search("q"));
            assertFalse(s1.getMessage().contains(API_KEY));
            assertTrue(s1.getMessage().contains("[REDACTED]"));

            ApiException s2 = assertThrows(ApiException.class, () -> client.files().search("q"));
            assertFalse(s2.getMessage().contains(API_KEY));
            assertTrue(s2.bodySnippet().contains("\"key\":\"[REDACTED]\""));

            assertThrows(ApiException.class, () -> client.account().getStats());
            assertThrows(ApiException.class, () -> client.account().getStats());

            assertThrows(ApiException.class, () -> client.account().getDmcaList());
            assertThrows(ApiException.class, () -> client.remoteUpload().list());
            assertThrows(ApiException.class, () -> client.remoteUpload().getStatus("abc"));
            assertThrows(ApiException.class, () -> client.files().checkStatus("abc"));
            assertThrows(ApiException.class, () -> client.files().getInfo("abc"));
            assertThrows(ApiException.class, () -> client.files().getImages("abc"));
        }
    }
}
