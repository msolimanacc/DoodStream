package io.github.msolimanacc.doodstream.domain;

public record UploadedFile(
        int status,
        String fileCode,
        String title,
        long size,
        long length,
        boolean canPlay,
        String uploaded,
        String downloadUrl,
        String protectedEmbed,
        String protectedDownload,
        String singleImg,
        String splashImg
) {}
