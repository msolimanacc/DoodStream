package io.github.msolimanacc.doodstream.domain;

public record AccountStat(
        String day,
        long views,
        long downloads,
        String profitViews,
        String profitTotal
) {}
