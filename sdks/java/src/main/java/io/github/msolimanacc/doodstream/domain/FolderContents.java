package io.github.msolimanacc.doodstream.domain;

import java.util.List;

public record FolderContents(List<FolderItem> folders, List<FileListItem> files) {
    public FolderContents {
        folders = folders == null ? List.of() : List.copyOf(folders);
        files = files == null ? List.of() : List.copyOf(files);
    }
}
