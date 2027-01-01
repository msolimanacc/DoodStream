package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Folder endpoints: {@code /folder/create}, {@code /folder/rename}, and {@code /folder/list}.
 */
public final class FolderService {

    private final HttpTransport transport;
    private final String apiKey;

    public FolderService(HttpTransport transport, String apiKey) {
        this.transport = transport;
        this.apiKey = apiKey;
    }

    public CreatedFolder create(String name) {
        return create(name, null);
    }

    public CreatedFolder create(String name, String parentId) {
        Map<String, String> query = new LinkedHashMap<>();
        query.put("name", ValidationUtils.requireNonEmpty(name, "name"));
        if (parentId != null && !parentId.isBlank()) {
            query.put("parent_id", parentId.trim());
        }
        HttpResponse resp = transport.get("/folder/create", query, false);
        return DoodStreamJson.parseCreatedFolder(resp, apiKey);
    }

    public boolean rename(String folderId, String name) {
        Map<String, String> query = new LinkedHashMap<>();
        query.put("fld_id", ValidationUtils.requireNonEmpty(folderId, "fld_id"));
        query.put("name", ValidationUtils.requireNonEmpty(name, "name"));
        HttpResponse resp = transport.get("/folder/rename", query, false);
        return DoodStreamJson.parseBoolResult(resp, apiKey);
    }

    public FolderContents list() {
        return list("0", null);
    }

    public FolderContents list(String folderId) {
        return list(folderId, null);
    }

    public FolderContents list(String folderId, Boolean onlyFolders) {
        Map<String, String> query = new LinkedHashMap<>();
        String cleanFolderId = (folderId == null || folderId.isBlank()) ? "0" : folderId.trim();
        query.put("fld_id", cleanFolderId);
        if (onlyFolders != null) {
            query.put("only_folders", onlyFolders ? "1" : "0");
        }
        HttpResponse resp = transport.get("/folder/list", query, true);
        return DoodStreamJson.parseFolderContents(resp, apiKey);
    }
}
