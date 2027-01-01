import type { ResolvedDoodStreamConfig } from "../domain/config.js";
import { NetworkError } from "../domain/errors.js";
import type {
  HttpResponse,
  HttpTransport,
  MultipartFilePart,
  MultipartUploadRequest,
} from "../domain/ports.js";
import { redactApiKey } from "./redact.js";

/**
 * Pure Web/WinterCG fetch-based transport compatible with Node 24/26+, React Native / Expo, and browsers.
 */
export class FetchHttpTransport implements HttpTransport {
  private readonly config: ResolvedDoodStreamConfig;

  constructor(config: ResolvedDoodStreamConfig) {
    this.config = config;
  }

  async get(
    path: string,
    query: Readonly<Record<string, string | undefined>>,
    _isIdempotent: boolean,
    signal?: AbortSignal,
  ): Promise<HttpResponse> {
    const normalizedPath = path.startsWith("/") ? path : `/${path}`;
    const pairs: string[] = [`key=${encodeURIComponent(this.config.apiKey)}`];
    for (const [key, value] of Object.entries(query)) {
      if (value === undefined) continue;
      pairs.push(`${encodeURIComponent(key)}=${encodeURIComponent(value)}`);
    }
    const url = `${this.config.baseUrl}${normalizedPath}?${pairs.join("&")}`;

    const headers = new Headers();
    if (this.config.userAgent) {
      headers.set("User-Agent", this.config.userAgent);
    }

    return this.execute(url, { method: "GET", headers }, this.config.timeoutMs, signal);
  }

  async postMultipart(request: MultipartUploadRequest): Promise<HttpResponse> {
    const baseUrl = request.absoluteUrl.split("#")[0] ?? request.absoluteUrl;
    const separator = baseUrl.includes("?") ? "&" : "?";
    const url = `${baseUrl}${separator}${encodeURIComponent(this.config.apiKey)}`;

    const headers = new Headers();
    if (this.config.userAgent) {
      headers.set("User-Agent", this.config.userAgent);
    }

    if (request.prebuiltFormData) {
      const formData = request.prebuiltFormData;
      for (const [key, value] of Object.entries(request.fields)) {
        if (typeof formData.has !== "function" || !formData.has(key)) {
          formData.append(key, value);
        }
      }
      // Never set Content-Type manually when sending FormData.
      return this.execute(
        url,
        { method: "POST", headers, body: formData },
        this.config.uploadTimeoutMs,
        request.signal,
      );
    }

    const filePart = request.filePart;
    if (!filePart) {
      throw new NetworkError("Multipart upload request is missing file content.");
    }

    if (filePart.kind === "stream" || filePart.kind === "stream-factory") {
      const boundary = createMultipartBoundary();
      const sourceStream =
        filePart.kind === "stream" ? filePart.stream : filePart.getStream();
      const body = createStreamingMultipartBody(boundary, request.fields, filePart, sourceStream);
      headers.set("Content-Type", `multipart/form-data; boundary=${boundary}`);
      const init: RequestInit & { duplex?: "half" } = {
        method: "POST",
        headers,
        body,
        duplex: "half",
      };
      return this.execute(url, init, this.config.uploadTimeoutMs, request.signal);
    }

    const formData = this.config.formDataFactory();
    for (const [key, value] of Object.entries(request.fields)) {
      formData.append(key, value);
    }
    if (filePart.kind === "blob") {
      formData.append("file", filePart.blob, sanitizeHeaderValue(filePart.filename));
    } else {
      const blob = new Blob([filePart.bytes.slice()], {
        type: filePart.contentType ?? "application/octet-stream",
      });
      formData.append("file", blob, sanitizeHeaderValue(filePart.filename));
    }

    // Never set Content-Type manually when sending FormData.
    return this.execute(
      url,
      { method: "POST", headers, body: formData },
      this.config.uploadTimeoutMs,
      request.signal,
    );
  }

