package io.github.msolimanacc.doodstream.domain;

import java.util.List;

public record EmbedUrlOptions(String posterUrl, List<SubtitleTrack> subtitles, String subtitleJsonUrl) {}
