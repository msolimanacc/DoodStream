package io.github.msolimanacc.doodstream.domain;

public record RemoteUploadItem(
        String fileCode,
        String folderId,
        String remoteUrl,
        String status,
        long bytesTotal,
        long bytesDownloaded,
        String created
) {}
