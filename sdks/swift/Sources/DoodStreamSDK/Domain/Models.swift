import Foundation

/// Verified API envelope metadata.
public struct ResponseMetadata: Sendable, Equatable {
    public let status: Int
    public let msg: String
    public let serverTime: String?

    public init(status: Int, msg: String, serverTime: String?) {
        self.status = status
        self.msg = msg
        self.serverTime = serverTime
    }
}

/// Account metadata returned by `GET /account/info`.
public struct AccountInfo: Sendable, Equatable {
    public let email: String
    /// Exact decimal string (for example `"12.50000"`).
    public let balance: String
    public let storageUsed: Int64
    /// `nil` when upstream reports `"unlimited"` or omits the value.
    public let storageLeft: Int64?
    public let isStorageUnlimited: Bool
    /// Normalized from upstream `premim_expire` with fallback to `premium_expire` when missing/null/`""`.
    public let premiumExpire: String?

    public init(
        email: String,
        balance: String,
        storageUsed: Int64,
        storageLeft: Int64?,
        isStorageUnlimited: Bool,
        premiumExpire: String?
    ) {
        self.email = email
        self.balance = balance
        self.storageUsed = storageUsed
        self.storageLeft = storageLeft
        self.isStorageUnlimited = isStorageUnlimited
        self.premiumExpire = premiumExpire
    }
}

/// Daily account report entry returned by `GET /account/stats`.
public struct AccountStat: Sendable, Equatable {
    public let day: String
    public let views: Int64
    public let downloads: Int64
    public let profitViews: String
    public let profitTotal: String

    public init(day: String, views: Int64, downloads: Int64, profitViews: String, profitTotal: String) {
        self.day = day
        self.views = views
        self.downloads = downloads
        self.profitViews = profitViews
        self.profitTotal = profitTotal
    }
}

/// DMCA report item returned by `GET /dmca/list`.
public struct DmcaItem: Sendable, Equatable {
    public let fileCode: String
    public let folderId: String
    public let reportedOn: String
    public let disabledOn: String
    public let protectedEmbed: String
    public let protectedDownload: String

    public init(
        fileCode: String,
        folderId: String,
        reportedOn: String,
        disabledOn: String,
        protectedEmbed: String,
        protectedDownload: String
    ) {
        self.fileCode = fileCode
        self.folderId = folderId
        self.reportedOn = reportedOn
        self.disabledOn = disabledOn
        self.protectedEmbed = protectedEmbed
        self.protectedDownload = protectedDownload
    }
}

/// Upload endpoint URL returned by `GET /upload/server`.
public struct UploadServer: Sendable, Equatable {
    public let url: String

    public init(url: String) {
        self.url = url
    }
}

/// Uploaded video metadata returned by `POST {uploadServerUrl}`.
public struct UploadedFile: Sendable, Equatable {
    public let downloadUrl: String
    public let singleImg: String
    public let status: Int
    public let fileCode: String
    public let splashImg: String
    public let canPlay: Bool
    public let size: Int64
    public let length: Int64
    public let uploaded: String
    public let protectedEmbed: String
    public let protectedDownload: String
    public let title: String

    public init(
        downloadUrl: String,
        singleImg: String,
        status: Int,
        fileCode: String,
        splashImg: String,
        canPlay: Bool,
        size: Int64,
        length: Int64,
        uploaded: String,
        protectedEmbed: String,
        protectedDownload: String,
        title: String
    ) {
        self.downloadUrl = downloadUrl
        self.singleImg = singleImg
        self.status = status
        self.fileCode = fileCode
        self.splashImg = splashImg
        self.canPlay = canPlay
        self.size = size
        self.length = length
        self.uploaded = uploaded
        self.protectedEmbed = protectedEmbed
        self.protectedDownload = protectedDownload
        self.title = title
    }
}

