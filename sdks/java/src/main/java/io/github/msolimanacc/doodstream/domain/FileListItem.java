package io.github.msolimanacc.doodstream.domain;

public record FileListItem(
        String fileCode,
        String folderId,
        String title,
        String downloadUrl,
        String singleImg,
        boolean canPlay,
        long length,
        long views,
        String uploaded,
        boolean isPublic
) {}
