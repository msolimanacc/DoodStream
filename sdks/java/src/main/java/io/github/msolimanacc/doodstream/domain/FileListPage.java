package io.github.msolimanacc.doodstream.domain;

import java.util.List;

public record FileListPage(long totalPages, long resultsTotal, long results, List<FileListItem> files) {
    public FileListPage {
        files = files == null ? List.of() : List.copyOf(files);
    }
}
