package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * File endpoints: {@code /file/list}, {@code /file/check}, {@code /file/info}, {@code /file/image},
 * {@code /file/rename}, {@code /file/move}, and {@code /search/videos}.
 */
public final class FileService {

    private final HttpTransport transport;
    private final String apiKey;

    public FileService(HttpTransport transport, String apiKey) {
        this.transport = transport;
        this.apiKey = apiKey;
    }

    public FileListPage list() {
        return list(null);
    }

    public FileListPage list(ListFilesOptions options) {
        Map<String, String> query = new LinkedHashMap<>();
        if (options != null) {
            if (options.page() != null) {
                ValidationUtils.requirePositive(options.page(), "page");
                query.put("page", Integer.toString(options.page()));
            }
            if (options.perPage() != null) {
                ValidationUtils.requireRange(options.perPage(), 1, 200, "per_page");
                query.put("per_page", Integer.toString(options.perPage()));
            }
            if (options.folderId() != null && !options.folderId().isBlank()) {
                query.put("fld_id", options.folderId().trim());
            }
            if (options.created() != null) {
                query.put("created", ValidationUtils.validateCreatedFilter(options.created()));
            }
        }
        HttpResponse resp = transport.get("/file/list", query, true);
        return DoodStreamJson.parseFileListPage(resp, apiKey);
    }

    public List<FileStatusItem> checkStatus(String fileCode) {
        return checkStatus(List.of(ValidationUtils.requireNonEmpty(fileCode, "file_code")));
    }

    public List<FileStatusItem> checkStatus(List<String> fileCodes) {
        Map<String, String> query = Map.of("file_code", ValidationUtils.validateFileCodes(fileCodes));
        HttpResponse resp = transport.get("/file/check", query, true);
        return DoodStreamJson.parseFileStatusList(resp, apiKey);
    }

    public List<FileInfoItem> getInfo(String fileCode) {
        return getInfo(List.of(ValidationUtils.requireNonEmpty(fileCode, "file_code")));
    }

    public List<FileInfoItem> getInfo(List<String> fileCodes) {
        Map<String, String> query = Map.of("file_code", ValidationUtils.validateFileCodes(fileCodes));
        HttpResponse resp = transport.get("/file/info", query, true);
        return DoodStreamJson.parseFileInfoList(resp, apiKey);
    }

    public List<FileImageItem> getImages(String fileCode) {
        return getImages(List.of(ValidationUtils.requireNonEmpty(fileCode, "file_code")));
    }

    public List<FileImageItem> getImages(List<String> fileCodes) {
        Map<String, String> query = Map.of("file_code", ValidationUtils.validateFileCodes(fileCodes));
        HttpResponse resp = transport.get("/file/image", query, true);
        return DoodStreamJson.parseFileImageList(resp, apiKey);
    }

    public boolean rename(String fileCode, String title) {
        Map<String, String> query = new LinkedHashMap<>();
        query.put("file_code", ValidationUtils.requireNonEmpty(fileCode, "file_code"));
        query.put("title", ValidationUtils.requireNonEmpty(title, "title"));
        HttpResponse resp = transport.get("/file/rename", query, false);
        return DoodStreamJson.parseBoolResult(resp, apiKey);
    }

    public boolean move(String fileCode, String folderId) {
        Map<String, String> query = new LinkedHashMap<>();
        query.put("file_code", ValidationUtils.requireNonEmpty(fileCode, "file_code"));
        query.put("fld_id", ValidationUtils.requireNonEmpty(folderId, "fld_id"));
        HttpResponse resp = transport.get("/file/move", query, false);
        return DoodStreamJson.parseBoolResult(resp, apiKey);
    }

    public List<FileListItem> search(String searchTerm) {
        Map<String, String> query = Map.of("search_term", ValidationUtils.requireNonEmpty(searchTerm, "search_term"));
        HttpResponse resp = transport.get("/search/videos", query, true);
        return DoodStreamJson.parseSearchVideos(resp, apiKey);
    }
}
