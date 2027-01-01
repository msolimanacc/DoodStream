package io.github.msolimanacc.doodstream.domain;

public record AccountInfo(
        String email,
        String balance,
        long storageUsed,
        Long storageLeft,
        boolean isStorageUnlimited,
        String premiumExpire
) {}
