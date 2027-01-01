using System.Net;
using System.Text;
using DoodStream.Sdk.Domain;
using Microsoft.Extensions.DependencyInjection;

namespace DoodStream.Sdk.Tests;

public sealed class ContractTests
{
    private const string TestApiKey = "test_secret_api_key_12345";

    private static DoodStreamClient CreateClient(StubHttpMessageHandler handler, Action<DoodStreamConfig>? configure = null)
    {
        var config = new DoodStreamConfig(TestApiKey)
        {
            RetryPolicy = RetryPolicy.None
        };
        configure?.Invoke(config);
        return new DoodStreamClient(config, handler, new FakeClock());
    }

    private static Dictionary<string, string> ParseRawQuery(Uri uri)
    {
        var dict = new Dictionary<string, string>(StringComparer.Ordinal);
        var query = uri.Query.TrimStart('?');
        if (string.IsNullOrEmpty(query))
        {
            return dict;
        }

        foreach (var pair in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var idx = pair.IndexOf('=');
            if (idx < 0)
            {
                dict[pair] = string.Empty;
            }
            else
            {
                dict[pair[..idx]] = pair[(idx + 1)..];
            }
        }

        return dict;
    }

    [Fact]
    public void ConfigDefaults_MatchSpecification()
    {
        var config = new DoodStreamConfig(TestApiKey);

        Assert.Equal("https://doodapi.co/api", config.BaseUrl);
        Assert.Equal("https://dood.so", config.EmbedBaseUrl);
        Assert.Equal(TimeSpan.FromSeconds(30), config.Timeout);
        Assert.Equal(TimeSpan.FromMinutes(10), config.UploadTimeout);
        Assert.Equal(3, config.RetryPolicy.MaxRetries);
        Assert.Equal(TimeSpan.FromMilliseconds(500), config.RetryPolicy.BaseDelay);
        Assert.Null(config.RateLimiter);
    }

