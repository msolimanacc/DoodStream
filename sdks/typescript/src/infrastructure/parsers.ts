import {
  ApiError,
  AuthenticationError,
  NotFoundError,
  RateLimitError,
} from "../domain/errors.js";
import type {
  AccountInfo,
  AccountStat,
  ClonedFile,
  CreatedFolder,
  DmcaItem,
  FileImageItem,
  FileInfoItem,
  FileListItem,
  FileListPage,
  FileStatusItem,
  FolderContents,
  FolderItem,
  RemoteUploadActionResult,
  RemoteUploadAdded,
  RemoteUploadItem,
  RemoteUploadSlots,
  UploadedFile,
  UploadServer,
} from "../domain/models.js";
import type { HttpResponse } from "../domain/ports.js";
import { createRedactedSnippet, redactApiKey } from "./redact.js";

type JsonObject = Record<string, unknown>;

interface ParsedEnvelope {
  readonly root: JsonObject;
  readonly status: number;
  readonly msg: string;
  readonly serverTime: string | null;
}

/**
 * Attempts to read the numeric envelope `status` (accepting int or numeric string) without throwing.
 */
export function tryReadEnvelopeStatus(body: string): number | undefined {
  if (!body || body.trim().length === 0) {
    return undefined;
  }
  try {
    const parsed: unknown = JSON.parse(body);
    if (!isObject(parsed)) {
      return undefined;
    }
    return parseOptionalInt(parsed.status);
  } catch {
    return undefined;
  }
}

export function parseAccountInfo(response: HttpResponse, apiKey: string): AccountInfo {
  const env = parseAndValidateEnvelope(response, apiKey);
  const result = requireObject(env.root.result, "account/info result", response, apiKey);
  const storageLeftInfo = parseStorageLeft(result.storage_left);
  const premiumExpire = asNullableString(result.premim_expire) ?? asNullableString(result.premium_expire);

  return {
    email: asString(result.email),
    balance: asDecimalString(result.balance),
    storageUsed: parseRequiredInt(result.storage_used, "storage_used", response, apiKey),
    storageLeft: storageLeftInfo.storageLeft,
    isStorageUnlimited: storageLeftInfo.isStorageUnlimited,
    premiumExpire,
  };
}

export function parseAccountStats(response: HttpResponse, apiKey: string): AccountStat[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const raw = env.root.result;
  // Quirk #3: "Not enough reports data" returns "result": {} instead of []
  if (raw === null || raw === undefined || (isObject(raw) && Object.keys(raw).length === 0)) {
    return [];
  }
  if (!Array.isArray(raw)) {
    throw unexpectedShapeError("Expected array or empty object for account/stats result.", response, apiKey);
  }
  return raw.map((item) => {
    const obj = requireObject(item, "account/stats item", response, apiKey);
    return {
      profitViews: asDecimalString(obj.profit_views),
      downloads: parseRequiredInt(obj.downloads, "downloads", response, apiKey),
      views: parseRequiredInt(obj.views, "views", response, apiKey),
      day: asString(obj.day),
      profitTotal: asDecimalString(obj.profit_total),
    };
  });
}

export function parseDmcaList(response: HttpResponse, apiKey: string): DmcaItem[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const list = asArrayOrEmpty(env.root.result, "dmca/list result", response, apiKey);
  return list.map((item) => {
    const obj = requireObject(item, "dmca/list item", response, apiKey);
    return {
      reportedOn: asString(obj.reported_on),
      protectedDownload: asString(obj.protected_download),
      protectedEmbed: asString(obj.protected_embed),
      fileCode: asString(obj.file_code ?? obj.filecode),
      folderId: asString(obj.fld_id ?? obj.folder_id),
      disabledOn: asString(obj.disabled_on),
    };
  });
}

export function parseUploadServer(response: HttpResponse, apiKey: string): UploadServer {
  const env = parseAndValidateEnvelope(response, apiKey);
  const url = asString(env.root.result).trim();
  if (!url) {
    throw unexpectedShapeError("Upload server URL was missing from response.", response, apiKey);
  }
  return { url };
}

