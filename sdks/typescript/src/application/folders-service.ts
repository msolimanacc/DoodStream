import type {
  CreatedFolder,
  CreateFolderOptions,
  FolderContents,
  ListFoldersOptions,
  RequestOptions,
} from "../domain/models.js";
import type { HttpTransport } from "../domain/ports.js";
import {
  parseBooleanResult,
  parseCreatedFolder,
  parseFolderContents,
} from "../infrastructure/parsers.js";
import { requireNonEmpty } from "./validation.js";

/**
 * Service for creating, renaming, and listing DoodStream folders.
 */
export class FolderService {
  private readonly transport: HttpTransport;
  readonly #apiKey: string;

  constructor(transport: HttpTransport, apiKey: string) {
    this.transport = transport;
    this.#apiKey = apiKey;
  }

  /**
   * Creates a folder via `GET /folder/create`.
   */
  async create(name: string, options?: CreateFolderOptions): Promise<CreatedFolder> {
    const query: Record<string, string | undefined> = {
      name: requireNonEmpty(name, "name"),
    };
    if (options?.parentId !== undefined) {
      query.parent_id = requireNonEmpty(options.parentId, "parentId");
    }

    const response = await this.transport.get("/folder/create", query, false, options?.signal);
    return parseCreatedFolder(response, this.#apiKey);
  }

  /**
   * Renames a folder via `GET /folder/rename`.
   */
  async rename(folderId: string, name: string, options?: RequestOptions): Promise<boolean> {
    const query = {
      fld_id: requireNonEmpty(folderId, "folderId"),
      name: requireNonEmpty(name, "name"),
    };
    const response = await this.transport.get("/folder/rename", query, false, options?.signal);
    return parseBooleanResult(response, this.#apiKey);
  }

  /**
   * Lists folders and files within a parent folder via `GET /folder/list`. Defaults `fld_id` to `"0"` (root).
   */
  async list(options?: ListFoldersOptions): Promise<FolderContents> {
    const folderId = options?.folderId !== undefined ? requireNonEmpty(options.folderId, "folderId") : "0";
    const query: Record<string, string | undefined> = {
      fld_id: folderId,
    };
    if (options?.onlyFolders !== undefined) {
      query.only_folders = options.onlyFolders ? "1" : "0";
    }

    const response = await this.transport.get("/folder/list", query, true, options?.signal);
    return parseFolderContents(response, this.#apiKey);
  }
}
