import { ValidationError } from "../domain/errors.js";
import type {
  RemoteUploadActionResult,
  RemoteUploadActionsOptions,
  RemoteUploadAdded,
  RemoteUploadAddOptions,
  RemoteUploadItem,
  RemoteUploadSlots,
  RequestOptions,
} from "../domain/models.js";
import type { HttpTransport } from "../domain/ports.js";
import {
  parseRemoteUploadActionResult,
  parseRemoteUploadAdded,
  parseRemoteUploadList,
  parseRemoteUploadSlots,
} from "../infrastructure/parsers.js";
import { requireHttpUrl, requireNonEmpty } from "./validation.js";

/**
 * Service for managing DoodStream remote URL uploads and queue actions.
 */
export class RemoteUploadService {
  private readonly transport: HttpTransport;
  readonly #apiKey: string;

  constructor(transport: HttpTransport, apiKey: string) {
    this.transport = transport;
    this.#apiKey = apiKey;
  }

  /**
   * Queues a remote URL upload via `GET /upload/url`.
   */
  async add(url: string, options?: RemoteUploadAddOptions): Promise<RemoteUploadAdded> {
    const query: Record<string, string | undefined> = {
      url: requireHttpUrl(url, "url").trim(),
    };
    if (options?.folderId !== undefined) {
      query.fld_id = requireNonEmpty(options.folderId, "folderId");
    }
    if (options?.newTitle !== undefined) {
      query.new_title = requireNonEmpty(options.newTitle, "newTitle");
    }

    const response = await this.transport.get("/upload/url", query, false, options?.signal);
    return parseRemoteUploadAdded(response, this.#apiKey);
  }

  /**
   * Lists queued remote uploads via `GET /urlupload/list`.
   */
  async list(options?: RequestOptions): Promise<RemoteUploadItem[]> {
    const response = await this.transport.get("/urlupload/list", {}, true, options?.signal);
    return parseRemoteUploadList(response, this.#apiKey);
  }

  /**
   * Retrieves status details for a remote upload transfer via `GET /urlupload/status`.
   */
  async getStatus(fileCode: string, options?: RequestOptions): Promise<RemoteUploadItem[]> {
    const query = { file_code: requireNonEmpty(fileCode, "fileCode") };
    const response = await this.transport.get("/urlupload/status", query, true, options?.signal);
    return parseRemoteUploadList(response, this.#apiKey);
  }

  /**
   * Retrieves remote upload slot utilization via `GET /urlupload/slots`.
   */
  async getSlots(options?: RequestOptions): Promise<RemoteUploadSlots> {
    const response = await this.transport.get("/urlupload/slots", {}, true, options?.signal);
    return parseRemoteUploadSlots(response, this.#apiKey);
  }

  /**
   * Runs one or more queue management actions via `GET /urlupload/actions`.
   */
  async performActions(options: RemoteUploadActionsOptions): Promise<RemoteUploadActionResult> {
    if (
      options?.restartErrors === undefined &&
      options?.clearErrors === undefined &&
      options?.clearAll === undefined &&
      options?.deleteCode === undefined
    ) {
      throw new ValidationError("At least one remote upload action must be specified.");
    }

    const query: Record<string, string | undefined> = {};
    if (options.restartErrors !== undefined) {
      query.restart_errors = options.restartErrors ? "1" : "0";
    }
    if (options.clearErrors !== undefined) {
      query.clear_errors = options.clearErrors ? "1" : "0";
    }
    if (options.clearAll !== undefined) {
      query.clear_all = options.clearAll ? "1" : "0";
    }
    if (options.deleteCode !== undefined) {
      query.delete_code = requireNonEmpty(options.deleteCode, "deleteCode");
    }

    const response = await this.transport.get("/urlupload/actions", query, false, options.signal);
    return parseRemoteUploadActionResult(response, this.#apiKey);
  }

  /**
   * Restarts all errored remote uploads.
   */
  restartErrors(options?: RequestOptions): Promise<RemoteUploadActionResult> {
    return this.performActions({ restartErrors: true, signal: options?.signal });
  }

  /**
   * Clears all errored remote uploads.
   */
  clearErrors(options?: RequestOptions): Promise<RemoteUploadActionResult> {
    return this.performActions({ clearErrors: true, signal: options?.signal });
  }

  /**
   * Clears all pending/queued remote uploads.
   */
  clearAll(options?: RequestOptions): Promise<RemoteUploadActionResult> {
    return this.performActions({ clearAll: true, signal: options?.signal });
  }

  /**
   * Deletes a specific remote upload transfer by file code.
   */
  deleteTransfer(fileCode: string, options?: RequestOptions): Promise<RemoteUploadActionResult> {
    return this.performActions({
      deleteCode: requireNonEmpty(fileCode, "fileCode"),
      signal: options?.signal,
    });
  }
}
