package io.github.msolimanacc.doodstream.domain;

public record RemoteUploadAdded(
        String fileCode,
        String newTitle,
        long totalSlots,
        long usedSlots
) {}
