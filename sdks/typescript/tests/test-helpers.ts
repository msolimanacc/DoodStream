import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import type { FetchLike } from "../src/index.js";

const THIS_DIR = fileURLToPath(new URL(".", import.meta.url));
export const FIXTURES_DIR = resolve(THIS_DIR, "../../../spec/fixtures");
export const DIST_DIR = resolve(THIS_DIR, "../dist");

export function readFixture(name: string): string {
  return readFileSync(resolve(FIXTURES_DIR, name), "utf8");
}

export function loadFixtureManifest(): { fixtures: Array<{ file: string; operationId: string | null; kind: string; format: string }> } {
  return JSON.parse(readFixture("manifest.json")) as {
    fixtures: Array<{ file: string; operationId: string | null; kind: string; format: string }>;
  };
}

export interface RecordedRequest {
  url: string;
  method: string;
  headers: Headers;
  body: RequestInit["body"];
  bodyText?: string;
  signal?: AbortSignal | null;
}

export interface QueuedResponse {
  body: string;
  status?: number;
  headers?: Record<string, string>;
}

export function jsonResponse(
  body: string,
  status = 200,
  headers: Record<string, string> = {},
): Response {
  return new Response(body, {
    status,
    headers: {
      "Content-Type": "application/json",
      ...headers,
    },
  });
}

export function createMockFetch(
  handler: (req: RecordedRequest, index: number) => Response | Promise<Response>,
): { fetch: FetchLike; requests: RecordedRequest[] } {
  const requests: RecordedRequest[] = [];
  const mockFetch: FetchLike = async (input, init) => {
    const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const method = init?.method ?? (input instanceof Request ? input.method : "GET");
    const headers = new Headers(init?.headers);
    const body = init?.body;
    const recorded: RecordedRequest = {
      url,
      method,
      headers,
      body,
      signal: init?.signal ?? null,
    };

    if (body instanceof ReadableStream) {
      const reader = body.getReader();
      const chunks: Uint8Array[] = [];
      while (true) {
        const { value, done } = await reader.read();
        if (done) break;
        chunks.push(value);
      }
      const total = chunks.reduce((sum, c) => sum + c.byteLength, 0);
      const merged = new Uint8Array(total);
      let offset = 0;
      for (const c of chunks) {
        merged.set(c, offset);
        offset += c.byteLength;
      }
      recorded.bodyText = new TextDecoder().decode(merged);
    }

    requests.push(recorded);
    return handler(recorded, requests.length - 1);
  };
  return { fetch: mockFetch, requests };
}

export function createSequenceFetch(
  responses: Array<QueuedResponse | Error>,
): { fetch: FetchLike; requests: RecordedRequest[] } {
  return createMockFetch(async (_req, index) => {
    const next = responses[index];
    if (!next) {
      throw new Error(`Unexpected fetch call #${index + 1}`);
    }
    if (next instanceof Error) {
      throw next;
    }
    return jsonResponse(next.body, next.status ?? 200, next.headers ?? {});
  });
}

export function createFakeSleeper(): {
  sleeper: (ms: number, signal?: AbortSignal) => Promise<void>;
  delays: number[];
} {
  const delays: number[] = [];
  return {
    delays,
    sleeper: async (ms: number, signal?: AbortSignal) => {
      if (signal?.aborted) {
        throw signal.reason ?? new DOMException("Aborted", "AbortError");
      }
      delays.push(ms);
    },
  };
}