/// Cloned file result returned by `GET /file/clone`.
public struct ClonedFile: Sendable, Equatable {
    public let embedUrl: String
    public let downloadUrl: String
    public let protectedDownload: String
    public let protectedEmbed: String
    public let fileCode: String

    public init(
        embedUrl: String,
        downloadUrl: String,
        protectedDownload: String,
        protectedEmbed: String,
        fileCode: String
    ) {
        self.embedUrl = embedUrl
        self.downloadUrl = downloadUrl
        self.protectedDownload = protectedDownload
        self.protectedEmbed = protectedEmbed
        self.fileCode = fileCode
    }
}

/// Queued remote upload result returned by `GET /upload/url`.
public struct RemoteUploadAdded: Sendable, Equatable {
    public let fileCode: String
    public let newTitle: String
    public let totalSlots: Int64
    public let usedSlots: Int64

    public init(fileCode: String, newTitle: String, totalSlots: Int64, usedSlots: Int64) {
        self.fileCode = fileCode
        self.newTitle = newTitle
        self.totalSlots = totalSlots
        self.usedSlots = usedSlots
    }
}

/// Remote upload queue entry returned by `GET /urlupload/list` and `GET /urlupload/status`.
public struct RemoteUploadItem: Sendable, Equatable {
    public let bytesTotal: Int64
    public let created: String
    public let remoteUrl: String
    public let status: String
    public let fileCode: String
    public let bytesDownloaded: Int64
    public let folderId: String

    public init(
        bytesTotal: Int64,
        created: String,
        remoteUrl: String,
        status: String,
        fileCode: String,
        bytesDownloaded: Int64,
        folderId: String
    ) {
        self.bytesTotal = bytesTotal
        self.created = created
        self.remoteUrl = remoteUrl
        self.status = status
        self.fileCode = fileCode
        self.bytesDownloaded = bytesDownloaded
        self.folderId = folderId
    }
}

/// Remote upload slot usage returned by `GET /urlupload/slots`.
public struct RemoteUploadSlots: Sendable, Equatable {
    public let totalSlots: Int64
    public let usedSlots: Int64

    public init(totalSlots: Int64, usedSlots: Int64) {
        self.totalSlots = totalSlots
        self.usedSlots = usedSlots
    }
}

/// Envelope-only action result returned by `GET /urlupload/actions`.
public struct RemoteUploadActionResult: Sendable, Equatable {
    public let msg: String
    public let status: Int
    public let serverTime: String?

    public init(msg: String, status: Int, serverTime: String?) {
        self.msg = msg
        self.status = status
        self.serverTime = serverTime
    }
}

/// Newly created folder returned by `GET /folder/create`.
public struct CreatedFolder: Sendable, Equatable {
    public let folderId: String

    public init(folderId: String) {
        self.folderId = folderId
    }
}

/// Folder metadata entry inside `FolderContents`.
public struct FolderItem: Sendable, Equatable {
    public let name: String
    public let code: String
    public let folderId: String

    public init(name: String, code: String, folderId: String) {
        self.name = name
        self.code = code
        self.folderId = folderId
    }
}

/// Normalized file summary item used by `folder/list`, `file/list`, and `search/videos`.
public struct FileListItem: Sendable, Equatable {
    public let downloadUrl: String
    public let singleImg: String
    public let fileCode: String
    public let canPlay: Bool
    public let length: Int64
    public let views: Int64
    public let uploaded: String
    /// Mapped from upstream `"public"` field (`"1"`/`"0"`, `"true"`/`"false"`, or JSON boolean).
    public let isPublic: Bool
    public let folderId: String
    public let title: String

    public init(
        downloadUrl: String,
        singleImg: String,
        fileCode: String,
        canPlay: Bool,
        length: Int64,
        views: Int64,
        uploaded: String,
        isPublic: Bool,
        folderId: String,
        title: String
    ) {
        self.downloadUrl = downloadUrl
        self.singleImg = singleImg
        self.fileCode = fileCode
        self.canPlay = canPlay
        self.length = length
        self.views = views
        self.uploaded = uploaded
        self.isPublic = isPublic
        self.folderId = folderId
        self.title = title
    }
}