export function parseUploadedFiles(response: HttpResponse, apiKey: string): UploadedFile[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const list = asArrayOrEmpty(env.root.result, "upload result", response, apiKey);
  return list.map((item) => {
    const obj = requireObject(item, "uploaded file item", response, apiKey);
    return {
      downloadUrl: asString(obj.download_url),
      singleImg: asString(obj.single_img),
      status: parseRequiredInt(obj.status, "status", response, apiKey),
      fileCode: asString(obj.filecode ?? obj.file_code),
      splashImg: asString(obj.splash_img),
      canPlay: parseBooleanFlag(obj.canplay),
      size: parseRequiredInt(obj.size, "size", response, apiKey),
      length: parseRequiredInt(obj.length, "length", response, apiKey),
      uploaded: asString(obj.uploaded),
      protectedEmbed: asString(obj.protected_embed),
      protectedDownload: asString(obj.protected_dl ?? obj.protected_download),
      title: asString(obj.title),
    };
  });
}

export function parseClonedFile(response: HttpResponse, apiKey: string): ClonedFile {
  const env = parseAndValidateEnvelope(response, apiKey);
  const obj = requireObject(env.root.result, "file/clone result", response, apiKey);
  return {
    embedUrl: asString(obj.embed_url),
    downloadUrl: asString(obj.download_url),
    protectedDownload: asString(obj.protected_download ?? obj.protected_dl),
    protectedEmbed: asString(obj.protected_embed),
    fileCode: asString(obj.filecode ?? obj.file_code),
  };
}

export function parseRemoteUploadAdded(response: HttpResponse, apiKey: string): RemoteUploadAdded {
  const env = parseAndValidateEnvelope(response, apiKey);
  const obj = requireObject(env.root.result, "upload/url result", response, apiKey);
  return {
    fileCode: asString(obj.filecode ?? obj.file_code),
    newTitle: asString(env.root.new_title),
    totalSlots: parseRequiredInt(env.root.total_slots, "total_slots", response, apiKey),
    usedSlots: parseRequiredInt(env.root.used_slots, "used_slots", response, apiKey),
  };
}

export function parseRemoteUploadList(response: HttpResponse, apiKey: string): RemoteUploadItem[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const list = asArrayOrEmpty(env.root.result, "urlupload list result", response, apiKey);
  return list.map((item) => {
    const obj = requireObject(item, "remote upload item", response, apiKey);
    return {
      bytesTotal: parseRequiredInt(obj.bytes_total, "bytes_total", response, apiKey),
      created: asString(obj.created),
      remoteUrl: asString(obj.remote_url),
      status: asString(obj.status),
      fileCode: asString(obj.file_code ?? obj.filecode),
      bytesDownloaded: parseRequiredInt(obj.bytes_downloaded, "bytes_downloaded", response, apiKey),
      folderId: asString(obj.folder_id ?? obj.fld_id),
    };
  });
}

export function parseRemoteUploadSlots(response: HttpResponse, apiKey: string): RemoteUploadSlots {
  const env = parseAndValidateEnvelope(response, apiKey);
  return {
    totalSlots: parseRequiredInt(env.root.total_slots, "total_slots", response, apiKey),
    usedSlots: parseRequiredInt(env.root.used_slots, "used_slots", response, apiKey),
  };
}

export function parseRemoteUploadActionResult(
  response: HttpResponse,
  apiKey: string,
): RemoteUploadActionResult {
  const env = parseAndValidateEnvelope(response, apiKey);
  return {
    msg: env.msg,
    status: env.status,
    serverTime: env.serverTime ?? "",
  };
}

export function parseCreatedFolder(response: HttpResponse, apiKey: string): CreatedFolder {
  const env = parseAndValidateEnvelope(response, apiKey);
  const obj = requireObject(env.root.result, "folder/create result", response, apiKey);
  return {
    folderId: asString(obj.fld_id ?? obj.folder_id),
  };
}

