import { describe, expect, it } from "vitest";
import {
  ApiError,
  AuthenticationError,
  DoodStreamClient,
  NotFoundError,
  RateLimitError,
} from "../src/index.js";
import {
  createMockFetch,
  createSequenceFetch,
  jsonResponse,
  loadFixtureManifest,
  readFixture,
} from "./test-helpers.js";

const API_KEY = "test_secret_api_key_123";

function makeClient(fixtureFile: string, status = 200, headers: Record<string, string> = {}) {
  const mock = createMockFetch(() => jsonResponse(readFixture(fixtureFile), status, headers));
  const client = new DoodStreamClient({
    apiKey: API_KEY,
    fetch: mock.fetch,
    sleeper: async () => {},
    retryPolicy: { maxRetries: 0 },
  });
  return { client, requests: mock.requests };
}

describe("contract tests — all 21 operations and all 33 canonical fixtures", () => {
  const exercisedFixtures = new Set<string>();
  const track = (file: string): string => {
    exercisedFixtures.add(file);
    return file;
  };

  it("1. account.getInfo parses account_info.json, typo/string storage, and unlimited storage", async () => {
    const happy = makeClient(track("account_info.json"));
    const info1 = await happy.client.account.getInfo();
    expect(happy.requests[0]?.url).toBe(`https://doodapi.co/api/account/info?key=${API_KEY}`);
    expect(info1).toEqual({
      email: "email@test.com",
      balance: "0.00000",
      storageUsed: 24186265,
      storageLeft: 128824832615,
      isStorageUnlimited: false,
      premiumExpire: "2025-10-24 21:00:00",
    });

    const typo = makeClient(track("account_info_premium_typo_and_string_storage.json"));
    const info2 = await typo.client.account.getInfo();
    expect(info2.storageLeft).toBe(128824832615);
    expect(info2.isStorageUnlimited).toBe(false);
    expect(info2.premiumExpire).toBe("2025-10-24 21:00:00");

    const unlimited = makeClient(track("account_info_unlimited_storage.json"));
    const info3 = await unlimited.client.account.getInfo();
    expect(info3.balance).toBe("12.50000");
    expect(info3.storageLeft).toBeNull();
    expect(info3.isStorageUnlimited).toBe(true);
    expect(info3.premiumExpire).toBe("2027-12-31 23:59:59");

    const emptyTypo = createMockFetch(() =>
      jsonResponse(
        JSON.stringify({
          msg: "OK",
          status: 200,
          result: {
            email: "fallback@test.com",
            balance: "1.00000",
            storage_used: 100,
            storage_left: 200,
            premim_expire: "",
            premium_expire: "2029-05-01 00:00:00",
          },
        }),
      ),
    );
    const emptyTypoClient = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: emptyTypo.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    const info4 = await emptyTypoClient.account.getInfo();
    expect(info4.premiumExpire).toBe("2029-05-01 00:00:00");
  });

  it("2. account.getStats parses happy array and empty-object quirk", async () => {
    const happy = makeClient(track("account_stats.json"));
    const stats = await happy.client.account.getStats({
      last: 7,
      fromDate: "2017-08-11",
      toDate: "2017-08-12",
    });
    const url = new URL(happy.requests[0]!.url);
    expect(url.pathname).toBe("/api/account/stats");
    expect(url.searchParams.get("last")).toBe("7");
    expect(url.searchParams.get("from_date")).toBe("2017-08-11");
    expect(url.searchParams.get("to_date")).toBe("2017-08-12");
    expect(stats).toHaveLength(2);
    expect(stats[0]).toEqual({
      profitViews: "0.00000",
      downloads: 0,
      views: 0,
      day: "2017-08-11",
      profitTotal: "0.00000",
    });

    const empty = makeClient(track("account_stats_empty_object.json"));
    expect(await empty.client.account.getStats()).toEqual([]);
  });

  it("3. account.getDmcaList parses dmca_list.json", async () => {
    const { client, requests } = makeClient(track("dmca_list.json"));
    const items = await client.account.getDmcaList({ perPage: 100, page: 2 });
    const url = new URL(requests[0]!.url);
    expect(url.pathname).toBe("/api/dmca/list");
    expect(url.searchParams.get("per_page")).toBe("100");
    expect(url.searchParams.get("page")).toBe("2");
    expect(items).toEqual([
      {
        reportedOn: "2017-08-11 04:30:07",
        protectedDownload: "yyy",
        protectedEmbed: "zzz",
        fileCode: "xxx",
        folderId: "0",
        disabledOn: "2017-08-11 05:00:07",
      },
    ]);
  });

  it("4 & 5. upload.getUploadServer and upload.uploadToServer parse fixtures", async () => {
    const srv = makeClient(track("upload_server.json"));
    const server = await srv.client.upload.getUploadServer();
    expect(srv.requests[0]?.url).toBe(`https://doodapi.co/api/upload/server?key=${API_KEY}`);
    expect(server).toEqual({ url: "https://xxx.cloudatacdn.com/upload/01" });

    const up = makeClient(track("upload_local_file.json"));
    const uploaded = await up.client.upload.uploadToServer(
      server.url,
      new Uint8Array([1, 2, 3]),
      { filename: "clip.mp4", folderId: "42" },
    );
    expect(up.requests[0]?.url).toBe(`https://xxx.cloudatacdn.com/upload/01?${API_KEY}`);
    expect(uploaded).toEqual([
      {
        downloadUrl: "https://dood.to/d/xxx",
        singleImg: "https://img.doodcdn.io/snaps/xxx.jpg",
        status: 200,
        fileCode: "xxx",
        splashImg: "https://img.doodcdn.io/splash/xxx.jpg",
        canPlay: true,
        size: 123456,
        length: 123456,
        uploaded: "2017-08-11 04:30:07",
        protectedEmbed: "https://dood.to/e/yyy",
        protectedDownload: "https://dood.to/d/zzz",
        title: "test_file",
      },
    ]);
  });

  it("6. upload.cloneFile parses file_clone.json", async () => {
    const { client, requests } = makeClient(track("file_clone.json"));
    const cloned = await client.upload.cloneFile("xxx", { folderId: "55" });
    const url = new URL(requests[0]!.url);
    expect(url.pathname).toBe("/api/file/clone");
    expect(url.searchParams.get("file_code")).toBe("xxx");
    expect(url.searchParams.get("fld_id")).toBe("55");
    expect(cloned).toEqual({
      embedUrl: "https://dood.la/e/xxx",
      downloadUrl: "https://dood.la/d/xxx",
      protectedDownload: "https://dood.la/d/yyy",
      protectedEmbed: "https://dood.la/e/zzz",
      fileCode: "xxx",
    });
  });

  it("7-11. remoteUpload covers add, list, getStatus, getSlots, performActions & convenience helpers", async () => {
    const add = makeClient(track("remote_upload_add.json"));
    const added = await add.client.remoteUpload.add("https://example.com/a b&c=1.mp4", {
      folderId: "12",
      newTitle: "My Video",
    });
    expect(add.requests[0]!.url).toContain("url=https%3A%2F%2Fexample.com%2Fa%20b%26c%3D1.mp4");
    expect(add.requests[0]!.url).toContain("new_title=My%20Video");
    expect(added).toEqual({
      fileCode: "98zukoh5jqiw",
      newTitle: "",
      totalSlots: 100,
      usedSlots: 0,
    });

    const list = makeClient(track("remote_upload_list.json"));
    expect(await list.client.remoteUpload.list()).toEqual([
      {
        bytesTotal: 0,
        created: "2017-08-11 04:30:07",
        remoteUrl: "https://dropbox.com/hukbasd7k3fd",
        status: "working",
        fileCode: "98zukoh5jqiw",
        bytesDownloaded: 0,
        folderId: "0",
      },
    ]);

    const status = makeClient(track("remote_upload_status.json"));
    const statusItems = await status.client.remoteUpload.getStatus("hjsnr087johj");
    expect(new URL(status.requests[0]!.url).searchParams.get("file_code")).toBe("hjsnr087johj");
    expect(statusItems[0]?.fileCode).toBe("hjsnr087johj");

    const slots = makeClient(track("remote_upload_slots.json"));
    expect(await slots.client.remoteUpload.getSlots()).toEqual({ totalSlots: 100, usedSlots: 10 });

    const seq = createSequenceFetch([
      { body: readFixture(track("remote_upload_actions.json")) },
      { body: readFixture("remote_upload_actions.json") },
      { body: readFixture("remote_upload_actions.json") },
      { body: readFixture("remote_upload_actions.json") },
      { body: readFixture("remote_upload_actions.json") },
    ]);
    const client = new DoodStreamClient({ apiKey: API_KEY, fetch: seq.fetch, retryPolicy: { maxRetries: 0 } });
    const actionRes = await client.remoteUpload.restartErrors();
    expect(actionRes).toEqual({ msg: "Errors restarted", status: 200, serverTime: "2017-08-11 04:30:07" });
    expect(new URL(seq.requests[0]!.url).searchParams.get("restart_errors")).toBe("1");

    await client.remoteUpload.clearErrors();
    expect(new URL(seq.requests[1]!.url).searchParams.get("clear_errors")).toBe("1");

    await client.remoteUpload.clearAll();
    expect(new URL(seq.requests[2]!.url).searchParams.get("clear_all")).toBe("1");

    await client.remoteUpload.deleteTransfer("abc123");
    expect(new URL(seq.requests[3]!.url).searchParams.get("delete_code")).toBe("abc123");

    await client.remoteUpload.performActions({ restartErrors: true, clearErrors: false, deleteCode: "xyz" });
    const pUrl = new URL(seq.requests[4]!.url);
    expect(pUrl.searchParams.get("restart_errors")).toBe("1");
    expect(pUrl.searchParams.get("clear_errors")).toBe("0");
    expect(pUrl.searchParams.get("delete_code")).toBe("xyz");
  });

  it("12-14. folders covers create, rename (bool & string true), and list (with missing files quirk)", async () => {
    const create = makeClient(track("folder_create.json"));
    expect(await create.client.folders.create("Sci Fi & Action", { parentId: "9" })).toEqual({
      folderId: "1234567",
    });
    expect(create.requests[0]!.url).toContain("name=Sci%20Fi%20%26%20Action");
    expect(create.requests[0]!.url).toContain("parent_id=9");

    const renameBool = makeClient(track("folder_rename.json"));
    expect(await renameBool.client.folders.rename("123", "Renamed")).toBe(true);

    const renameStr = makeClient(track("folder_rename_string_true.json"));
    expect(await renameStr.client.folders.rename("123", "Renamed")).toBe(true);

    const list = makeClient(track("folder_list.json"));
    const contents = await list.client.folders.list({ folderId: "123", onlyFolders: false });
    expect(new URL(list.requests[0]!.url).searchParams.get("fld_id")).toBe("123");
    expect(new URL(list.requests[0]!.url).searchParams.get("only_folders")).toBe("0");
    expect(contents.folders).toEqual([{ name: "Folder name", code: "67299gduj3", folderId: "123" }]);
    expect(contents.files[0]?.isPublic).toBe(true);

    const onlyFolders = makeClient(track("folder_list_only_folders_missing_files.json"));
    const contents2 = await onlyFolders.client.folders.list({ onlyFolders: true });
    expect(new URL(onlyFolders.requests[0]!.url).searchParams.get("fld_id")).toBe("0");
    expect(new URL(onlyFolders.requests[0]!.url).searchParams.get("only_folders")).toBe("1");
    expect(contents2.folders).toHaveLength(1);
    expect(contents2.files).toEqual([]);
  });

  it("15-21. files covers list, public field, checkStatus (/file/check), getInfo, getImages, rename, move, search", async () => {
    const list = makeClient(track("file_list.json"));
    const page = await list.client.files.list({ page: 1, perPage: 200, folderId: "0", created: 30 });
    const listUrl = new URL(list.requests[0]!.url);
    expect(listUrl.pathname).toBe("/api/file/list");
    expect(listUrl.searchParams.get("per_page")).toBe("200");
    expect(listUrl.searchParams.get("created")).toBe("30");
    expect(page).toEqual({
      totalPages: 1,
      resultsTotal: 1,
      results: 1,
      files: [
        {
          downloadUrl: "https://dood.to/d/xxx",
          singleImg: "https://img.doodcdn.io/snaps/xxx.jpg",
          fileCode: "xxx",
          canPlay: true,
          length: 1234,
          views: 1,
          uploaded: "2017-08-11 04:30:07",
          isPublic: true,
          folderId: "0",
          title: "test_file",
        },
      ],
    });

    const pub = makeClient(track("file_list_public_field.json"));
    const pubPage = await pub.client.files.list({ created: "2017-08-11 04:30:07" });
    expect(new URL(pub.requests[0]!.url).searchParams.get("created")).toBe("2017-08-11 04:30:07");
    expect(pubPage.files[0]?.isPublic).toBe(true);
    expect(pubPage.files[1]?.isPublic).toBe(false);
    expect(pubPage.files[1]?.canPlay).toBe(false);

    const check = makeClient(track("file_check.json"));
    const statuses = await check.client.files.checkStatus(["xxx", "yyy"]);
    const checkUrl = new URL(check.requests[0]!.url);
    expect(checkUrl.pathname).toBe("/api/file/check");
    expect(checkUrl.searchParams.get("file_code")).toBe("xxx,yyy");
    expect(statuses).toEqual([{ status: "Active", fileCode: "xxx" }]);

    const info = makeClient(track("file_info.json"));
    const infoItems = await info.client.files.getInfo("xxx");
    expect(infoItems).toEqual([
      {
        singleImg: "https://img.doodcdn.io/snaps/xxx.jpg",
        status: 200,
        fileCode: "xxx",
        splashImg: "https://img.doodcdn.io/splash/xxx.jpg",
        canPlay: true,
        size: 123456,
        views: 0,
        length: 123456,
        uploaded: "2017-08-11 04:30:07",
        lastView: null,
        protectedEmbed: "/e/yyy",
        protectedDownload: "/d/zzz",
        title: "test_file",
      },
    ]);

    const image = makeClient(track("file_image.json"));
    expect(await image.client.files.getImages("xxx")).toEqual([
      {
        status: 200,
        fileCode: "xxx",
        title: "test_file",
        singleImg: "https://img.doodcdn.io/snaps/xxx.jpg",
        thumbImg: "https://img.doodcdn.io/thumbnails/xxx.jpg",
        splashImg: "https://img.doodcdn.io/splash/xxx.jpg",
      },
    ]);

    const rename = makeClient(track("file_rename.json"));
    expect(await rename.client.files.rename("xxx", "New Title")).toBe(true);
    expect(new URL(rename.requests[0]!.url).pathname).toBe("/api/file/rename");

    const move = makeClient(track("file_move.json"));
    expect(await move.client.files.move("xxx", "0")).toBe(true);
    expect(new URL(move.requests[0]!.url).pathname).toBe("/api/file/move");

    const search = makeClient(track("search_videos.json"));
    expect(await search.client.files.search("test file")).toHaveLength(1);
    expect(search.requests[0]!.url).toContain("search_term=test%20file");

    const searchLive = makeClient(track("search_videos_live_array.json"));
    expect(await searchLive.client.files.search("test")).toHaveLength(1);

    const searchDoc = makeClient(track("search_videos_doc_string_true.json"));
    expect(await searchDoc.client.files.search("empty")).toEqual([]);

    const searchObj = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: {} })),
    );
    const searchObjClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchObj.fetch, retryPolicy: { maxRetries: 0 } });
    expect(await searchObjClient.files.search("empty")).toEqual([]);

    const searchEmptyStr = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: "" })),
    );
    const searchEmptyClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchEmptyStr.fetch, retryPolicy: { maxRetries: 0 } });
    expect(await searchEmptyClient.files.search("empty")).toEqual([]);

    const searchNull = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: null })),
    );
    const searchNullClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchNull.fetch, retryPolicy: { maxRetries: 0 } });
    expect(await searchNullClient.files.search("empty")).toEqual([]);

    const searchFalseStr = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: " FALSE " })),
    );
    const searchFalseClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchFalseStr.fetch, retryPolicy: { maxRetries: 0 } });
    expect(await searchFalseClient.files.search("empty")).toEqual([]);

    const searchNonEmptyObj = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: { foo: "bar" } })),
    );
    const searchNonEmptyObjClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchNonEmptyObj.fetch, retryPolicy: { maxRetries: 0 } });
    await expect(searchNonEmptyObjClient.files.search("bad")).rejects.toBeInstanceOf(ApiError);

    const searchUnexpectedStr = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: "unexpected" })),
    );
    const searchUnexpectedStrClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchUnexpectedStr.fetch, retryPolicy: { maxRetries: 0 } });
    await expect(searchUnexpectedStrClient.files.search("bad")).rejects.toBeInstanceOf(ApiError);

    const searchRawBool = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "OK", status: 200, server_time: "2026-01-01 00:00:00", result: true })),
    );
    const searchRawBoolClient = new DoodStreamClient({ apiKey: API_KEY, fetch: searchRawBool.fetch, retryPolicy: { maxRetries: 0 } });
    await expect(searchRawBoolClient.files.search("bad")).rejects.toBeInstanceOf(ApiError);
  });

  it("maps error fixtures inside HTTP 200 and non-JSON HTML CDN errors to typed errors", async () => {
    const auth = makeClient(track("error_invalid_key_403.json"), 200);
    await expect(auth.client.account.getInfo()).rejects.toBeInstanceOf(AuthenticationError);

    const notFound = makeClient(track("error_not_found_404.json"), 200);
    await expect(notFound.client.files.getInfo("missing")).rejects.toBeInstanceOf(NotFoundError);

    const rate = makeClient(track("error_rate_limit_429_string_status.json"), 200, { "Retry-After": "3" });
    try {
      await rate.client.account.getInfo();
      expect.unreachable("should throw RateLimitError");
    } catch (err) {
      expect(err).toBeInstanceOf(RateLimitError);
      expect((err as RateLimitError).status).toBe(429);
      expect((err as RateLimitError).retryAfterMs).toBe(3000);
    }

    const missingStatusAuth = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "Invalid key" }), 200),
    );
    const missingStatusAuthClient = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: missingStatusAuth.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    await expect(missingStatusAuthClient.remoteUpload.restartErrors()).rejects.toBeInstanceOf(AuthenticationError);

    const missingStatusEmpty = createMockFetch(() => jsonResponse(JSON.stringify({}), 200));
    const missingStatusEmptyClient = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: missingStatusEmpty.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    await expect(missingStatusEmptyClient.account.getStats()).rejects.toBeInstanceOf(ApiError);
    await expect(missingStatusEmptyClient.files.search("empty")).rejects.toBeInstanceOf(ApiError);

    const missingStatusSecret = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: `Bad request for key ${API_KEY}` }), 200),
    );
    const missingStatusSecretClient = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: missingStatusSecret.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    try {
      await missingStatusSecretClient.remoteUpload.restartErrors();
      expect.unreachable("should throw ApiError");
    } catch (err) {
      expect(err).toBeInstanceOf(ApiError);
      const apiErr = err as ApiError;
      expect(apiErr.status).toBe(200);
      expect(apiErr.message).not.toContain(API_KEY);
      expect(apiErr.bodySnippet).not.toContain(API_KEY);
    }

    const http500NoEnvelope = createMockFetch(() =>
      jsonResponse(JSON.stringify({ error: "upstream failure" }), 500),
    );
    const http500Client = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: http500NoEnvelope.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    try {
      await http500Client.account.getInfo();
      expect.unreachable("should throw ApiError");
    } catch (err) {
      expect(err).toBeInstanceOf(ApiError);
      expect((err as ApiError).status).toBe(500);
    }

    const invalidApiKeyMsg = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "Invalid API key supplied" }), 200),
    );
    const invalidApiKeyClient = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: invalidApiKeyMsg.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    await expect(invalidApiKeyClient.account.getInfo()).rejects.toBeInstanceOf(AuthenticationError);

    const http429WithBody500 = createMockFetch(() =>
      jsonResponse(JSON.stringify({ msg: "Slow down", status: 500 }), 429, { "Retry-After": "2" }),
    );
    const http429Client = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: http429WithBody500.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    try {
      await http429Client.account.getInfo();
      expect.unreachable("should throw RateLimitError");
    } catch (err) {
      expect(err).toBeInstanceOf(RateLimitError);
      expect((err as RateLimitError).status).toBe(429);
      expect((err as RateLimitError).retryAfterMs).toBe(2000);
    }

    const htmlErr = createMockFetch(() =>
      new Response(readFixture(track("upload_cdn_html_error.txt")), {
        status: 502,
        headers: { "Content-Type": "text/html" },
      }),
    );
    const client = new DoodStreamClient({ apiKey: API_KEY, fetch: htmlErr.fetch, retryPolicy: { maxRetries: 0 } });
    try {
      await client.upload.uploadToServer("https://xxx.cloudatacdn.com/upload/01", new Uint8Array([1, 2]), {
        filename: "bad.mp4",
      });
      expect.unreachable("should throw ApiError");
    } catch (err) {
      expect(err).toBeInstanceOf(ApiError);
      const apiErr = err as ApiError;
      expect(apiErr.status).toBe(502);
      expect(apiErr.bodySnippet).toContain("502 Bad Gateway");
      expect(apiErr.message).not.toContain(API_KEY);
    }
  });

  it("covers all 33 canonical fixture files listed in manifest.json", () => {
    const manifest = loadFixtureManifest();
    expect(manifest.fixtures).toHaveLength(33);
    const missing = manifest.fixtures
      .map((f) => f.file)
      .filter((file) => !exercisedFixtures.has(file));
    expect(missing).toEqual([]);
  });
});
