export { DoodStreamClient } from "./client.js";

export { AccountService } from "./application/account-service.js";
export { ExtrasService } from "./application/extras-service.js";
export { FileService } from "./application/files-service.js";
export { FolderService } from "./application/folders-service.js";
export { RemoteUploadService } from "./application/remote-upload-service.js";
export { UploadService } from "./application/upload-service.js";

export {
  DEFAULT_BASE_DELAY_MS,
  DEFAULT_BASE_URL,
  DEFAULT_EMBED_BASE_URL,
  DEFAULT_JITTER_FACTOR,
  DEFAULT_MAX_DELAY_MS,
  DEFAULT_MAX_RETRIES,
  DEFAULT_TIMEOUT_MS,
  DEFAULT_UPLOAD_TIMEOUT_MS,
  ResolvedDoodStreamConfig,
  type DoodStreamConfig,
  type FetchLike,
  type FormDataFactory,
  type RateLimiter,
  type ResolvedRetryPolicy,
  type RetryPolicy,
  type Sleeper,
} from "./domain/config.js";

export {
  ApiError,
  AuthenticationError,
  DoodStreamError,
  NetworkError,
  NotFoundError,
  RateLimitError,
  REDACTED_MARKER,
  ValidationError,
  type ApiErrorOptions,
  type DoodStreamErrorOptions,
  type NetworkErrorOptions,
  type RateLimitErrorOptions,
} from "./domain/errors.js";

export type {
  AccountInfo,
  AccountStat,
  AccountStatsOptions,
  ClonedFile,
  CloneFileOptions,
  CreatedFolder,
  CreateFolderOptions,
  DmcaItem,
  DmcaListOptions,
  EmbedUrlOptions,
  FileImageItem,
  FileInfoItem,
  FileListItem,
  FileListPage,
  FileStatusItem,
  FolderContents,
  FolderItem,
  ListFilesOptions,
  ListFoldersOptions,
  RemoteUploadActionResult,
  RemoteUploadActionsOptions,
  RemoteUploadAdded,
  RemoteUploadAddOptions,
  RemoteUploadItem,
  RemoteUploadSlots,
  ReplayableStreamSource,
  RequestOptions,
  ResponseMetadata,
  SubtitleTrack,
  UploadedFile,
  UploadFileOptions,
  UploadInput,
  UploadServer,
} from "./domain/models.js";

export type {
  HttpResponse,
  HttpTransport,
  MultipartFilePart,
  MultipartUploadRequest,
} from "./domain/ports.js";