export function parseBooleanResult(response: HttpResponse, apiKey: string): boolean {
  const env = parseAndValidateEnvelope(response, apiKey);
  const raw = env.root.result;
  if (typeof raw === "boolean") {
    return raw;
  }
  if (typeof raw === "string") {
    const normalized = raw.trim().toLowerCase();
    if (normalized === "true") return true;
    if (normalized === "false") return false;
  }
  throw unexpectedShapeError("Expected boolean or string boolean result.", response, apiKey);
}

export function parseFolderContents(response: HttpResponse, apiKey: string): FolderContents {
  const env = parseAndValidateEnvelope(response, apiKey);
  const obj = requireObject(env.root.result, "folder/list result", response, apiKey);
  const foldersRaw = asArrayOrEmpty(obj.folders, "folder/list folders", response, apiKey);
  const filesRaw = asArrayOrEmpty(obj.files, "folder/list files", response, apiKey);

  const folders: FolderItem[] = foldersRaw.map((item) => {
    const f = requireObject(item, "folder item", response, apiKey);
    return {
      name: asString(f.name),
      code: asString(f.code),
      folderId: asString(f.fld_id ?? f.folder_id),
    };
  });

  const files = filesRaw.map((item) => parseFileListItem(item, response, apiKey));
  return { folders, files };
}

export function parseFileListPage(response: HttpResponse, apiKey: string): FileListPage {
  const env = parseAndValidateEnvelope(response, apiKey);
  const obj = requireObject(env.root.result, "file/list result", response, apiKey);
  const filesRaw = asArrayOrEmpty(obj.files, "file/list files", response, apiKey);
  return {
    totalPages: parseRequiredInt(obj.total_pages, "total_pages", response, apiKey),
    resultsTotal: parseRequiredInt(obj.results_total, "results_total", response, apiKey),
    results: parseRequiredInt(obj.results, "results", response, apiKey),
    files: filesRaw.map((item) => parseFileListItem(item, response, apiKey)),
  };
}

export function parseFileStatusList(response: HttpResponse, apiKey: string): FileStatusItem[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const list = asArrayOrEmpty(env.root.result, "file/check result", response, apiKey);
  return list.map((item) => {
    const obj = requireObject(item, "file status item", response, apiKey);
    return {
      status: asString(obj.status),
      fileCode: asString(obj.filecode ?? obj.file_code),
    };
  });
}

export function parseFileInfoList(response: HttpResponse, apiKey: string): FileInfoItem[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const list = asArrayOrEmpty(env.root.result, "file/info result", response, apiKey);
  return list.map((item) => {
    const obj = requireObject(item, "file info item", response, apiKey);
    return {
      singleImg: asString(obj.single_img),
      status: parseRequiredInt(obj.status, "status", response, apiKey),
      fileCode: asString(obj.filecode ?? obj.file_code),
      splashImg: asString(obj.splash_img),
      canPlay: parseBooleanFlag(obj.canplay),
      size: parseRequiredInt(obj.size, "size", response, apiKey),
      views: parseRequiredInt(obj.views, "views", response, apiKey),
      length: parseRequiredInt(obj.length, "length", response, apiKey),
      uploaded: asString(obj.uploaded),
      lastView: asNullableString(obj.last_view),
      protectedEmbed: asString(obj.protected_embed),
      protectedDownload: asString(obj.protected_dl ?? obj.protected_download),
      title: asString(obj.title),
    };
  });
}

export function parseFileImageList(response: HttpResponse, apiKey: string): FileImageItem[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const list = asArrayOrEmpty(env.root.result, "file/image result", response, apiKey);
  return list.map((item) => {
    const obj = requireObject(item, "file image item", response, apiKey);
    return {
      status: parseRequiredInt(obj.status, "status", response, apiKey),
      fileCode: asString(obj.filecode ?? obj.file_code),
      title: asString(obj.title),
      singleImg: asString(obj.single_img),
      thumbImg: asString(obj.thumb_img),
      splashImg: asString(obj.splash_img),
    };
  });
}

