import { describe, expect, it } from "vitest";
import {
  AuthenticationError,
  DoodStreamClient,
  ExtrasService,
  ValidationError,
} from "../src/index.js";

function createNoNetworkClient(embedBaseUrl?: string) {
  let networkCalls = 0;
  const client = new DoodStreamClient({
    apiKey: "valid_key",
    embedBaseUrl,
    fetch: async () => {
      networkCalls += 1;
      throw new Error("Network should never be called!");
    },
  });
  return { client, getNetworkCalls: () => networkCalls };
}

describe("ExtrasService zero-network builders and boundary validation", () => {
  it("normalizes bare codes, /e/ paths, protocol-relative URLs, and mirror origins to embedBaseUrl", () => {
    const { client, getNetworkCalls } = createNoNetworkClient("https://custom-embed.example/");

    for (const input of [
      "abc123",
      "/e/abc123",
      "/e/abc123?old=1#hash",
      "//dood.re/e/abc123",
      "https://dood.re/e/abc123",
      "https://dood.so/e/abc123?foo=bar",
    ]) {
      expect(
        client.extras.buildRemoteSplashUrl(input, "https://cdn.example.com/poster.jpg"),
      ).toBe(
        "https://custom-embed.example/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg",
      );
    }

    expect(
      client.extras.buildRemoteSubtitlesUrl("https://dood.re/e/abc123", [
        { fileUrl: "https://cdn.example.com/en.vtt", label: "English CC" },
        { fileUrl: "https://cdn.example.com/ar.vtt", label: "Arabic" },
      ]),
    ).toBe(
      "https://custom-embed.example/e/abc123?c1_file=https%3A%2F%2Fcdn.example.com%2Fen.vtt&c1_label=English%20CC&c2_file=https%3A%2F%2Fcdn.example.com%2Far.vtt&c2_label=Arabic",
    );

    expect(
      client.extras.buildRemoteSubtitleJsonUrl("abc123", "https://cdn.example.com/subs.json"),
    ).toBe(
      "https://custom-embed.example/e/abc123?subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json",
    );

    expect(
      client.extras.buildEmbedUrl("https://dood.re/e/abc123", {
        posterUrl: "https://cdn.example.com/p.jpg",
        subtitleJsonUrl: "https://cdn.example.com/subs.json",
      }),
    ).toBe(
      "https://custom-embed.example/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fp.jpg&subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json",
    );

    expect(client.extras.buildEmbedUrl("abc123", {})).toBe(
      "https://custom-embed.example/e/abc123",
    );
    expect(getNetworkCalls()).toBe(0);
  });

  it("rejects invalid paths with extra segments or internal whitespace and conflicting options", () => {
    const extras = new ExtrasService();

    for (const invalid of [
      "",
      "   ",
      "/e/",
      "https://dood.re/",
      "https://dood.re/d/abc123",
      "abc/def",
      "e/abc/def",
      "abc def",
    ]) {
      expect(() =>
        extras.buildRemoteSplashUrl(invalid, "https://cdn.example.com/p.jpg"),
      ).toThrow(ValidationError);
    }

    expect(() =>
      extras.buildRemoteSplashUrl("abc123", "ftp://cdn.example.com/p.jpg"),
    ).toThrow(ValidationError);
    expect(() => extras.buildRemoteSubtitlesUrl("abc123", [])).toThrow(ValidationError);
    expect(() =>
      extras.buildRemoteSubtitlesUrl("abc123", [{ fileUrl: "https://a.com/s.vtt", label: "  " }]),
    ).toThrow(ValidationError);
    expect(() =>
      extras.buildEmbedUrl("abc123", {
        subtitles: [{ fileUrl: "https://a.com/en.vtt", label: "English" }],
        subtitleJsonUrl: "https://a.com/subs.json",
      }),
    ).toThrow(ValidationError);
  });

  it("validates config and all service boundaries before making network calls", async () => {
    expect(() => new DoodStreamClient({ apiKey: "   " })).toThrow(AuthenticationError);
    expect(() => new DoodStreamClient({ apiKey: "k", baseUrl: "not-a-url" })).toThrow(ValidationError);
    expect(() => new DoodStreamClient({ apiKey: "k", embedBaseUrl: "ftp://bad" })).toThrow(ValidationError);
    expect(() => new DoodStreamClient({ apiKey: "k", timeoutMs: 0 })).toThrow(ValidationError);

    const { client, getNetworkCalls } = createNoNetworkClient();

    await expect(client.account.getStats({ last: 0 })).rejects.toThrow(ValidationError);
    await expect(client.account.getStats({ fromDate: "2026-02-30" })).rejects.toThrow(ValidationError);
    await expect(client.account.getStats({ toDate: "2026/01/01" })).rejects.toThrow(ValidationError);
    await expect(client.account.getDmcaList({ perPage: 0 })).rejects.toThrow(ValidationError);
    await expect(client.files.list({ perPage: 201 })).rejects.toThrow(ValidationError);
    await expect(client.files.list({ perPage: 0 })).rejects.toThrow(ValidationError);
    await expect(client.files.list({ page: 0 })).rejects.toThrow(ValidationError);
    await expect(client.files.list({ created: -1 })).rejects.toThrow(ValidationError);
    await expect(client.files.list({ created: 1.5 })).rejects.toThrow(ValidationError);
    await expect(client.files.list({ created: "   " })).rejects.toThrow(ValidationError);
    await expect(client.files.checkStatus([])).rejects.toThrow(ValidationError);
    await expect(client.files.checkStatus(["ok", " "])).rejects.toThrow(ValidationError);
    await expect(client.files.rename(" ", "title")).rejects.toThrow(ValidationError);
    await expect(client.files.move("abc", "")).rejects.toThrow(ValidationError);
    await expect(client.files.search("  ")).rejects.toThrow(ValidationError);
    await expect(client.folders.create("")).rejects.toThrow(ValidationError);
    await expect(client.folders.rename("1", " ")).rejects.toThrow(ValidationError);
    await expect(client.remoteUpload.add("not-a-url")).rejects.toThrow(ValidationError);
    await expect(client.remoteUpload.performActions({})).rejects.toThrow(ValidationError);
    await expect(
      client.upload.uploadToServer("ftp://invalid/upload", new Uint8Array([1])),
    ).rejects.toThrow(ValidationError);
    await expect(client.upload.cloneFile("")).rejects.toThrow(ValidationError);

    expect(getNetworkCalls()).toBe(0);
  });
});
