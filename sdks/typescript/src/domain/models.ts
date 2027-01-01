export interface ResponseMetadata {
  readonly status: number;
  readonly msg: string;
  readonly serverTime: string | null;
}

export interface RequestOptions {
  readonly signal?: AbortSignal;
}

export interface AccountInfo {
  readonly email: string;
  readonly balance: string;
  readonly storageUsed: number;
  readonly storageLeft: number | null;
  readonly isStorageUnlimited: boolean;
  readonly premiumExpire: string | null;
}

export interface AccountStat {
  readonly profitViews: string;
  readonly downloads: number;
  readonly views: number;
  readonly day: string;
  readonly profitTotal: string;
}

export interface AccountStatsOptions extends RequestOptions {
  readonly last?: number;
  readonly fromDate?: string;
  readonly toDate?: string;
}

export interface DmcaItem {
  readonly reportedOn: string;
  readonly protectedDownload: string;
  readonly protectedEmbed: string;
  readonly fileCode: string;
  readonly folderId: string;
  readonly disabledOn: string;
}

export interface DmcaListOptions extends RequestOptions {
  readonly perPage?: number;
  readonly page?: number;
}

export interface UploadServer {
  readonly url: string;
}

export interface UploadedFile {
  readonly downloadUrl: string;
  readonly singleImg: string;
  readonly status: number;
  readonly fileCode: string;
  readonly splashImg: string;
  readonly canPlay: boolean;
  readonly size: number;
  readonly length: number;
  readonly uploaded: string;
  readonly protectedEmbed: string;
  readonly protectedDownload: string;
  readonly title: string;
}

export interface ClonedFile {
  readonly embedUrl: string;
  readonly downloadUrl: string;
  readonly protectedDownload: string;
  readonly protectedEmbed: string;
  readonly fileCode: string;
}

export interface CloneFileOptions extends RequestOptions {
  readonly folderId?: string;
}

export interface ReplayableStreamSource {
  readonly filename: string;
  readonly contentType?: string;
  readonly getStream: () => ReadableStream<Uint8Array>;
}

export type UploadInput =
  | Blob
  | File
  | Uint8Array
  | ReadableStream<Uint8Array>
  | ReplayableStreamSource
  | FormData;

export interface UploadFileOptions extends RequestOptions {
  readonly filename?: string;
  readonly contentType?: string;
  readonly folderId?: string;
}

export interface RemoteUploadAdded {
  readonly fileCode: string;
  readonly newTitle: string;
  readonly totalSlots: number;
  readonly usedSlots: number;
}

export interface RemoteUploadAddOptions extends RequestOptions {
  readonly folderId?: string;
  readonly newTitle?: string;
}

export interface RemoteUploadItem {
  readonly bytesTotal: number;
  readonly created: string;
  readonly remoteUrl: string;
  readonly status: string;
  readonly fileCode: string;
  readonly bytesDownloaded: number;
  readonly folderId: string;
}

export interface RemoteUploadSlots {
  readonly totalSlots: number;
  readonly usedSlots: number;
}

export interface RemoteUploadActionResult {
  readonly msg: string;
  readonly status: number;
  readonly serverTime: string;
}

export interface RemoteUploadActionsOptions extends RequestOptions {
  readonly restartErrors?: boolean;
  readonly clearErrors?: boolean;
  readonly clearAll?: boolean;
  readonly deleteCode?: string;
}

export interface CreatedFolder {
  readonly folderId: string;
}

export interface CreateFolderOptions extends RequestOptions {
  readonly parentId?: string;
}

export interface FolderItem {
  readonly name: string;
  readonly code: string;
  readonly folderId: string;
}

export interface FileListItem {
  readonly downloadUrl: string;
  readonly singleImg: string;
  readonly fileCode: string;
  readonly canPlay: boolean;
  readonly length: number;
  readonly views: number;
  readonly uploaded: string;
  readonly isPublic: boolean;
  readonly folderId: string;
  readonly title: string;
}

export interface FolderContents {
  readonly folders: readonly FolderItem[];
  readonly files: readonly FileListItem[];
}

export interface ListFoldersOptions extends RequestOptions {
  readonly folderId?: string;
  readonly onlyFolders?: boolean;
}

export interface FileListPage {
  readonly totalPages: number;
  readonly resultsTotal: number;
  readonly results: number;
  readonly files: readonly FileListItem[];
}

export interface ListFilesOptions extends RequestOptions {
  readonly page?: number;
  readonly perPage?: number;
  readonly folderId?: string;
  readonly created?: string | number;
}

export interface FileStatusItem {
  readonly status: string;
  readonly fileCode: string;
}

export interface FileInfoItem {
  readonly singleImg: string;
  readonly status: number;
  readonly fileCode: string;
  readonly splashImg: string;
  readonly canPlay: boolean;
  readonly size: number;
  readonly views: number;
  readonly length: number;
  readonly uploaded: string;
  readonly lastView: string | null;
  readonly protectedEmbed: string;
  readonly protectedDownload: string;
  readonly title: string;
}

export interface FileImageItem {
  readonly status: number;
  readonly fileCode: string;
  readonly title: string;
  readonly singleImg: string;
  readonly thumbImg: string;
  readonly splashImg: string;
}

export interface SubtitleTrack {
  readonly fileUrl: string;
  readonly label: string;
}

export interface EmbedUrlOptions {
  readonly posterUrl?: string;
  readonly subtitles?: readonly SubtitleTrack[];
  readonly subtitleJsonUrl?: string;
}