export function parseSearchVideos(response: HttpResponse, apiKey: string): FileListItem[] {
  const env = parseAndValidateEnvelope(response, apiKey);
  const raw = env.root.result;
  // Quirk #7: docs show "true", some responses return {}, "", or null; live API returns array
  if (raw === null || raw === undefined) {
    return [];
  }
  if (typeof raw === "string") {
    const normalized = raw.trim().toLowerCase();
    if (normalized === "" || normalized === "true" || normalized === "false") {
      return [];
    }
    throw unexpectedShapeError("Expected array or empty placeholder for search/videos result.", response, apiKey);
  }
  if (isObject(raw)) {
    if (Object.keys(raw).length === 0) {
      return [];
    }
    throw unexpectedShapeError("Expected array or empty placeholder for search/videos result.", response, apiKey);
  }
  if (!Array.isArray(raw)) {
    throw unexpectedShapeError("Expected array or empty placeholder for search/videos result.", response, apiKey);
  }
  return raw.map((item) => parseFileListItem(item, response, apiKey));
}

function parseFileListItem(item: unknown, response: HttpResponse, apiKey: string): FileListItem {
  const obj = requireObject(item, "file list item", response, apiKey);
  return {
    downloadUrl: asString(obj.download_url),
    singleImg: asString(obj.single_img),
    fileCode: asString(obj.file_code ?? obj.filecode),
    canPlay: parseBooleanFlag(obj.canplay),
    length: parseRequiredInt(obj.length, "length", response, apiKey),
    views: parseRequiredInt(obj.views, "views", response, apiKey),
    uploaded: asString(obj.uploaded),
    isPublic: parseBooleanFlag(obj.public),
    folderId: asString(obj.fld_id ?? obj.folder_id),
    title: asString(obj.title),
  };
}

function parseAndValidateEnvelope(response: HttpResponse, apiKey: string): ParsedEnvelope {
  let parsed: unknown;
  try {
    parsed = JSON.parse(response.body);
  } catch {
    const snippet = createRedactedSnippet(response.body, apiKey);
    throwMappedError(
      response.statusCode,
      redactApiKey(
        snippet
          ? `Non-JSON response (HTTP ${response.statusCode}): ${snippet}`
          : `Non-JSON response (HTTP ${response.statusCode}).`,
        apiKey,
      ),
      undefined,
      undefined,
      snippet,
      response.retryAfterMs,
    );
  }

  if (!isObject(parsed)) {
    const snippet = createRedactedSnippet(response.body, apiKey);
    throwMappedError(
      response.statusCode,
      `Unexpected non-object JSON response (HTTP ${response.statusCode}).`,
      undefined,
      undefined,
      snippet,
      response.retryAfterMs,
    );
  }

  const envelopeStatus = parseOptionalInt(parsed.status);
  const rawMsg = typeof parsed.msg === "string" ? parsed.msg : "";
  const msg = redactApiKey(rawMsg, apiKey);
  const serverTime = asNullableString(parsed.server_time);
  const isHttpOk = response.statusCode >= 200 && response.statusCode < 300;
  const effectiveStatus = isHttpOk
    ? (envelopeStatus ?? response.statusCode)
    : envelopeStatus === 401 ||
        envelopeStatus === 403 ||
        envelopeStatus === 404 ||
        envelopeStatus === 429
      ? envelopeStatus
      : response.statusCode;

  if (isHttpOk && envelopeStatus === undefined) {
    const snippet = createRedactedSnippet(response.body, apiKey);
    const errorMessage = msg
      ? `DoodStream API response is missing numeric 'status' field (HTTP ${response.statusCode}): ${msg}`
      : `DoodStream API response is missing numeric 'status' field (HTTP ${response.statusCode}).`;
    throwMappedError(
      response.statusCode,
      errorMessage,
      msg || undefined,
      serverTime ?? undefined,
      snippet,
      response.retryAfterMs,
    );
  }

  if (!isHttpOk || envelopeStatus !== 200) {
    const snippet = createRedactedSnippet(response.body, apiKey);
    const errorMessage = msg
      ? `DoodStream API error (${effectiveStatus}): ${msg}`
      : `DoodStream API error (${effectiveStatus}).`;
    throwMappedError(
      effectiveStatus,
      errorMessage,
      msg || undefined,
      serverTime ?? undefined,
      snippet,
      response.retryAfterMs,
    );
  }

  return {
    root: parsed,
    status: envelopeStatus,
    msg,
    serverTime,
  };
}