    [Fact]
    public async Task AccountInfo_HappyFixture_ParsesNormalizedModel()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json(Fixtures.Read("account_info.json")));
        using var client = CreateClient(handler, c => c.BaseUrl = "https://doodapi.co/api/");

        var info = await client.Account.GetInfoAsync(ct);

        var req = Assert.Single(handler.Requests);
        Assert.Equal(HttpMethod.Get, req.Method);
        Assert.Equal("https://doodapi.co/api/account/info", req.Uri.GetLeftPart(UriPartial.Path));
        Assert.Equal(TestApiKey, ParseRawQuery(req.Uri)["key"]);

        Assert.Equal("email@test.com", info.Email);
        Assert.Equal("0.00000", info.Balance);
        Assert.Equal(24186265L, info.StorageUsed);
        Assert.Equal(128824832615L, info.StorageLeft);
        Assert.False(info.IsStorageUnlimited);
        Assert.Equal("2025-10-24 21:00:00", info.PremiumExpire);
    }

    [Fact]
    public async Task AccountInfo_PremiumTypoAndStringStorage_ParsesNormalizedModel()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ =>
            StubHttpMessageHandler.Json(Fixtures.Read("account_info_premium_typo_and_string_storage.json")));
        using var client = CreateClient(handler);

        var info = await client.Account.GetInfoAsync(ct);

        Assert.Equal(24186265L, info.StorageUsed);
        Assert.Equal(128824832615L, info.StorageLeft);
        Assert.False(info.IsStorageUnlimited);
        Assert.Equal("2025-10-24 21:00:00", info.PremiumExpire);
    }

    [Fact]
    public async Task AccountInfo_UnlimitedStorage_SetsFlagAndNullBytes()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ =>
            StubHttpMessageHandler.Json(Fixtures.Read("account_info_unlimited_storage.json")));
        using var client = CreateClient(handler);

        var info = await client.Account.GetInfoAsync(ct);

        Assert.Equal("12.50000", info.Balance);
        Assert.Null(info.StorageLeft);
        Assert.True(info.IsStorageUnlimited);
        Assert.Equal("2027-12-31 23:59:59", info.PremiumExpire);
    }

    [Fact]
    public async Task AccountInfo_PremiumExpireFallback_UsesStandardSpelling()
    {
        var ct = TestContext.Current.CancellationToken;
        const string json = """
            {
              "msg": "OK",
              "server_time": "2027-01-01 00:00:00",
              "status": 200,
              "result": {
                "email": "a@b.com",
                "balance": "1.00000",
                "storage_used": 10,
                "storage_left": 20,
                "premium_expire": "2028-01-01 00:00:00"
              }
            }
            """;
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json(json));
        using var client = CreateClient(handler);

        var info = await client.Account.GetInfoAsync(ct);

        Assert.Equal("2028-01-01 00:00:00", info.PremiumExpire);
    }

    [Fact]
    public async Task AccountStats_HappyAndEmptyObject_NormalizesCorrectly()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("account_stats.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("account_stats_empty_object.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("account_stats.json")));
        using var client = CreateClient(handler);

        var stats = await client.Account.GetStatsAsync(last: 7, fromDate: "2017-08-11", toDate: "2017-08-12", cancellationToken: ct);
        var empty = await client.Account.GetStatsAsync(cancellationToken: ct);
        _ = await client.Account.GetStatsAsync(new DateOnly(2027, 1, 5), new DateOnly(2027, 1, 10), ct);

        var first = handler.Requests[0];
        Assert.Equal("/api/account/stats", first.Uri.AbsolutePath);
        var query = ParseRawQuery(first.Uri);
        Assert.Equal("7", query["last"]);
        Assert.Equal("2017-08-11", query["from_date"]);
        Assert.Equal("2017-08-12", query["to_date"]);

        var dateOnlyQuery = ParseRawQuery(handler.Requests[2].Uri);
        Assert.Equal("2027-01-05", dateOnlyQuery["from_date"]);
        Assert.Equal("2027-01-10", dateOnlyQuery["to_date"]);

        Assert.Equal(2, stats.Count);
        Assert.Equal("0.00000", stats[0].ProfitViews);
        Assert.Equal(0L, stats[0].Downloads);
        Assert.Equal(0L, stats[0].Views);
        Assert.Equal("2017-08-11", stats[0].Day);
        Assert.Equal("0.00000", stats[0].ProfitTotal);
        Assert.Equal("2017-08-12", stats[1].Day);

        Assert.Empty(empty);
    }

    [Fact]
    public async Task DmcaList_HappyFixture_ParsesAndFormatsQuery()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json(Fixtures.Read("dmca_list.json")));
        using var client = CreateClient(handler);

        var items = await client.Account.GetDmcaListAsync(perPage: 100, page: 2, cancellationToken: ct);

        var req = Assert.Single(handler.Requests);
        Assert.Equal("/api/dmca/list", req.Uri.AbsolutePath);
        var query = ParseRawQuery(req.Uri);
        Assert.Equal("100", query["per_page"]);
        Assert.Equal("2", query["page"]);

        var item = Assert.Single(items);
        Assert.Equal("2017-08-11 04:30:07", item.ReportedOn);
        Assert.Equal("yyy", item.ProtectedDownload);
        Assert.Equal("zzz", item.ProtectedEmbed);
        Assert.Equal("xxx", item.FileCode);
        Assert.Equal("0", item.FolderId);
        Assert.Equal("2017-08-11 05:00:07", item.DisabledOn);
    }

    [Fact]
    public async Task UploadServerAndClone_ParseFixturesAndQueryParams()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_server.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_clone.json")));
        using var client = CreateClient(handler);

        var server = await client.Upload.GetUploadServerAsync(ct);
        var cloned = await client.Upload.CloneFileAsync("xxx", folderId: "42", cancellationToken: ct);

        Assert.Equal("/api/upload/server", handler.Requests[0].Uri.AbsolutePath);
        Assert.Equal("https://xxx.cloudatacdn.com/upload/01", server.Url);

        var cloneReq = handler.Requests[1];
        Assert.Equal("/api/file/clone", cloneReq.Uri.AbsolutePath);
        var query = ParseRawQuery(cloneReq.Uri);
        Assert.Equal("xxx", query["file_code"]);
        Assert.Equal("42", query["fld_id"]);

        Assert.Equal("https://dood.la/e/xxx", cloned.EmbedUrl);
        Assert.Equal("https://dood.la/d/xxx", cloned.DownloadUrl);
        Assert.Equal("https://dood.la/d/yyy", cloned.ProtectedDownload);
        Assert.Equal("https://dood.la/e/zzz", cloned.ProtectedEmbed);
        Assert.Equal("xxx", cloned.FileCode);
    }

    [Fact]
    public async Task RemoteUpload_AllFiveOperationsAndConvenienceHelpers_Work()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_add.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_list.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_status.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_slots.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_actions.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_actions.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_actions.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_actions.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_actions.json")));
        using var client = CreateClient(handler);

        var added = await client.RemoteUpload.AddAsync("https://example.com/v.mp4?a=1&b=2", folderId: "9", newTitle: "My Video & Clip", cancellationToken: ct);
        var list = await client.RemoteUpload.ListAsync(ct);
        var status = await client.RemoteUpload.GetStatusAsync("hjsnr087johj", ct);
        var slots = await client.RemoteUpload.GetSlotsAsync(ct);
        var action = await client.RemoteUpload.PerformActionsAsync(new RemoteUploadActionsOptions(RestartErrors: true, ClearErrors: false), ct);
        var restarted = await client.RemoteUpload.RestartErrorsAsync(ct);
        await client.RemoteUpload.ClearErrorsAsync(ct);
        await client.RemoteUpload.ClearAllAsync(ct);
        await client.RemoteUpload.DeleteTransferAsync("code123", ct);

        Assert.Equal("/api/upload/url", handler.Requests[0].Uri.AbsolutePath);
        var addQuery = ParseRawQuery(handler.Requests[0].Uri);
        Assert.Equal(Uri.EscapeDataString("https://example.com/v.mp4?a=1&b=2"), addQuery["url"]);
        Assert.Equal("9", addQuery["fld_id"]);
        Assert.Equal(Uri.EscapeDataString("My Video & Clip"), addQuery["new_title"]);

        Assert.Equal("98zukoh5jqiw", added.FileCode);
        Assert.Equal(string.Empty, added.NewTitle);
        Assert.Equal(100L, added.TotalSlots);
        Assert.Equal(0L, added.UsedSlots);

        Assert.Equal("/api/urlupload/list", handler.Requests[1].Uri.AbsolutePath);
        var listItem = Assert.Single(list);
        Assert.Equal(0L, listItem.BytesTotal);
        Assert.Equal("2017-08-11 04:30:07", listItem.Created);
        Assert.Equal("https://dropbox.com/hukbasd7k3fd", listItem.RemoteUrl);
        Assert.Equal("working", listItem.Status);
        Assert.Equal("98zukoh5jqiw", listItem.FileCode);
        Assert.Equal(0L, listItem.BytesDownloaded);
        Assert.Equal("0", listItem.FolderId);

        Assert.Equal("/api/urlupload/status", handler.Requests[2].Uri.AbsolutePath);
        Assert.Equal("hjsnr087johj", ParseRawQuery(handler.Requests[2].Uri)["file_code"]);
        Assert.Equal("hjsnr087johj", Assert.Single(status).FileCode);

        Assert.Equal("/api/urlupload/slots", handler.Requests[3].Uri.AbsolutePath);
        Assert.Equal(100L, slots.TotalSlots);
        Assert.Equal(10L, slots.UsedSlots);

        Assert.Equal("/api/urlupload/actions", handler.Requests[4].Uri.AbsolutePath);
        var actQuery = ParseRawQuery(handler.Requests[4].Uri);
        Assert.Equal("1", actQuery["restart_errors"]);
        Assert.Equal("0", actQuery["clear_errors"]);
        Assert.Equal("Errors restarted", action.Msg);
        Assert.Equal(200, action.Status);
        Assert.Equal("2017-08-11 04:30:07", action.ServerTime);

        Assert.Equal("1", ParseRawQuery(handler.Requests[5].Uri)["restart_errors"]);
        Assert.Equal("Errors restarted", restarted.Msg);
        Assert.Equal("1", ParseRawQuery(handler.Requests[6].Uri)["clear_errors"]);
        Assert.Equal("1", ParseRawQuery(handler.Requests[7].Uri)["clear_all"]);
        Assert.Equal("code123", ParseRawQuery(handler.Requests[8].Uri)["delete_code"]);
    }

    [Fact]
    public async Task Folders_AllThreeOperationsAndQuirks_ParseCorrectly()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("folder_create.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("folder_rename.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("folder_rename_string_true.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("folder_list.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("folder_list_only_folders_missing_files.json")));
        using var client = CreateClient(handler);

        var created = await client.Folders.CreateAsync("My Folder & More", parentId: "12", cancellationToken: ct);
        var renamedBool = await client.Folders.RenameAsync("123", "Renamed", ct);
        var renamedString = await client.Folders.RenameAsync("123", "Renamed 2", ct);
        var fullList = await client.Folders.ListAsync(cancellationToken: ct);
        var foldersOnly = await client.Folders.ListAsync("123", onlyFolders: true, cancellationToken: ct);

        Assert.Equal("/api/folder/create", handler.Requests[0].Uri.AbsolutePath);
        var createQuery = ParseRawQuery(handler.Requests[0].Uri);
        Assert.Equal(Uri.EscapeDataString("My Folder & More"), createQuery["name"]);
        Assert.Equal("12", createQuery["parent_id"]);
        Assert.Equal("1234567", created.FolderId);

        Assert.Equal("/api/folder/rename", handler.Requests[1].Uri.AbsolutePath);
        Assert.True(renamedBool);
        Assert.True(renamedString);

        Assert.Equal("/api/folder/list", handler.Requests[3].Uri.AbsolutePath);
        Assert.Equal("0", ParseRawQuery(handler.Requests[3].Uri)["fld_id"]);
        var folder = Assert.Single(fullList.Folders);
        Assert.Equal("Folder name", folder.Name);
        Assert.Equal("67299gduj3", folder.Code);
        Assert.Equal("123", folder.FolderId);
        var file = Assert.Single(fullList.Files);
        Assert.True(file.IsPublic);
        Assert.True(file.CanPlay);
        Assert.Equal(1234L, file.Length);
        Assert.Equal(1L, file.Views);

        var onlyFoldersQuery = ParseRawQuery(handler.Requests[4].Uri);
        Assert.Equal("123", onlyFoldersQuery["fld_id"]);
        Assert.Equal("1", onlyFoldersQuery["only_folders"]);
        Assert.Single(foldersOnly.Folders);
        Assert.Empty(foldersOnly.Files);
    }

    [Fact]
    public async Task Files_AllSevenOperationsAndQuirks_ParseCorrectly()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_list.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_list_public_field.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_check.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_info.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_image.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_rename.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("file_move.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("search_videos.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("search_videos_live_array.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("search_videos_doc_string_true.json")),
            _ => StubHttpMessageHandler.Json("""{"msg":"OK","status":200,"result":{}}"""),
            _ => StubHttpMessageHandler.Json("""{"msg":"OK","status":200,"result":""}"""));
        using var client = CreateClient(handler);

        var list1 = await client.Files.ListAsync(page: 1, perPage: 200, folderId: "0", created: "2027-01-01 00:00:00", cancellationToken: ct);
        var list2 = await client.Files.ListAsync(created: 60, cancellationToken: ct);
        var check = await client.Files.CheckStatusAsync(["xxx", "yyy"], ct);
        var info = await client.Files.GetInfoAsync("xxx", ct);
        var images = await client.Files.GetImagesAsync(["xxx"], ct);
        var renamed = await client.Files.RenameAsync("xxx", "New Title", ct);
        var moved = await client.Files.MoveAsync("xxx", "0", ct);
        var search1 = await client.Files.SearchAsync("test file + & more", ct);
        var search2 = await client.Files.SearchAsync("live", ct);
        var searchStringTrue = await client.Files.SearchAsync("quirk", ct);
        var searchObj = await client.Files.SearchAsync("obj", ct);
        var searchEmpty = await client.Files.SearchAsync("empty", ct);

        var listQuery = ParseRawQuery(handler.Requests[0].Uri);
        Assert.Equal("/api/file/list", handler.Requests[0].Uri.AbsolutePath);
        Assert.Equal("1", listQuery["page"]);
        Assert.Equal("200", listQuery["per_page"]);
        Assert.Equal("0", listQuery["fld_id"]);
        Assert.Equal(Uri.EscapeDataString("2027-01-01 00:00:00"), listQuery["created"]);
        Assert.Equal(1L, list1.TotalPages);
        Assert.Equal(1L, list1.ResultsTotal);
        Assert.Equal(1L, list1.Results);
        Assert.True(Assert.Single(list1.Files).IsPublic);

        Assert.Equal("60", ParseRawQuery(handler.Requests[1].Uri)["created"]);
        Assert.Equal(2, list2.Files.Count);
        Assert.True(list2.Files[0].IsPublic);
        Assert.False(list2.Files[1].IsPublic);
        Assert.False(list2.Files[1].CanPlay);

        Assert.Equal("/api/file/check", handler.Requests[2].Uri.AbsolutePath);
        Assert.Equal(Uri.EscapeDataString("xxx,yyy"), ParseRawQuery(handler.Requests[2].Uri)["file_code"]);
        Assert.Equal("Active", Assert.Single(check).Status);
        Assert.Equal("xxx", check[0].FileCode);

        Assert.Equal("/api/file/info", handler.Requests[3].Uri.AbsolutePath);
        var infoItem = Assert.Single(info);
        Assert.Equal(200, infoItem.Status);
        Assert.Equal("xxx", infoItem.FileCode);
        Assert.True(infoItem.CanPlay);
        Assert.Equal(123456L, infoItem.Size);
        Assert.Equal(0L, infoItem.Views);
        Assert.Equal(123456L, infoItem.Length);
        Assert.Null(infoItem.LastView);
        Assert.Equal("/e/yyy", infoItem.ProtectedEmbed);
        Assert.Equal("/d/zzz", infoItem.ProtectedDownload);
        Assert.Equal("test_file", infoItem.Title);

        Assert.Equal("/api/file/image", handler.Requests[4].Uri.AbsolutePath);
        var img = Assert.Single(images);
        Assert.Equal(200, img.Status);
        Assert.Equal("xxx", img.FileCode);
        Assert.Equal("https://img.doodcdn.io/thumbnails/xxx.jpg", img.ThumbImg);

        Assert.Equal("/api/file/rename", handler.Requests[5].Uri.AbsolutePath);
        Assert.Equal(Uri.EscapeDataString("New Title"), ParseRawQuery(handler.Requests[5].Uri)["title"]);
        Assert.True(renamed);

        Assert.Equal("/api/file/move", handler.Requests[6].Uri.AbsolutePath);
        Assert.Equal("0", ParseRawQuery(handler.Requests[6].Uri)["fld_id"]);
        Assert.True(moved);

        Assert.Equal("/api/search/videos", handler.Requests[7].Uri.AbsolutePath);
        Assert.Equal(Uri.EscapeDataString("test file + & more"), ParseRawQuery(handler.Requests[7].Uri)["search_term"]);
        Assert.Single(search1);
        Assert.Single(search2);
        Assert.Empty(searchStringTrue);
        Assert.Empty(searchObj);
        Assert.Empty(searchEmpty);
    }

    [Fact]
    public async Task ErrorFixtures_MapToTypedExceptions()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("error_rate_limit_429_string_status.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("error_invalid_key_403.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("error_not_found_404.json")),
            _ => StubHttpMessageHandler.Json("""{"msg":"Server hiccup","server_time":"2027-01-01 00:00:00","status":500}"""));
        using var client = CreateClient(handler);

        var rateEx = await Assert.ThrowsAsync<RateLimitException>(() => client.Account.GetInfoAsync(ct));
        Assert.Equal(429, rateEx.Status);
        Assert.Contains("Too Many Requests", rateEx.Message);

        var authEx = await Assert.ThrowsAsync<AuthenticationException>(() => client.Account.GetInfoAsync(ct));
        Assert.Equal(403, authEx.Status);
        Assert.Equal("2017-08-11 04:30:07", authEx.ServerTime);

        var notFoundEx = await Assert.ThrowsAsync<NotFoundException>(() => client.Account.GetInfoAsync(ct));
        Assert.Equal(404, notFoundEx.Status);

        var apiEx = await Assert.ThrowsAsync<ApiException>(() => client.Account.GetInfoAsync(ct));
        Assert.Equal(500, apiEx.Status);
        Assert.Equal("Server hiccup", apiEx.ApiMessage);
        Assert.Equal("2027-01-01 00:00:00", apiEx.ServerTime);
    }

    [Fact]
    public async Task UploadCdnHtmlError_ThrowsApiExceptionWith502AndRedactedSnippet()
    {
        var ct = TestContext.Current.CancellationToken;
        var html = Fixtures.Read("upload_cdn_html_error.txt") + $"<!-- key={TestApiKey} -->";
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Text(html, HttpStatusCode.BadGateway));
        using var client = CreateClient(handler);

        var ex = await Assert.ThrowsAsync<ApiException>(() =>
            client.Upload.UploadToServerAsync(
                "https://node1.cloudatacdn.com/upload/01",
                () => new MemoryStream(Encoding.UTF8.GetBytes("video")),
                "clip.mp4",
                cancellationToken: ct));

        Assert.Equal(502, ex.Status);
        Assert.Contains("502 Bad Gateway", ex.Message);
        Assert.DoesNotContain(TestApiKey, ex.Message);
        Assert.DoesNotContain(TestApiKey, ex.RawBodySnippet ?? string.Empty);
    }

    [Fact]
    public async Task MissingEnvelopeStatusOnHttp200_ThrowsAuthOrApiException()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json("""{"msg":"Invalid key"}"""),
            _ => StubHttpMessageHandler.Json("""{"msg":"Wrong auth"}"""),
            _ => StubHttpMessageHandler.Json("{}"),
            _ => StubHttpMessageHandler.Json($$"""{"msg":"bad {{TestApiKey}}"}"""));
        using var client = CreateClient(handler);

        await Assert.ThrowsAsync<AuthenticationException>(() => client.Account.GetInfoAsync(ct));
        await Assert.ThrowsAsync<AuthenticationException>(() => client.Account.GetInfoAsync(ct));

        var emptyEx = await Assert.ThrowsAsync<ApiException>(() => client.Account.GetStatsAsync(cancellationToken: ct));
        Assert.Equal(200, emptyEx.Status);

        var redactedEx = await Assert.ThrowsAsync<ApiException>(() => client.RemoteUpload.RestartErrorsAsync(ct));
        Assert.DoesNotContain(TestApiKey, redactedEx.Message);
        Assert.DoesNotContain(TestApiKey, redactedEx.RawBodySnippet ?? string.Empty);
    }

    [Theory]
    [InlineData("""{"msg":"OK","status":200,"result":"unexpected"}""")]
    [InlineData("""{"msg":"OK","status":200,"result":{"foo":"bar"}}""")]
    [InlineData("""{"msg":"OK","status":200,"result":true}""")]
    public async Task ParseSearchVideos_RejectsUnexpectedShapes(string body)
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json(body));
        using var client = CreateClient(handler);

        await Assert.ThrowsAsync<ApiException>(() => client.Files.SearchAsync("q", ct));
    }

    [Theory]
    [InlineData("""{"msg":"OK","status":200,"result":"unexpected"}""")]
    [InlineData("""{"msg":"OK","status":200,"result":{"foo":"bar"}}""")]
    public async Task ParseAccountStats_RejectsUnexpectedShapes(string body)
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json(body));
        using var client = CreateClient(handler);

        await Assert.ThrowsAsync<ApiException>(() => client.Account.GetStatsAsync(cancellationToken: ct));
    }

    [Theory]
    [InlineData("dmca")]
    [InlineData("remote_list")]
    [InlineData("file_status")]
    [InlineData("file_info")]
    [InlineData("file_image")]
    public async Task ListParsers_RejectUnexpectedNonArrayResult(string parser)
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json("""{"msg":"OK","status":200,"result":{"bad":1}}"""));
        using var client = CreateClient(handler);

        Task act = parser switch
        {
            "dmca" => client.Account.GetDmcaListAsync(cancellationToken: ct),
            "remote_list" => client.RemoteUpload.ListAsync(ct),
            "file_status" => client.Files.CheckStatusAsync(["abc"], ct),
            "file_info" => client.Files.GetInfoAsync(["abc"], ct),
            "file_image" => client.Files.GetImagesAsync(["abc"], ct),
            _ => throw new ArgumentOutOfRangeException(nameof(parser))
        };

        await Assert.ThrowsAsync<ApiException>(() => act);
    }

    [Fact]
    public async Task AddDoodStream_RegistersClientViaHttpClientFactory()
    {
        var ct = TestContext.Current.CancellationToken;
        var stubHandler = new StubHttpMessageHandler(_ => StubHttpMessageHandler.Json(Fixtures.Read("account_info.json")));
        var services = new ServiceCollection();
        services.AddDoodStream(cfg =>
        {
            cfg.ApiKey = TestApiKey;
            cfg.BaseUrl = "https://custom.dood.example/api/";
            cfg.UserAgent = "DoodStreamTest/1.0";
        });
        services.ConfigureAll<Microsoft.Extensions.Http.HttpClientFactoryOptions>(options =>
        {
            options.HttpMessageHandlerBuilderActions.Add(builder => builder.PrimaryHandler = stubHandler);
        });

        await using var provider = services.BuildServiceProvider();
        using var client = provider.GetRequiredService<DoodStreamClient>();

        var info = await client.Account.GetInfoAsync(ct);

        Assert.Equal("email@test.com", info.Email);
        var req = Assert.Single(stubHandler.Requests);
        Assert.Equal("https://custom.dood.example/api/account/info", req.Uri.GetLeftPart(UriPartial.Path));
        Assert.NotNull(req.UserAgents);
        Assert.Contains("DoodStreamTest/1.0", req.UserAgents!);
    }
}
