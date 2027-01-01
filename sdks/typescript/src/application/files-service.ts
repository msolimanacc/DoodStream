import { ValidationError } from "../domain/errors.js";
import type {
  FileImageItem,
  FileInfoItem,
  FileListItem,
  FileListPage,
  FileStatusItem,
  ListFilesOptions,
  RequestOptions,
} from "../domain/models.js";
import type { HttpTransport } from "../domain/ports.js";
import {
  parseBooleanResult,
  parseFileImageList,
  parseFileInfoList,
  parseFileListPage,
  parseFileStatusList,
  parseSearchVideos,
} from "../infrastructure/parsers.js";
import { joinAndValidateFileCodes, requireNonEmpty, requirePositiveInt } from "./validation.js";

/**
 * Service for listing, checking, inspecting, renaming, moving, and searching video files.
 */
export class FileService {
  private readonly transport: HttpTransport;
  readonly #apiKey: string;

  constructor(transport: HttpTransport, apiKey: string) {
    this.transport = transport;
    this.#apiKey = apiKey;
  }

  /**
   * Lists video files via `GET /file/list`.
   */
  async list(options?: ListFilesOptions): Promise<FileListPage> {
    const query: Record<string, string | undefined> = {};
    if (options?.page !== undefined) {
      query.page = String(requirePositiveInt(options.page, "page"));
    }
    if (options?.perPage !== undefined) {
      if (!Number.isInteger(options.perPage) || options.perPage < 1 || options.perPage > 200) {
        throw new ValidationError("perPage must be an integer between 1 and 200.");
      }
      query.per_page = String(options.perPage);
    }
    if (options?.folderId !== undefined) {
      query.fld_id = requireNonEmpty(options.folderId, "folderId");
    }
    if (options?.created !== undefined) {
      query.created = validateCreatedFilter(options.created);
    }

    const response = await this.transport.get("/file/list", query, true, options?.signal);
    return parseFileListPage(response, this.#apiKey);
  }

  /**
   * Checks file status via `GET /file/check` (fixed from legacy `file/status`).
   */
  async checkStatus(
    fileCodes: string | readonly string[],
    options?: RequestOptions,
  ): Promise<FileStatusItem[]> {
    const query = { file_code: joinAndValidateFileCodes(fileCodes) };
    const response = await this.transport.get("/file/check", query, true, options?.signal);
    return parseFileStatusList(response, this.#apiKey);
  }

  /**
   * Retrieves detailed metadata for one or more files via `GET /file/info`.
   */
  async getInfo(
    fileCodes: string | readonly string[],
    options?: RequestOptions,
  ): Promise<FileInfoItem[]> {
    const query = { file_code: joinAndValidateFileCodes(fileCodes) };
    const response = await this.transport.get("/file/info", query, true, options?.signal);
    return parseFileInfoList(response, this.#apiKey);
  }

  /**
   * Retrieves snapshot, thumbnail, and splash image URLs via `GET /file/image`.
   */
  async getImages(
    fileCodes: string | readonly string[],
    options?: RequestOptions,
  ): Promise<FileImageItem[]> {
    const query = { file_code: joinAndValidateFileCodes(fileCodes) };
    const response = await this.transport.get("/file/image", query, true, options?.signal);
    return parseFileImageList(response, this.#apiKey);
  }

  /**
   * Renames a video file via `GET /file/rename`.
   */
  async rename(fileCode: string, title: string, options?: RequestOptions): Promise<boolean> {
    const query = {
      file_code: requireNonEmpty(fileCode, "fileCode"),
      title: requireNonEmpty(title, "title"),
    };
    const response = await this.transport.get("/file/rename", query, false, options?.signal);
    return parseBooleanResult(response, this.#apiKey);
  }

  /**
   * Moves a video file into another folder via `GET /file/move`. Use `"0"` for the root folder.
   */
  async move(fileCode: string, folderId: string, options?: RequestOptions): Promise<boolean> {
    const query = {
      file_code: requireNonEmpty(fileCode, "fileCode"),
      fld_id: requireNonEmpty(folderId, "folderId"),
    };
    const response = await this.transport.get("/file/move", query, false, options?.signal);
    return parseBooleanResult(response, this.#apiKey);
  }

  /**
   * Searches videos via `GET /search/videos`.
   */
  async search(searchTerm: string, options?: RequestOptions): Promise<FileListItem[]> {
    const query = { search_term: requireNonEmpty(searchTerm, "searchTerm") };
    const response = await this.transport.get("/search/videos", query, true, options?.signal);
    return parseSearchVideos(response, this.#apiKey);
  }
}

function validateCreatedFilter(created: string | number): string {
  if (typeof created === "number") {
    if (!Number.isInteger(created) || created < 0) {
      throw new ValidationError("created minutes ago must be a non-negative integer.");
    }
    return String(created);
  }
  if (typeof created === "string") {
    return requireNonEmpty(created, "created");
  }
  throw new ValidationError("created must be a non-empty timestamp string or non-negative integer.");
}
