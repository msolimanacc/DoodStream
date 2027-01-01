import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { DoodStreamClient, RateLimitError } from "../src/index.js";
import { uploadFileFromPath } from "../src/node.js";
import {
  createFakeSleeper,
  createSequenceFetch,
  readFixture,
} from "./test-helpers.js";

const API_KEY = "upload_secret_key";

function makeStream(chunks: Uint8Array[]): ReadableStream<Uint8Array> {
  let i = 0;
  return new ReadableStream<Uint8Array>({
    pull(controller) {
      const chunk = chunks[i++];
      if (chunk) {
        controller.enqueue(chunk);
      } else {
        controller.close();
      }
    },
  });
}

describe("streaming uploads, 429 replayability, prebuilt FormData passthrough, and ./node helper", () => {
  it("chains getUploadServer + uploadToServer and reuses uploadServerUrl on replayable 429", async () => {
    const fake = createFakeSleeper();
    const seq = createSequenceFetch([
      { body: readFixture("upload_server.json"), status: 200 },
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
      { body: readFixture("upload_local_file.json"), status: 200 },
    ]);

    let streamFactoryCalls = 0;
    const client = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: seq.fetch,
      sleeper: fake.sleeper,
      retryPolicy: { maxRetries: 2, baseDelayMs: 25, jitterFactor: 0 },
    });

    const result = await client.upload.uploadFile(
      {
        filename: 'movie "1"\r\n.mp4',
        contentType: "video/mp4",
        getStream: () => {
          streamFactoryCalls += 1;
          return makeStream([
            new TextEncoder().encode("chunk-A-"),
            new TextEncoder().encode("chunk-B"),
          ]);
        },
      },
      { folderId: "77" },
    );

    expect(result).toHaveLength(1);
    expect(streamFactoryCalls).toBe(2);
    // Only 1 GET /upload/server followed by 2 POSTs to the SAME upload server URL
    expect(seq.requests).toHaveLength(3);
    expect(seq.requests[0]!.url).toContain("/api/upload/server?key=");
    expect(seq.requests[1]!.url).toBe(`https://xxx.cloudatacdn.com/upload/01?${API_KEY}`);
    expect(seq.requests[2]!.url).toBe(`https://xxx.cloudatacdn.com/upload/01?${API_KEY}`);
    expect(fake.delays).toEqual([25]);

    const contentType = seq.requests[2]!.headers.get("content-type") ?? "";
    expect(contentType).toMatch(/^multipart\/form-data; boundary=/);
    const bodyText = seq.requests[2]!.bodyText ?? "";
    expect(bodyText).toContain('name="api_key"');
    expect(bodyText).toContain(API_KEY);
    expect(bodyText).toContain('name="fld_id"');
    expect(bodyText).toContain("77");
    expect(bodyText).toContain("chunk-A-chunk-B");
    expect(bodyText).not.toContain("\r\n.mp4");
  });

  it("does NOT retry non-seekable ReadableStream on 429", async () => {
    const fake = createFakeSleeper();
    const seq = createSequenceFetch([
      { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
    ]);

    const client = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: seq.fetch,
      sleeper: fake.sleeper,
      retryPolicy: { maxRetries: 3, baseDelayMs: 10 },
    });

    await expect(
      client.upload.uploadToServer(
        "https://xxx.cloudatacdn.com/upload/01",
        makeStream([new Uint8Array([1, 2, 3])]),
        { filename: "nonseekable.mp4" },
      ),
    ).rejects.toBeInstanceOf(RateLimitError);

    expect(seq.requests).toHaveLength(1);
    expect(fake.delays).toEqual([]);
  });

  it("passes through prebuilt FormData (RN { uri, name, type } workflow) without forcing Content-Type header", async () => {
    const seq = createSequenceFetch([
      { body: readFixture("upload_local_file.json"), status: 200 },
    ]);

    const rnForm = new FormData();
    // Simulate appending a file part in bare RN or web
    rnForm.append("file", new Blob(["rn-bytes"], { type: "video/mp4" }), "rn.mp4");

    const client = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: seq.fetch,
      retryPolicy: { maxRetries: 2 },
    });

    const result = await client.upload.uploadToServer(
      "https://xxx.cloudatacdn.com/upload/01",
      rnForm,
      { folderId: "99" },
    );

    expect(result).toHaveLength(1);
    const req = seq.requests[0]!;
    expect(req.body).toBe(rnForm);
    // Crucial: never manually set Content-Type when sending FormData
    expect(req.headers.has("content-type")).toBe(false);
    expect(rnForm.get("api_key")).toBe(API_KEY);
    expect(rnForm.get("fld_id")).toBe("99");
  });

  it("passes Blob and File through FormData without setting Content-Type manually", async () => {
    const seq = createSequenceFetch([
      { body: readFixture("upload_local_file.json"), status: 200 },
    ]);
    const client = new DoodStreamClient({
      apiKey: API_KEY,
      fetch: seq.fetch,
      retryPolicy: { maxRetries: 0 },
    });

    const file = new File(["hello-video"], "demo.mp4", { type: "video/mp4" });
    await client.upload.uploadToServer("https://xxx.cloudatacdn.com/upload/01", file);
    const req = seq.requests[0]!;
    expect(req.body).toBeInstanceOf(FormData);
    expect(req.headers.has("content-type")).toBe(false);
    const sent = req.body as FormData;
    expect(sent.get("api_key")).toBe(API_KEY);
    const part = sent.get("file") as File;
    expect(part.name).toBe("demo.mp4");
  });

  it("./node uploadFileFromPath streams from disk and replays on 429", async () => {
    const dir = mkdtempSync(join(tmpdir(), "doodstream-ts-test-"));
    const filePath = join(dir, "sample.mp4");
    writeFileSync(filePath, "disk-video-payload-123");

    try {
      const fake = createFakeSleeper();
      const seq = createSequenceFetch([
        { body: readFixture("upload_server.json"), status: 200 },
        { body: readFixture("error_rate_limit_429_string_status.json"), status: 429 },
        { body: readFixture("upload_local_file.json"), status: 200 },
      ]);
      const client = new DoodStreamClient({
        apiKey: API_KEY,
        fetch: seq.fetch,
        sleeper: fake.sleeper,
        retryPolicy: { maxRetries: 2, baseDelayMs: 5, jitterFactor: 0 },
      });

      const uploaded = await uploadFileFromPath(client, filePath, { folderId: "12" });
      expect(uploaded).toHaveLength(1);
      expect(seq.requests).toHaveLength(3);
      expect(seq.requests[2]!.bodyText).toContain("disk-video-payload-123");
      expect(seq.requests[2]!.bodyText).toContain('filename="sample.mp4"');
      expect(seq.requests[2]!.bodyText).toContain('name="fld_id"');
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