/// Folder listing returned by `GET /folder/list`.
public struct FolderContents: Sendable, Equatable {
    public let folders: [FolderItem]
    public let files: [FileListItem]

    public init(folders: [FolderItem], files: [FileListItem]) {
        self.folders = folders
        self.files = files
    }
}

/// Paginated file listing returned by `GET /file/list`.
public struct FileListPage: Sendable, Equatable {
    public let totalPages: Int
    public let resultsTotal: Int64
    public let results: Int
    public let files: [FileListItem]

    public init(totalPages: Int, resultsTotal: Int64, results: Int, files: [FileListItem]) {
        self.totalPages = totalPages
        self.resultsTotal = resultsTotal
        self.results = results
        self.files = files
    }
}

/// File availability entry returned by `GET /file/check`.
public struct FileStatusItem: Sendable, Equatable {
    public let status: String
    public let fileCode: String

    public init(status: String, fileCode: String) {
        self.status = status
        self.fileCode = fileCode
    }
}

/// Detailed file metadata entry returned by `GET /file/info`.
public struct FileInfoItem: Sendable, Equatable {
    public let singleImg: String
    public let status: Int
    public let fileCode: String
    public let splashImg: String
    public let canPlay: Bool
    public let size: Int64
    public let views: Int64
    public let length: Int64
    public let uploaded: String
    /// `nil` when upstream returns `""` or `null`.
    public let lastView: String?
    public let protectedEmbed: String
    public let protectedDownload: String
    public let title: String

    public init(
        singleImg: String,
        status: Int,
        fileCode: String,
        splashImg: String,
        canPlay: Bool,
        size: Int64,
        views: Int64,
        length: Int64,
        uploaded: String,
        lastView: String?,
        protectedEmbed: String,
        protectedDownload: String,
        title: String
    ) {
        self.singleImg = singleImg
        self.status = status
        self.fileCode = fileCode
        self.splashImg = splashImg
        self.canPlay = canPlay
        self.size = size
        self.views = views
        self.length = length
        self.uploaded = uploaded
        self.lastView = lastView
        self.protectedEmbed = protectedEmbed
        self.protectedDownload = protectedDownload
        self.title = title
    }
}

/// Image URLs returned by `GET /file/image`.
public struct FileImageItem: Sendable, Equatable {
    public let status: Int
    public let fileCode: String
    public let title: String
    public let singleImg: String
    public let thumbImg: String
    public let splashImg: String

    public init(
        status: Int,
        fileCode: String,
        title: String,
        singleImg: String,
        thumbImg: String,
        splashImg: String
    ) {
        self.status = status
        self.fileCode = fileCode
        self.title = title
        self.singleImg = singleImg
        self.thumbImg = thumbImg
        self.splashImg = splashImg
    }
}

/// Subtitle track definition for `ExtrasService`.
public struct SubtitleTrack: Sendable, Equatable {
    public let fileUrl: String
    public let label: String

    public init(fileUrl: String, label: String) {
        self.fileUrl = fileUrl
        self.label = label
    }
}

/// Options for `ExtrasService.buildEmbedUrl`.
///
/// Supplying both `subtitles` and `subtitleJsonUrl` throws `DoodStreamError.validation`.
public struct EmbedUrlOptions: Sendable, Equatable {
    public let posterUrl: String?
    public let subtitles: [SubtitleTrack]?
    public let subtitleJsonUrl: String?

    public init(
        posterUrl: String? = nil,
        subtitles: [SubtitleTrack]? = nil,
        subtitleJsonUrl: String? = nil
    ) {
        self.posterUrl = posterUrl
        self.subtitles = subtitles
        self.subtitleJsonUrl = subtitleJsonUrl
    }
}
