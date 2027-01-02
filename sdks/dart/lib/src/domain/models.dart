/// Verified envelope metadata returned on every DoodStream response.
class ResponseMetadata {
  const ResponseMetadata({
    required this.status,
    required this.msg,
    this.serverTime,
  });

  final int status;
  final String msg;
  final String? serverTime;
}

/// Account profile and storage quota (`GET /account/info`).
class AccountInfo {
  const AccountInfo({
    required this.email,
    required this.balance,
    required this.storageUsed,
    required this.storageLeft,
    required this.isStorageUnlimited,
    required this.premiumExpire,
  });

  final String email;

  /// Exact decimal balance string (avoids floating-point drift).
  final String balance;

  final int storageUsed;

  /// Remaining bytes, or `null` when unlimited or absent.
  final int? storageLeft;

  final bool isStorageUnlimited;

  /// Premium expiration timestamp mapped from `premim_expire` with fallback to `premium_expire`.
  final String? premiumExpire;
}

/// Single daily statistics report row (`GET /account/stats`).
class AccountStat {
  const AccountStat({
    required this.day,
    required this.views,
    required this.downloads,
    required this.profitViews,
    required this.profitTotal,
  });

  final String day;
  final int views;
  final int downloads;

  /// Exact decimal string.
  final String profitViews;

  /// Exact decimal string.
  final String profitTotal;
}

/// DMCA takedown list entry (`GET /dmca/list`).
class DmcaItem {
  const DmcaItem({
    required this.fileCode,
    required this.folderId,
    required this.reportedOn,
    required this.disabledOn,
    required this.protectedEmbed,
    required this.protectedDownload,
  });

  final String fileCode;
  final String folderId;
  final String reportedOn;
  final String disabledOn;
  final String protectedEmbed;
  final String protectedDownload;
}

/// Dynamic CDN upload endpoint returned by `GET /upload/server`.
class UploadServer {
  const UploadServer({required this.url});

  final String url;
}

/// Metadata for a newly uploaded local file (`POST {uploadServerUrl}`).
class UploadedFile {
  const UploadedFile({
    required this.downloadUrl,
    required this.singleImg,
    required this.status,
    required this.fileCode,
    required this.splashImg,
    required this.canPlay,
    required this.size,
    required this.length,
    required this.uploaded,
    required this.protectedEmbed,
    required this.protectedDownload,
    required this.title,
  });

  final String downloadUrl;
  final String singleImg;
  final int status;
  final String fileCode;
  final String splashImg;
  final bool canPlay;
  final int size;
  final int length;
  final String uploaded;
  final String protectedEmbed;
  final String protectedDownload;
  final String title;
}

/// Metadata for a cloned file (`GET /file/clone`).
class ClonedFile {
  const ClonedFile({
    required this.embedUrl,
    required this.downloadUrl,
    required this.protectedDownload,
    required this.protectedEmbed,
    required this.fileCode,
  });

  final String embedUrl;
  final String downloadUrl;
  final String protectedDownload;
  final String protectedEmbed;
  final String fileCode;
}

/// Queued remote upload details and slot usage (`GET /upload/url`).
class RemoteUploadAdded {
  const RemoteUploadAdded({
    required this.fileCode,
    required this.newTitle,
    required this.totalSlots,
    required this.usedSlots,
  });

  final String fileCode;
  final String newTitle;
  final int totalSlots;
  final int usedSlots;
}

/// Remote upload queue item (`GET /urlupload/list`, `GET /urlupload/status`).
class RemoteUploadItem {
  const RemoteUploadItem({
    required this.bytesTotal,
    required this.created,
    required this.remoteUrl,
    required this.status,
    required this.fileCode,
    required this.bytesDownloaded,
    required this.folderId,
  });

  final int bytesTotal;
  final String created;
  final String remoteUrl;
  final String status;
  final String fileCode;
  final int bytesDownloaded;
  final String folderId;
}

