import { createReadStream } from "node:fs";
import { stat } from "node:fs/promises";
import { basename } from "node:path";
import { Readable } from "node:stream";
import type { DoodStreamClient } from "./client.js";
import { ValidationError } from "./domain/errors.js";
import type {
  ReplayableStreamSource,
  UploadedFile,
  UploadFileOptions,
} from "./domain/models.js";

export interface UploadFileFromPathOptions extends UploadFileOptions {
  /**
   * Optional upload server URL obtained from `client.upload.getUploadServer()`.
   * When omitted, `client.upload.uploadFile(...)` fetches one automatically.
   */
  readonly uploadServerUrl?: string;
}

/**
 * Node.js streaming file upload helper using `node:fs` `createReadStream` + `Readable.toWeb`.
 *
 * The file is never buffered into RAM and is automatically replayable if DoodStream responds
 * with HTTP/API `429` (reusing the same `uploadServerUrl`).
 */
export async function uploadFileFromPath(
  client: DoodStreamClient,
  filePath: string,
  options?: UploadFileFromPathOptions,
): Promise<UploadedFile[]> {
  if (typeof filePath !== "string" || filePath.trim().length === 0) {
    throw new ValidationError("filePath is required and cannot be empty or whitespace.");
  }

  const info = await stat(filePath);
  if (!info.isFile()) {
    throw new ValidationError(`filePath must refer to a regular file: ${filePath}`);
  }

  const source: ReplayableStreamSource = {
    filename: options?.filename ?? basename(filePath),
    contentType: options?.contentType,
    getStream: () => Readable.toWeb(createReadStream(filePath)) as ReadableStream<Uint8Array>,
  };

  if (options?.uploadServerUrl !== undefined) {
    return client.upload.uploadToServer(options.uploadServerUrl, source, options);
  }
  return client.upload.uploadFile(source, options);
}