  private async execute(
    url: string,
    init: RequestInit,
    timeoutMs: number,
    externalSignal?: AbortSignal,
  ): Promise<HttpResponse> {
    const controller = new AbortController();
    let timedOut = false;

    const onExternalAbort = () => {
      controller.abort(externalSignal?.reason);
    };

    if (externalSignal) {
      if (externalSignal.aborted) {
        controller.abort(externalSignal.reason);
      } else {
        externalSignal.addEventListener("abort", onExternalAbort, { once: true });
      }
    }

    const timer = setTimeout(() => {
      timedOut = true;
      controller.abort(new Error(`Request timed out after ${timeoutMs}ms.`));
    }, timeoutMs);

    try {
      const response = await this.config.fetch(url, { ...init, signal: controller.signal });
      const body = await response.text();
      const retryAfterMs = parseRetryAfterMs(response.headers.get("retry-after"));
      const contentType = response.headers.get("content-type") ?? undefined;
      return {
        statusCode: response.status,
        body,
        retryAfterMs,
        contentType,
      };
    } catch (error) {
      const rawMessage = error instanceof Error ? error.message : String(error);
      const scrubbed = redactApiKey(rawMessage, this.config.apiKey);
      if (timedOut) {
        throw new NetworkError(
          `Request timed out after ${timeoutMs}ms${scrubbed ? `: ${scrubbed}` : "."}`,
          { isTimeout: true },
        );
      }
      // Do NOT attach the raw underlying error to Error.cause (it may hold unredacted URLs).
      throw new NetworkError(scrubbed || "Network request failed.", { isTimeout: false });
    } finally {
      clearTimeout(timer);
      externalSignal?.removeEventListener("abort", onExternalAbort);
    }
  }
}

export function parseRetryAfterMs(headerValue: string | null): number | undefined {
  if (!headerValue) {
    return undefined;
  }
  const trimmed = headerValue.trim();
  if (trimmed.length === 0) {
    return undefined;
  }

  if (/^\d+(?:\.\d+)?$/.test(trimmed)) {
    const seconds = Number.parseFloat(trimmed);
    if (Number.isFinite(seconds) && seconds >= 0) {
      return Math.round(seconds * 1000);
    }
    return undefined;
  }

  const parsedMs = Date.parse(trimmed);
  if (!Number.isNaN(parsedMs)) {
    return Math.max(0, parsedMs - Date.now());
  }
  return undefined;
}

function createMultipartBoundary(): string {
  const randomPart =
    typeof globalThis.crypto?.randomUUID === "function"
      ? globalThis.crypto.randomUUID().replace(/-/g, "")
      : `${Math.random().toString(16).slice(2)}${Date.now().toString(16)}`;
  return `----DoodStreamBoundary${randomPart}`;
}

function sanitizeHeaderValue(value: string): string {
  return value.replace(/[\r\n]+/g, "").replace(/"/g, "'");
}

function createStreamingMultipartBody(
  boundary: string,
  fields: Readonly<Record<string, string>>,
  filePart: Extract<MultipartFilePart, { kind: "stream" | "stream-factory" }>,
  sourceStream: ReadableStream<Uint8Array>,
): ReadableStream<Uint8Array> {
  const encoder = new TextEncoder();
  const safeFilename = sanitizeHeaderValue(filePart.filename);
  const safeContentType = sanitizeHeaderValue(filePart.contentType ?? "application/octet-stream");

  let preamble = "";
  for (const [name, value] of Object.entries(fields)) {
    const safeName = sanitizeHeaderValue(name);
    preamble +=
      `--${boundary}\r\n` +
      `Content-Disposition: form-data; name="${safeName}"\r\n\r\n` +
      `${value}\r\n`;
  }
  preamble +=
    `--${boundary}\r\n` +
    `Content-Disposition: form-data; name="file"; filename="${safeFilename}"\r\n` +
    `Content-Type: ${safeContentType}\r\n\r\n`;

  const preambleBytes = encoder.encode(preamble);
  const epilogueBytes = encoder.encode(`\r\n--${boundary}--\r\n`);

  let reader: ReadableStreamDefaultReader<Uint8Array> | undefined;
  let phase: "preamble" | "stream" | "epilogue" | "done" = "preamble";

  return new ReadableStream<Uint8Array>({
    async pull(controller) {
      if (phase === "preamble") {
        phase = "stream";
        controller.enqueue(preambleBytes);
        return;
      }

      if (phase === "stream") {
        reader ??= sourceStream.getReader();
        const { value, done } = await reader.read();
        if (done) {
          phase = "epilogue";
          controller.enqueue(epilogueBytes);
          return;
        }
        controller.enqueue(value);
        return;
      }

      if (phase === "epilogue") {
        phase = "done";
        controller.close();
      }
    },
    async cancel(reason) {
      if (reader) {
        await reader.cancel(reason).catch(() => {});
      } else {
        await sourceStream.cancel(reason).catch(() => {});
      }
    },
  });
}
