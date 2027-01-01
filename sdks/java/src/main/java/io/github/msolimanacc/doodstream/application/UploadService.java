package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson;

import java.io.InputStream;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.function.Supplier;

/**
 * Upload endpoints: {@code /upload/server}, {@code POST {uploadServerUrl}?{api_key}}, and {@code /file/clone},
 * plus streaming {@code uploadFile(...)} helpers.
 */
public final class UploadService {

    private final HttpTransport transport;
    private final String apiKey;

    public UploadService(HttpTransport transport, String apiKey) {
        this.transport = transport;
        this.apiKey = apiKey;
    }

    public UploadServer getUploadServer() {
        HttpResponse resp = transport.get("/upload/server", Map.of(), true);
        return DoodStreamJson.parseUploadServer(resp, apiKey);
    }

    public List<UploadedFile> uploadLocalFile(String uploadServerUrl, MultipartFilePart filePart, String folderId) {
        String cleanUrl = ValidationUtils.validateHttpUrl(uploadServerUrl, "uploadServerUrl");
        Objects.requireNonNull(filePart, "filePart must not be null");
        Map<String, String> fields = new LinkedHashMap<>();
        fields.put("api_key", apiKey);
        if (folderId != null && !folderId.isBlank()) {
            fields.put("fld_id", folderId.trim());
        }
        HttpResponse resp = transport.postMultipart(cleanUrl, fields, filePart);
        return DoodStreamJson.parseUploadedFiles(resp, apiKey);
    }

    public ClonedFile cloneFile(String fileCode) {
        return cloneFile(fileCode, null);
    }

    public ClonedFile cloneFile(String fileCode, String folderId) {
        Map<String, String> query = new LinkedHashMap<>();
        query.put("file_code", ValidationUtils.requireNonEmpty(fileCode, "file_code"));
        if (folderId != null && !folderId.isBlank()) {
            query.put("fld_id", folderId.trim());
        }
        HttpResponse resp = transport.get("/file/clone", query, false);
        return DoodStreamJson.parseClonedFile(resp, apiKey);
    }

    /**
     * Streams a local file from disk (replayable on HTTP/API 429, reusing the same {@code uploadServerUrl}).
     */
    public List<UploadedFile> uploadFile(Path filePath) {
        return uploadFile(filePath, null);
    }

    /**
     * Streams a local file from disk (replayable on HTTP/API 429, reusing the same {@code uploadServerUrl}).
     */
    public List<UploadedFile> uploadFile(Path filePath, String folderId) {
        UploadServer server = getUploadServer();
        MultipartFilePart part = MultipartFilePart.fromPath(filePath);
        return uploadLocalFile(server.url(), part, folderId);
    }

    /**
     * Streams a non-replayable {@link InputStream} without RAM buffering (never retried on 429).
     */
    public List<UploadedFile> uploadFile(InputStream stream, String fileName, String folderId) {
        UploadServer server = getUploadServer();
        MultipartFilePart part = MultipartFilePart.fromStream(stream, fileName);
        return uploadLocalFile(server.url(), part, folderId);
    }

    /**
     * Streams a replayable {@link Supplier} of {@link InputStream} (retried on 429 reusing the same {@code uploadServerUrl}).
     */
    public List<UploadedFile> uploadFile(Supplier<InputStream> streamFactory, String fileName, String folderId) {
        UploadServer server = getUploadServer();
        MultipartFilePart part = MultipartFilePart.fromStreamFactory(streamFactory, fileName);
        return uploadLocalFile(server.url(), part, folderId);
    }
}