/// Remote upload slot counts (`GET /urlupload/slots`).
class RemoteUploadSlots {
  const RemoteUploadSlots({
    required this.totalSlots,
    required this.usedSlots,
  });

  final int totalSlots;
  final int usedSlots;
}

/// Envelope result returned by `GET /urlupload/actions`.
class RemoteUploadActionResult {
  const RemoteUploadActionResult({
    required this.msg,
    required this.status,
    this.serverTime,
  });

  final String msg;
  final int status;
  final String? serverTime;
}

/// Created folder result (`GET /folder/create`).
class CreatedFolder {
  const CreatedFolder({required this.folderId});

  final String folderId;
}

/// Folder metadata item (`GET /folder/list`).
class FolderItem {
  const FolderItem({
    required this.name,
    required this.code,
    required this.folderId,
  });

  final String name;
  final String code;
  final String folderId;
}

/// Video entry returned by `GET /file/list`, `GET /folder/list`, and `GET /search/videos`.
class FileListItem {
  const FileListItem({
    required this.downloadUrl,
    required this.singleImg,
    required this.fileCode,
    required this.canPlay,
    required this.length,
    required this.views,
    required this.uploaded,
    required this.isPublic,
    required this.folderId,
    required this.title,
  });

  final String downloadUrl;
  final String singleImg;
  final String fileCode;
  final bool canPlay;
  final int length;
  final int views;
  final String uploaded;

  /// Mapped from upstream reserved keyword `"public"`.
  final bool isPublic;

  final String folderId;
  final String title;
}

/// Folders and files inside a folder (`GET /folder/list`).
class FolderContents {
  const FolderContents({
    required this.folders,
    required this.files,
  });

  final List<FolderItem> folders;
  final List<FileListItem> files;
}

/// Paginated file listing (`GET /file/list`).
class FileListPage {
  const FileListPage({
    required this.totalPages,
    required this.resultsTotal,
    required this.results,
    required this.files,
  });

  final int totalPages;
  final int resultsTotal;
  final int results;
  final List<FileListItem> files;
}

/// File availability status item (`GET /file/check`).
class FileStatusItem {
  const FileStatusItem({
    required this.status,
    required this.fileCode,
  });

  final String status;
  final String fileCode;
}

/// Detailed file metadata item (`GET /file/info`).
class FileInfoItem {
  const FileInfoItem({
    required this.singleImg,
    required this.status,
    required this.fileCode,
    required this.splashImg,
    required this.canPlay,
    required this.size,
    required this.views,
    required this.length,
    required this.uploaded,
    required this.lastView,
    required this.protectedEmbed,
    required this.protectedDownload,
    required this.title,
  });

  final String singleImg;
  final int status;
  final String fileCode;
  final String splashImg;
  final bool canPlay;
  final int size;
  final int views;
  final int length;
  final String uploaded;

  /// `null` when upstream sends `""` or `null`.
  final String? lastView;

  final String protectedEmbed;
  final String protectedDownload;
  final String title;
}

/// File thumbnail and splash image URLs (`GET /file/image`).
class FileImageItem {
  const FileImageItem({
    required this.status,
    required this.fileCode,
    required this.title,
    required this.singleImg,
    required this.thumbImg,
    required this.splashImg,
  });

  final int status;
  final String fileCode;
  final String title;
  final String singleImg;
  final String thumbImg;
  final String splashImg;
}

/// Remote subtitle track descriptor for `ExtrasService`.
class SubtitleTrack {
  const SubtitleTrack({
    required this.fileUrl,
    required this.label,
  });

  final String fileUrl;
  final String label;
}

/// Options for `ExtrasService.buildEmbedUrl`.
class EmbedUrlOptions {
  const EmbedUrlOptions({
    this.posterUrl,
    this.subtitles,
    this.subtitleJsonUrl,
  });

  final String? posterUrl;
  final List<SubtitleTrack>? subtitles;
  final String? subtitleJsonUrl;
}
