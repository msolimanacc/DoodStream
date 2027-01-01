import { ValidationError } from "../domain/errors.js";
import type {
  ClonedFile,
  CloneFileOptions,
  ReplayableStreamSource,
  RequestOptions,
  UploadedFile,
  UploadFileOptions,
  UploadInput,
  UploadServer,
} from "../domain/models.js";
import type { HttpTransport, MultipartUploadRequest } from "../domain/ports.js";
import { parseClonedFile, parseUploadedFiles, parseUploadServer } from "../infrastructure/parsers.js";
import { requireHttpUrl, requireNonEmpty } from "./validation.js";

/**
 * Service for two-step dynamic-CDN local uploads and file cloning.
 */
export class UploadService {
  private readonly transport: HttpTransport;
  readonly #apiKey: string;

  constructor(transport: HttpTransport, apiKey: string) {
    this.transport = transport;
    this.#apiKey = apiKey;
  }

  /**
   * Obtains a dynamic CDN upload server URL via `GET /upload/server`.
   */
  async getUploadServer(options?: RequestOptions): Promise<UploadServer> {
    const response = await this.transport.get("/upload/server", {}, true, options?.signal);
    return parseUploadServer(response, this.#apiKey);
  }

  /**
   * Streams a local upload to the dynamic upload server obtained from {@link getUploadServer}.
   *
   * Accepts `Blob | File | Uint8Array | ReadableStream<Uint8Array>`, a replayable
   * `{ filename, getStream: () => ReadableStream<Uint8Array> }`, or a prebuilt `FormData`
   * passthrough (e.g., React Native `{ uri, name, type }` descriptors).
   */
  async uploadToServer(
    uploadServerUrl: string,
    input: UploadInput,
    options?: UploadFileOptions,
  ): Promise<UploadedFile[]> {
    const validatedUrl = requireHttpUrl(uploadServerUrl, "uploadServerUrl").trim();
    const fields: Record<string, string> = { api_key: this.#apiKey };
    if (options?.folderId !== undefined) {
      fields.fld_id = requireNonEmpty(options.folderId, "folderId");
    }

    const request = buildMultipartRequest(validatedUrl, fields, input, options);
    const response = await this.transport.postMultipart(request);
    return parseUploadedFiles(response, this.#apiKey);
  }

  /**
   * High-level upload chaining `GET /upload/server` and `POST {uploadServerUrl}?{api_key}`.
   * Reuses the same `uploadServerUrl` when retrying a replayable upload on HTTP/API `429`.
   */
  async uploadFile(input: UploadInput, options?: UploadFileOptions): Promise<UploadedFile[]> {
    const server = await this.getUploadServer({ signal: options?.signal });
    return this.uploadToServer(server.url, input, options);
  }

  /**
   * Clones an existing video file via `GET /file/clone`.
   */
  async cloneFile(fileCode: string, options?: CloneFileOptions): Promise<ClonedFile> {
    const query: Record<string, string | undefined> = {
      file_code: requireNonEmpty(fileCode, "fileCode"),
    };
    if (options?.folderId !== undefined) {
      query.fld_id = requireNonEmpty(options.folderId, "folderId");
    }

    const response = await this.transport.get("/file/clone", query, false, options?.signal);
    return parseClonedFile(response, this.#apiKey);
  }
}

function buildMultipartRequest(
  absoluteUrl: string,
  fields: Readonly<Record<string, string>>,
  input: UploadInput,
  options?: UploadFileOptions,
): MultipartUploadRequest {
  if (typeof FormData !== "undefined" && input instanceof FormData) {
    return {
      absoluteUrl,
      fields,
      prebuiltFormData: input,
      isReplayable: false,
      signal: options?.signal,
    };
  }

  if (isReplayableStreamSource(input)) {
    const filename = requireNonEmpty(options?.filename ?? input.filename, "filename");
    return {
      absoluteUrl,
      fields,
      filePart: {
        kind: "stream-factory",
        getStream: input.getStream,
        filename,
        contentType: options?.contentType ?? input.contentType,
      },
      isReplayable: true,
      signal: options?.signal,
    };
  }

  if (typeof ReadableStream !== "undefined" && input instanceof ReadableStream) {
    return {
      absoluteUrl,
      fields,
      filePart: {
        kind: "stream",
        stream: input,
        filename: resolveFilename(options?.filename, "upload.bin"),
        contentType: options?.contentType,
      },
      isReplayable: false,
      signal: options?.signal,
    };
  }

  if (input instanceof Uint8Array) {
    return {
      absoluteUrl,
      fields,
      filePart: {
        kind: "bytes",
        bytes: input,
        filename: resolveFilename(options?.filename, "upload.bin"),
        contentType: options?.contentType,
      },
      isReplayable: true,
      signal: options?.signal,
    };
  }

  if (typeof Blob !== "undefined" && input instanceof Blob) {
    const inferredName =
      typeof File !== "undefined" && input instanceof File && input.name
        ? input.name
        : "upload.bin";
    const blob =
      options?.contentType && input.type !== options.contentType
        ? input.slice(0, input.size, options.contentType)
        : input;
    return {
      absoluteUrl,
      fields,
      filePart: {
        kind: "blob",
        blob,
        filename: resolveFilename(options?.filename, inferredName),
      },
      isReplayable: true,
      signal: options?.signal,
    };
  }

  throw new ValidationError(
    "Unsupported upload input. Provide a Blob, File, Uint8Array, ReadableStream<Uint8Array>, replayable { filename, getStream }, or FormData.",
  );
}

function isReplayableStreamSource(input: unknown): input is ReplayableStreamSource {
  return (
    typeof input === "object" &&
    input !== null &&
    "filename" in input &&
    "getStream" in input &&
    typeof (input as ReplayableStreamSource).filename === "string" &&
    typeof (input as ReplayableStreamSource).getStream === "function"
  );
}

function resolveFilename(explicit: string | undefined, fallback: string): string {
  if (explicit === undefined) {
    return fallback;
  }
  return requireNonEmpty(explicit, "filename");
}
