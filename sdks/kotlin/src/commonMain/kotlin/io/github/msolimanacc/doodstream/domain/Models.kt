package io.github.msolimanacc.doodstream.domain

import kotlinx.serialization.Serializable

@Serializable
data class ResponseMetadata(
    val status: Int,
    val msg: String,
    val serverTime: String?,
)

@Serializable
data class AccountInfo(
    val email: String,
    val balance: String,
    val storageUsed: Long,
    val storageLeft: Long?,
    val isStorageUnlimited: Boolean,
    val premiumExpire: String?,
)

@Serializable
data class AccountStat(
    val day: String,
    val views: Long,
    val downloads: Long,
    val profitViews: String,
    val profitTotal: String,
)

@Serializable
data class DmcaItem(
    val fileCode: String,
    val folderId: String,
    val reportedOn: String,
    val disabledOn: String,
    val protectedEmbed: String,
    val protectedDownload: String,
)

@Serializable
data class UploadServer(
    val url: String,
)

@Serializable
data class UploadedFile(
    val downloadUrl: String,
    val singleImg: String,
    val status: Int,
    val fileCode: String,
    val splashImg: String,
    val canPlay: Boolean,
    val size: Long,
    val length: Long,
    val uploaded: String,
    val protectedEmbed: String,
    val protectedDownload: String,
    val title: String,
)

@Serializable
data class ClonedFile(
    val embedUrl: String,
    val downloadUrl: String,
    val protectedDownload: String,
    val protectedEmbed: String,
    val fileCode: String,
)

@Serializable
data class RemoteUploadAdded(
    val fileCode: String,
    val newTitle: String,
    val totalSlots: Long,
    val usedSlots: Long,
)

@Serializable
data class RemoteUploadItem(
    val bytesTotal: Long,
    val created: String,
    val remoteUrl: String,
    val status: String,
    val fileCode: String,
    val bytesDownloaded: Long,
    val folderId: String,
)

@Serializable
data class RemoteUploadSlots(
    val totalSlots: Long,
    val usedSlots: Long,
)

@Serializable
data class RemoteUploadActionResult(
    val msg: String,
    val status: Int,
    val serverTime: String?,
)

@Serializable
data class CreatedFolder(
    val folderId: String,
)

@Serializable
data class FolderItem(
    val name: String,
    val code: String,
    val folderId: String,
)

@Serializable
data class FileListItem(
    val downloadUrl: String,
    val singleImg: String,
    val fileCode: String,
    val canPlay: Boolean,
    val length: Long,
    val views: Long,
    val uploaded: String,
    val isPublic: Boolean,
    val folderId: String,
    val title: String,
)

@Serializable
data class FolderContents(
    val folders: List<FolderItem>,
    val files: List<FileListItem>,
)

@Serializable
data class FileListPage(
    val totalPages: Int,
    val resultsTotal: Long,
    val results: Int,
    val files: List<FileListItem>,
)

@Serializable
data class FileStatusItem(
    val status: String,
    val fileCode: String,
)

@Serializable
data class FileInfoItem(
    val singleImg: String,
    val status: Int,
    val fileCode: String,
    val splashImg: String,
    val canPlay: Boolean,
    val size: Long,
    val views: Long,
    val length: Long,
    val uploaded: String,
    val lastView: String?,
    val protectedEmbed: String,
    val protectedDownload: String,
    val title: String,
)

@Serializable
data class FileImageItem(
    val status: Int,
    val fileCode: String,
    val title: String,
    val singleImg: String,
    val thumbImg: String,
    val splashImg: String,
)

@Serializable
data class SubtitleTrack(
    val fileUrl: String,
    val label: String,
)

@Serializable
data class EmbedUrlOptions(
    val posterUrl: String? = null,
    val subtitles: List<SubtitleTrack>? = null,
    val subtitleJsonUrl: String? = null,
)
