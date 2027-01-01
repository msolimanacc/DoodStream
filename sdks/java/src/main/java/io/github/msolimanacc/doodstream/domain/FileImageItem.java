package io.github.msolimanacc.doodstream.domain;

public record FileImageItem(
        int status,
        String fileCode,
        String title,
        String singleImg,
        String thumbImg,
        String splashImg
) {}
