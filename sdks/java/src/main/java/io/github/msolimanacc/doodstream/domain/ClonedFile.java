package io.github.msolimanacc.doodstream.domain;

public record ClonedFile(
        String fileCode,
        String embedUrl,
        String downloadUrl,
        String protectedEmbed,
        String protectedDownload
) {}
