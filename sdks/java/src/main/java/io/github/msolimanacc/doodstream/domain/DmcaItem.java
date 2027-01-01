package io.github.msolimanacc.doodstream.domain;

public record DmcaItem(
        String fileCode,
        String folderId,
        String reportedOn,
        String disabledOn,
        String protectedEmbed,
        String protectedDownload
) {}