function throwMappedError(
  status: number,
  message: string,
  apiMessage: string | undefined,
  serverTime: string | undefined,
  bodySnippet: string | undefined,
  retryAfterMs: number | undefined,
): never {
  const lowerMsg = apiMessage?.toLowerCase() ?? "";
  if (
    status === 401 ||
    status === 403 ||
    lowerMsg.includes("invalid key") ||
    lowerMsg.includes("invalid api key") ||
    lowerMsg.includes("wrong auth")
  ) {
    throw new AuthenticationError(message, { status, apiMessage, serverTime });
  }
  if (status === 429) {
    throw new RateLimitError(message, { status, apiMessage, serverTime, retryAfterMs });
  }
  if (status === 404) {
    throw new NotFoundError(message, { status, apiMessage, serverTime });
  }
  throw new ApiError(message, { status, apiMessage, serverTime, bodySnippet });
}

function parseStorageLeft(value: unknown): {
  storageLeft: number | null;
  isStorageUnlimited: boolean;
} {
  if (typeof value === "string" && value.trim().toLowerCase() === "unlimited") {
    return { storageLeft: null, isStorageUnlimited: true };
  }
  if (value === null || value === undefined || value === "") {
    return { storageLeft: null, isStorageUnlimited: false };
  }
  const parsed = parseOptionalInt(value);
  return { storageLeft: parsed ?? null, isStorageUnlimited: false };
}

function parseOptionalInt(value: unknown): number | undefined {
  if (typeof value === "number" && Number.isFinite(value)) {
    return Math.trunc(value);
  }
  if (typeof value === "string") {
    const trimmed = value.trim();
    if (/^-?\d+$/.test(trimmed)) {
      const parsed = Number.parseInt(trimmed, 10);
      if (Number.isSafeInteger(parsed)) {
        return parsed;
      }
    }
  }
  return undefined;
}

function parseRequiredInt(
  value: unknown,
  fieldName: string,
  response: HttpResponse,
  apiKey: string,
): number {
  const parsed = parseOptionalInt(value);
  if (parsed === undefined) {
    throw unexpectedShapeError(`Expected integer field '${fieldName}'.`, response, apiKey);
  }
  return parsed;
}

function parseBooleanFlag(value: unknown): boolean {
  if (typeof value === "boolean") return value;
  if (typeof value === "number") return value !== 0;
  if (typeof value === "string") {
    const normalized = value.trim().toLowerCase();
    return normalized === "1" || normalized === "true";
  }
  return false;
}

function asString(value: unknown): string {
  if (typeof value === "string") return value;
  if (value === null || value === undefined) return "";
  return String(value);
}

function asNullableString(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value === "string") {
    return value.length === 0 ? null : value;
  }
  return String(value);
}

function asDecimalString(value: unknown): string {
  if (typeof value === "string") return value;
  if (typeof value === "number") return String(value);
  return "";
}

function isObject(value: unknown): value is JsonObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requireObject(
  value: unknown,
  label: string,
  response: HttpResponse,
  apiKey: string,
): JsonObject {
  if (!isObject(value)) {
    throw unexpectedShapeError(`Expected object for ${label}.`, response, apiKey);
  }
  return value;
}

function asArrayOrEmpty(
  value: unknown,
  label: string,
  response: HttpResponse,
  apiKey: string,
): unknown[] {
  if (value === null || value === undefined) {
    return [];
  }
  if (!Array.isArray(value)) {
    throw unexpectedShapeError(`Expected array for ${label}.`, response, apiKey);
  }
  return value;
}

function unexpectedShapeError(
  message: string,
  response: HttpResponse,
  apiKey: string,
): ApiError {
  return new ApiError(redactApiKey(message, apiKey), {
    status: response.statusCode,
    bodySnippet: createRedactedSnippet(response.body, apiKey),
  });
}
