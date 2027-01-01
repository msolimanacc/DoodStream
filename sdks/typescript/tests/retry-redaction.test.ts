import { inspect } from "node:util";
import { describe, expect, it } from "vitest";
import {
  ApiError,
  DoodStreamClient,
  NetworkError,
  RateLimitError,
} from "../src/index.js";
import {
  createFakeSleeper,
  createMockFetch,
  createSequenceFetch,
  readFixture,
} from "./test-helpers.js";

const SECRET_KEY = "super_secret_key_xyz+abc=1";

describe("retry idempotency matrix, backoff, Retry-After, rate limiter, timeouts, and redaction", () => {
  it("retries API-level string '429' and HTTP 429 on mutating endpoints using exponential backoff + jitter", async () => {
    const fake = createFakeSleeper();
    const seq = createSequenceFetch([
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 200 },
      { body: "Too Many Requests", status: 429 },
      { body: readFixture("folder_create.json"), status: 200 },
    ]);

    const client = new DoodStreamClient({
      apiKey: SECRET_KEY,
      fetch: seq.fetch,
      sleeper: fake.sleeper,
      random: () => 0.5,
      retryPolicy: { maxRetries: 3, baseDelayMs: 500, jitterFactor: 0.2 },
    });

    const created = await client.folders.create("Retries Work");
    expect(created.folderId).toBe("1234567");
    expect(seq.requests).toHaveLength(3);
    // attempt 0: 500 * 2^0 * (1 + 0.5*0.2) = 550; attempt 1: 500 * 2^1 * 1.1 = 1100
    expect(fake.delays).toEqual([550, 1100]);
  });

  it("honors Retry-After header (seconds and HTTP-date)", async () => {
    const fake = createFakeSleeper();
    const futureDate = new Date(Date.now() + 2500).toUTCString();
    const seq = createSequenceFetch([
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429, headers: { "Retry-After": "4" } },
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429, headers: { "Retry-After": futureDate } },
      { body: readFixture("account_info.json"), status: 200 },
    ]);

    const client = new DoodStreamClient({
      apiKey: SECRET_KEY,
      fetch: seq.fetch,
      sleeper: fake.sleeper,
      retryPolicy: { maxRetries: 3, baseDelayMs: 100 },
    });

    await client.account.getInfo();
    expect(fake.delays[0]).toBe(4000);
    expect(fake.delays[1]).toBeGreaterThanOrEqual(500);
    expect(fake.delays[1]).toBeLessThanOrEqual(3000);
  });

  it("retries transient 503 on all 13 idempotent read endpoints", async () => {
    const calls: Array<(client: DoodStreamClient) => Promise<unknown>> = [
      (c) => c.account.getInfo(),
      (c) => c.account.getStats(),
      (c) => c.account.getDmcaList(),
      (c) => c.upload.getUploadServer(),
      (c) => c.remoteUpload.list(),
      (c) => c.remoteUpload.getStatus("abc"),
      (c) => c.remoteUpload.getSlots(),
      (c) => c.folders.list(),
      (c) => c.files.list(),
      (c) => c.files.checkStatus("abc"),
      (c) => c.files.getInfo("abc"),
      (c) => c.files.getImages("abc"),
      (c) => c.files.search("abc"),
    ];
    const okFixtures = [
      "account_info.json",
      "account_stats.json",
      "dmca_list.json",
      "upload_server.json",
      "remote_upload_list.json",
      "remote_upload_status.json",
      "remote_upload_slots.json",
      "folder_list.json",
      "file_list.json",
      "file_check.json",
      "file_info.json",
      "file_image.json",
      "search_videos.json",
    ];

    for (let i = 0; i < calls.length; i++) {
      const fake = createFakeSleeper();
      const seq = createSequenceFetch([
        { body: "Service Unavailable", status: 503 },
        { body: readFixture(okFixtures[i]!), status: 200 },
      ]);
      const client = new DoodStreamClient({
        apiKey: SECRET_KEY,
        fetch: seq.fetch,
        sleeper: fake.sleeper,
        retryPolicy: { maxRetries: 2, baseDelayMs: 10, jitterFactor: 0 },
      });
      await calls[i]!(client);
      expect(seq.requests).toHaveLength(2);
      expect(fake.delays).toEqual([10]);
    }
  });

  it("never retries transient 503 on mutating GET endpoints or upload POST", async () => {
    const mutations: Array<(client: DoodStreamClient) => Promise<unknown>> = [
      (c) => c.folders.create("New Folder"),
      (c) => c.folders.rename("123", "Renamed"),
      (c) => c.files.rename("abc", "Title"),
      (c) => c.files.move("abc", "0"),
      (c) => c.upload.cloneFile("abc"),
      (c) => c.remoteUpload.add("https://example.com/v.mp4"),
      (c) => c.remoteUpload.restartErrors(),
      (c) =>
        c.upload.uploadToServer("https://cdn.example.com/upload/01", new Uint8Array([1, 2]), {
          filename: "v.mp4",
        }),
    ];

    for (const mutate of mutations) {
      const fake = createFakeSleeper();
      const seq = createSequenceFetch([{ body: "Service Unavailable", status: 503 }]);
      const client = new DoodStreamClient({
        apiKey: SECRET_KEY,
        fetch: seq.fetch,
        sleeper: fake.sleeper,
        retryPolicy: { maxRetries: 3, baseDelayMs: 10 },
      });
      await expect(mutate(client)).rejects.toBeInstanceOf(ApiError);
      expect(seq.requests).toHaveLength(1);
      expect(fake.delays).toEqual([]);
    }
  });

  it("stops retrying after maxRetries and throws RateLimitError", async () => {
    const fake = createFakeSleeper();
    const seq = createSequenceFetch([
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
    ]);
    const client = new DoodStreamClient({
      apiKey: SECRET_KEY,
      fetch: seq.fetch,
      sleeper: fake.sleeper,
      retryPolicy: { maxRetries: 2, baseDelayMs: 50, jitterFactor: 0 },
    });

    await expect(client.account.getInfo()).rejects.toBeInstanceOf(RateLimitError);
    expect(seq.requests).toHaveLength(3);
    expect(fake.delays).toEqual([50, 100]);
  });

  it("invokes optional client-side rateLimiter hook on each attempt", async () => {
    let acquisitions = 0;
    const seq = createSequenceFetch([
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
      { body: readFixture("account_info.json"), status: 200 },
    ]);
    const client = new DoodStreamClient({
      apiKey: SECRET_KEY,
      fetch: seq.fetch,
      sleeper: async () => {},
      rateLimiter: {
        acquire: async () => {
          acquisitions += 1;
        },
      },
      retryPolicy: { maxRetries: 1, baseDelayMs: 0 },
    });

    await client.account.getInfo();
    expect(acquisitions).toBe(2);
  });

  it("aborts requests with NetworkError(isTimeout=true) when AbortController timeout fires", async () => {
    const hangingFetch = createMockFetch(
      (req) =>
        new Promise<Response>((_resolve, reject) => {
          req.signal?.addEventListener("abort", () => {
            reject(new TypeError(`fetch failed for ${req.url}`));
          });
        }),
    );

    const client = new DoodStreamClient({
      apiKey: SECRET_KEY,
      timeoutMs: 30,
      fetch: hangingFetch.fetch,
      retryPolicy: { maxRetries: 0 },
    });

    try {
      await client.account.getInfo();
      expect.unreachable("should throw NetworkError");
    } catch (err) {
      expect(err).toBeInstanceOf(NetworkError);
      expect((err as NetworkError).isTimeout).toBe(true);
      expect((err as NetworkError).message).not.toContain(SECRET_KEY);
      expect((err as NetworkError).message).not.toContain(encodeURIComponent(SECRET_KEY));
      expect((err as Error).cause).toBeUndefined();
    }
  });

  it("redacts API keys in toString(), JSON, util.inspect, query strings, bare ?{apiKey}, and wrapped errors", async () => {
    const failingFetch = createMockFetch((req) => {
      throw new TypeError(
        `request failed: ${req.url} api_key=${SECRET_KEY} {"api_key":"${SECRET_KEY}"} https://cdn.example.com/upload/01?${SECRET_KEY}`,
      );
    });

    const client = new DoodStreamClient({
      apiKey: SECRET_KEY,
      fetch: failingFetch.fetch,
      retryPolicy: { maxRetries: 0 },
    });

    const str = client.toString();
    const json = JSON.stringify(client);
    const inspected = inspect(client);
    const serviceInspected = inspect(client.account);
    const serviceJson = JSON.stringify(client.upload);
    for (const repr of [str, json, inspected]) {
      expect(repr).not.toContain(SECRET_KEY);
      expect(repr).not.toContain(encodeURIComponent(SECRET_KEY));
      expect(repr).toContain("[REDACTED]");
    }
    for (const repr of [serviceInspected, serviceJson]) {
      expect(repr).not.toContain(SECRET_KEY);
      expect(repr).not.toContain(encodeURIComponent(SECRET_KEY));
    }

    try {
      await client.account.getInfo();
      expect.unreachable("should throw NetworkError");
    } catch (err) {
      expect(err).toBeInstanceOf(NetworkError);
      const netErr = err as NetworkError;
      expect(netErr.message).not.toContain(SECRET_KEY);
      expect(netErr.message).not.toContain(encodeURIComponent(SECRET_KEY));
      expect(netErr.message).toContain("[REDACTED]");
      expect(netErr.cause).toBeUndefined();
    }

    const leakyJsonFetch = createMockFetch(() =>
      new Response(
        JSON.stringify({
          msg: `Invalid key ${SECRET_KEY} key=${SECRET_KEY} https://x.cloudatacdn.com/upload/01?${SECRET_KEY}`,
          status: 403,
        }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      ),
    );
    const client2 = new DoodStreamClient({
      apiKey: SECRET_KEY,
      fetch: leakyJsonFetch.fetch,
      retryPolicy: { maxRetries: 0 },
    });
    try {
      await client2.account.getInfo();
      expect.unreachable("should throw AuthenticationError");
    } catch (err) {
      expect((err as Error).message).not.toContain(SECRET_KEY);
      expect((err as Error).message).toContain("[REDACTED]");
      expect((err as ApiError).apiMessage ?? "").not.toContain(SECRET_KEY);
    }
  });
});
