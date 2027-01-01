package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Remote upload endpoints: {@code /upload/url}, {@code /urlupload/list}, {@code /urlupload/status},
 * {@code /urlupload/slots}, and {@code /urlupload/actions}.
 */
public final class RemoteUploadService {

    private final HttpTransport transport;
    private final String apiKey;

    public RemoteUploadService(HttpTransport transport, String apiKey) {
        this.transport = transport;
        this.apiKey = apiKey;
    }

    public RemoteUploadAdded add(String remoteUrl) {
        return add(remoteUrl, null);
    }

    public RemoteUploadAdded add(String remoteUrl, AddRemoteUploadOptions options) {
        Map<String, String> query = new LinkedHashMap<>();
        query.put("url", ValidationUtils.validateHttpUrl(remoteUrl, "url"));
        if (options != null) {
            if (options.folderId() != null && !options.folderId().isBlank()) {
                query.put("fld_id", options.folderId().trim());
            }
            if (options.newTitle() != null && !options.newTitle().isBlank()) {
                query.put("new_title", options.newTitle().trim());
            }
        }
        HttpResponse resp = transport.get("/upload/url", query, false);
        return DoodStreamJson.parseRemoteUploadAdded(resp, apiKey);
    }

    public List<RemoteUploadItem> list() {
        HttpResponse resp = transport.get("/urlupload/list", Map.of(), true);
        return DoodStreamJson.parseRemoteUploadItems(resp, apiKey);
    }

    public List<RemoteUploadItem> getStatus(String fileCode) {
        Map<String, String> query = Map.of("file_code", ValidationUtils.requireNonEmpty(fileCode, "file_code"));
        HttpResponse resp = transport.get("/urlupload/status", query, true);
        return DoodStreamJson.parseRemoteUploadItems(resp, apiKey);
    }

    public RemoteUploadSlots getSlots() {
        HttpResponse resp = transport.get("/urlupload/slots", Map.of(), true);
        return DoodStreamJson.parseRemoteUploadSlots(resp, apiKey);
    }

    public RemoteUploadActionResult performActions(RemoteUploadActionOptions options) {
        if (options == null) {
            throw new ValidationException("actions", "RemoteUploadActionOptions must not be null.");
        }
        Map<String, String> query = new LinkedHashMap<>();
        if (options.restartErrors()) {
            query.put("restart_errors", "1");
        }
        if (options.clearErrors()) {
            query.put("clear_errors", "1");
        }
        if (options.clearAll()) {
            query.put("clear_all", "1");
        }
        if (options.deleteCode() != null && !options.deleteCode().isBlank()) {
            query.put("delete_code", options.deleteCode().trim());
        }
        if (query.isEmpty()) {
            throw new ValidationException("actions", "At least one remote upload action must be specified.");
        }
        HttpResponse resp = transport.get("/urlupload/actions", query, false);
        return DoodStreamJson.parseRemoteUploadActionResult(resp, apiKey);
    }

    public RemoteUploadActionResult restartErrors() {
        return performActions(new RemoteUploadActionOptions(true, false, false, null));
    }

    public RemoteUploadActionResult clearErrors() {
        return performActions(new RemoteUploadActionOptions(false, true, false, null));
    }

    public RemoteUploadActionResult clearAll() {
        return performActions(new RemoteUploadActionOptions(false, false, true, null));
    }

    public RemoteUploadActionResult deleteTransfer(String fileCode) {
        return performActions(new RemoteUploadActionOptions(
                false, false, false, ValidationUtils.requireNonEmpty(fileCode, "file_code")));
    }
}
