package io.github.msolimanacc.doodstream.domain;

public record FileInfoItem(
        int status,
        String fileCode,
        String title,
        long size,
        long length,
        long views,
        boolean canPlay,
        String uploaded,
        String lastView,
        String protectedEmbed,
        String protectedDownload,
        String singleImg,
        String splashImg
) {}
