package io.github.msolimanacc.doodstream.infrastructure;

import io.github.msolimanacc.doodstream.domain.*;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Jackson 3 JSON envelope validator and strict normalizer for all 21 DoodStream API operations.
 */
public final class DoodStreamJson {

    private static final JsonMapper MAPPER = JsonMapper.builder().build();

    private DoodStreamJson() {}

    public record ParsedEnvelope(JsonNode root, ResponseMetadata metadata) {}

    public static Integer tryReadEnvelopeStatus(String body) {
        if (body == null || body.isBlank()) {
            return null;
        }
        String trimmed = body.trim();
        if (!trimmed.startsWith("{")) {
            return null;
        }
        try {
            JsonNode root = MAPPER.readTree(trimmed);
            if (root == null || !root.isObject()) {
                return null;
            }
            return parseStatusCode(root.get("status"));
        } catch (JacksonException ignored) {
            return null;
        }
    }

    public static boolean isApiLevelRateLimit(HttpResponse response) {
        if (response == null) {
            return false;
        }
        if (response.statusCode() == 429) {
            return true;
        }
        Integer envStatus = tryReadEnvelopeStatus(response.body());
        return envStatus != null && envStatus == 429;
    }

    public static ParsedEnvelope parseEnvelope(HttpResponse response, String apiKey) {
        String body = response.body() == null ? "" : response.body();
        String trimmed = body.trim();
        if (trimmed.isEmpty() || !trimmed.startsWith("{")) {
            throw nonJsonError(response, apiKey);
        }

        final JsonNode root;
        try {
            root = MAPPER.readTree(trimmed);
        } catch (JacksonException ignored) {
            throw nonJsonError(response, apiKey);
        }

        if (root == null || !root.isObject()) {
            throw nonJsonError(response, apiKey);
        }

        String apiMsg = ApiKeyRedactor.redact(readString(root, "msg"), apiKey);
        String serverTime = readString(root, "server_time");
        String snippet = ApiKeyRedactor.createSnippet(body, apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
        Integer envStatus = parseStatusCode(root.get("status"));

        if (envStatus == null) {
            int effectiveStatus = response.statusCode() > 0 ? response.statusCode() : 200;
            boolean is2xx = response.statusCode() <= 0 || (response.statusCode() >= 200 && response.statusCode() < 300);
            boolean statusMissingOrNull = isNullOrMissing(root.get("status"));
            if (response.statusCode() == 401 || response.statusCode() == 403
                    || (is2xx && statusMissingOrNull && isAuthFailureMsg(apiMsg))) {
                String msg = apiMsg.isEmpty() ? "Authentication failed." : apiMsg;
                throw new AuthenticationException(msg, effectiveStatus, apiMsg, serverTime, snippet, apiKey);
            }
            if (response.statusCode() == 429) {
                throw new RateLimitException(
                        firstNonEmpty(apiMsg, snippet, "Too Many Requests"),
                        429, apiMsg, serverTime, snippet, response.retryAfter(), apiKey);
            }
            if (response.statusCode() == 404) {
                throw new NotFoundException(
                        firstNonEmpty(apiMsg, snippet, "Not Found"),
                        404, apiMsg, serverTime, snippet, apiKey);
            }
            String errMsg = snippet.isEmpty()
                    ? "Response envelope is missing a valid integer status."
                    : "Response envelope is missing a valid integer status. Body: " + snippet;
            throw new ApiException(errMsg, effectiveStatus, apiMsg, serverTime, snippet, apiKey);
        }

        int httpStatus = response.statusCode();
        if (httpStatus >= 300 || (httpStatus > 0 && httpStatus < 200)) {
            int effectiveStatus = switch (envStatus) {
                case 401, 403, 404, 429 -> envStatus;
                default -> httpStatus;
            };
            throw mapEnvelopeError(effectiveStatus, apiMsg, serverTime, snippet, apiKey, response.retryAfter());
        }

        if (envStatus != 200) {
            throw mapEnvelopeError(envStatus, apiMsg, serverTime, snippet, apiKey, response.retryAfter());
        }

        return new ParsedEnvelope(root, new ResponseMetadata(envStatus, apiMsg, serverTime));
    }

    public static AccountInfo parseAccountInfo(HttpResponse response, String apiKey) {
        JsonNode root = parseEnvelope(response, apiKey).root();
        JsonNode r = requireObject(root.get("result"), apiKey, "account/info result");

        long storageUsed = readLong(r, apiKey, "storage_used");
        Long storageLeft = null;
        boolean isUnlimited = false;
        JsonNode leftNode = r.get("storage_left");
        if (leftNode != null && !leftNode.isNull() && !leftNode.isMissingNode()) {
            if (leftNode.isString() && "unlimited".equalsIgnoreCase(leftNode.asString().trim())) {
                isUnlimited = true;
            } else {
                storageLeft = parseLongNode(leftNode, apiKey, "storage_left");
            }
        }

        return new AccountInfo(
                readString(r, "email"),
                readString(r, "balance"),
                storageUsed,
                storageLeft,
                isUnlimited,
                readNullableString(r, "premim_expire", "premium_expire")
        );
    }

    public static List<AccountStat> parseAccountStats(HttpResponse response, String apiKey) {
        JsonNode root = parseEnvelope(response, apiKey).root();
        JsonNode res = root.get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        if (res.isObject()) {
            if (res.isEmpty()) {
                return List.of();
            }
            String snippet = ApiKeyRedactor.createSnippet(res.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
            throw new ApiException("Unexpected non-empty object for account/stats result.", 200, "", "", snippet, apiKey);
        }
        if (!res.isArray()) {
            String snippet = ApiKeyRedactor.createSnippet(res.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
            throw new ApiException("Unexpected account/stats result type.", 200, "", "", snippet, apiKey);
        }
        List<AccountStat> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "account stat");
            out.add(new AccountStat(
                    readString(obj, "day"),
                    readLong(obj, apiKey, "views"),
                    readLong(obj, apiKey, "downloads"),
                    readString(obj, "profit_views"),
                    readString(obj, "profit_total")
            ));
        }
        return List.copyOf(out);
    }

    public static List<DmcaItem> parseDmcaList(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        requireArray(res, apiKey, "dmca/list result");
        List<DmcaItem> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "dmca item");
            out.add(new DmcaItem(
                    readString(obj, "file_code", "filecode"),
                    readString(obj, "fld_id", "folder_id"),
                    readString(obj, "reported_on"),
                    readString(obj, "disabled_on"),
                    readString(obj, "protected_embed"),
                    readString(obj, "protected_download", "protected_dl")
            ));
        }
        return List.copyOf(out);
    }

    public static UploadServer parseUploadServer(HttpResponse response, String apiKey) {
        JsonNode root = parseEnvelope(response, apiKey).root();
        String url = readString(root, "result").trim();
        if (url.isEmpty()) {
            throw new ApiException("upload/server returned an empty upload server URL.", 200, "", "", "", apiKey);
        }
        return new UploadServer(url);
    }

    public static List<UploadedFile> parseUploadedFiles(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        requireArray(res, apiKey, "upload result");
        List<UploadedFile> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "uploaded file");
            Integer statusVal = parseStatusCode(obj.get("status"));
            out.add(new UploadedFile(
                    statusVal == null ? 0 : statusVal,
                    readString(obj, "filecode", "file_code"),
                    readString(obj, "title"),
                    readLong(obj, apiKey, "size"),
                    readLong(obj, apiKey, "length"),
                    readBool(obj, apiKey, "canplay"),
                    readString(obj, "uploaded"),
                    readString(obj, "download_url"),
                    readString(obj, "protected_embed"),
                    readString(obj, "protected_dl", "protected_download"),
                    readString(obj, "single_img"),
                    readString(obj, "splash_img")
            ));
        }
        return List.copyOf(out);
    }

    public static ClonedFile parseClonedFile(HttpResponse response, String apiKey) {
        JsonNode r = requireObject(parseEnvelope(response, apiKey).root().get("result"), apiKey, "file/clone result");
        return new ClonedFile(
                readString(r, "filecode", "file_code"),
                readString(r, "embed_url"),
                readString(r, "download_url"),
                readString(r, "protected_embed"),
                readString(r, "protected_download", "protected_dl")
        );
    }

    public static RemoteUploadAdded parseRemoteUploadAdded(HttpResponse response, String apiKey) {
        JsonNode root = parseEnvelope(response, apiKey).root();
        JsonNode r = requireObject(root.get("result"), apiKey, "upload/url result");
        return new RemoteUploadAdded(
                readString(r, "filecode", "file_code"),
                readString(root, "new_title"),
                readLong(root, apiKey, "total_slots"),
                readLong(root, apiKey, "used_slots")
        );
    }

    public static List<RemoteUploadItem> parseRemoteUploadItems(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        requireArray(res, apiKey, "urlupload result");
        List<RemoteUploadItem> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "remote upload item");
            out.add(new RemoteUploadItem(
                    readString(obj, "file_code", "filecode"),
                    readString(obj, "folder_id", "fld_id"),
                    readString(obj, "remote_url"),
                    readString(obj, "status"),
                    readLong(obj, apiKey, "bytes_total"),
                    readLong(obj, apiKey, "bytes_downloaded"),
                    readString(obj, "created")
            ));
        }
        return List.copyOf(out);
    }

    public static RemoteUploadSlots parseRemoteUploadSlots(HttpResponse response, String apiKey) {
        JsonNode root = parseEnvelope(response, apiKey).root();
        return new RemoteUploadSlots(
                readLong(root, apiKey, "total_slots"),
                readLong(root, apiKey, "used_slots")
        );
    }

    public static RemoteUploadActionResult parseRemoteUploadActionResult(HttpResponse response, String apiKey) {
        ResponseMetadata meta = parseEnvelope(response, apiKey).metadata();
        return new RemoteUploadActionResult(meta.msg(), meta.status(), meta.serverTime());
    }

    public static CreatedFolder parseCreatedFolder(HttpResponse response, String apiKey) {
        JsonNode r = requireObject(parseEnvelope(response, apiKey).root().get("result"), apiKey, "folder/create result");
        return new CreatedFolder(readString(r, "fld_id", "folder_id"));
    }

    public static boolean parseBoolResult(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        return parseBoolNode(res, apiKey, "result");
    }

    public static FolderContents parseFolderContents(HttpResponse response, String apiKey) {
        JsonNode r = requireObject(parseEnvelope(response, apiKey).root().get("result"), apiKey, "folder/list result");
        List<FolderItem> folders = List.of();
        JsonNode foldersNode = r.get("folders");
        if (!isNullOrMissing(foldersNode)) {
            requireArray(foldersNode, apiKey, "folders");
            List<FolderItem> mutableFolders = new ArrayList<>(foldersNode.size());
            for (JsonNode item : foldersNode) {
                JsonNode obj = requireObject(item, apiKey, "folder item");
                mutableFolders.add(new FolderItem(
                        readString(obj, "fld_id", "folder_id"),
                        readString(obj, "name"),
                        readString(obj, "code")
                ));
            }
            folders = List.copyOf(mutableFolders);
        }
        List<FileListItem> files = parseFileListSlice(r.get("files"), apiKey);
        return new FolderContents(folders, files);
    }

    public static FileListPage parseFileListPage(HttpResponse response, String apiKey) {
        JsonNode r = requireObject(parseEnvelope(response, apiKey).root().get("result"), apiKey, "file/list result");
        return new FileListPage(
                readLong(r, apiKey, "total_pages"),
                readLong(r, apiKey, "results_total"),
                readLong(r, apiKey, "results"),
                parseFileListSlice(r.get("files"), apiKey)
        );
    }

    public static List<FileStatusItem> parseFileStatusList(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        requireArray(res, apiKey, "file/check result");
        List<FileStatusItem> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "file status item");
            out.add(new FileStatusItem(
                    readString(obj, "filecode", "file_code"),
                    readString(obj, "status")
            ));
        }
        return List.copyOf(out);
    }

    public static List<FileInfoItem> parseFileInfoList(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        requireArray(res, apiKey, "file/info result");
        List<FileInfoItem> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "file info item");
            Integer statusVal = parseStatusCode(obj.get("status"));
            out.add(new FileInfoItem(
                    statusVal == null ? 0 : statusVal,
                    readString(obj, "filecode", "file_code"),
                    readString(obj, "title"),
                    readLong(obj, apiKey, "size"),
                    readLong(obj, apiKey, "length"),
                    readLong(obj, apiKey, "views"),
                    readBool(obj, apiKey, "canplay"),
                    readString(obj, "uploaded"),
                    readNullableString(obj, "last_view"),
                    readString(obj, "protected_embed"),
                    readString(obj, "protected_dl", "protected_download"),
                    readString(obj, "single_img"),
                    readString(obj, "splash_img")
            ));
        }
        return List.copyOf(out);
    }

    public static List<FileImageItem> parseFileImageList(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        requireArray(res, apiKey, "file/image result");
        List<FileImageItem> out = new ArrayList<>(res.size());
        for (JsonNode item : res) {
            JsonNode obj = requireObject(item, apiKey, "file image item");
            Integer statusVal = parseStatusCode(obj.get("status"));
            out.add(new FileImageItem(
                    statusVal == null ? 0 : statusVal,
                    readString(obj, "filecode", "file_code"),
                    readString(obj, "title"),
                    readString(obj, "single_img"),
                    readString(obj, "thumb_img"),
                    readString(obj, "splash_img")
            ));
        }
        return List.copyOf(out);
    }

    public static List<FileListItem> parseSearchVideos(HttpResponse response, String apiKey) {
        JsonNode res = parseEnvelope(response, apiKey).root().get("result");
        if (isNullOrMissing(res)) {
            return List.of();
        }
        if (res.isArray()) {
            return parseFileListSlice(res, apiKey);
        }
        if (res.isObject()) {
            if (res.isEmpty()) {
                return List.of();
            }
            String snippet = ApiKeyRedactor.createSnippet(res.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
            throw new ApiException("Unexpected non-empty object result for search/videos: " + snippet,
                    200, "", "", snippet, apiKey);
        }
        if (res.isString()) {
            String normalized = res.asString().trim().toLowerCase(Locale.ROOT);
            if (normalized.isEmpty() || normalized.equals("true") || normalized.equals("false")) {
                return List.of();
            }
            String snippet = ApiKeyRedactor.createSnippet(res.asString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
            throw new ApiException("Unexpected string result for search/videos: " + snippet,
                    200, "", "", snippet, apiKey);
        }
        String snippet = ApiKeyRedactor.createSnippet(res.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
        throw new ApiException("Unexpected result type for search/videos: " + snippet,
                200, "", "", snippet, apiKey);
    }

    private static List<FileListItem> parseFileListSlice(JsonNode node, String apiKey) {
        if (isNullOrMissing(node)) {
            return List.of();
        }
        requireArray(node, apiKey, "files");
        List<FileListItem> out = new ArrayList<>(node.size());
        for (JsonNode item : node) {
            JsonNode obj = requireObject(item, apiKey, "file list item");
            out.add(new FileListItem(
                    readString(obj, "file_code", "filecode"),
                    readString(obj, "fld_id", "folder_id"),
                    readString(obj, "title"),
                    readString(obj, "download_url"),
                    readString(obj, "single_img"),
                    readBool(obj, apiKey, "canplay"),
                    readLong(obj, apiKey, "length"),
                    readLong(obj, apiKey, "views"),
                    readString(obj, "uploaded"),
                    readBool(obj, apiKey, "public")
            ));
        }
        return List.copyOf(out);
    }

    private static boolean isNullOrMissing(JsonNode node) {
        return node == null || node.isNull() || node.isMissingNode();
    }

    private static JsonNode requireObject(JsonNode node, String apiKey, String label) {
        if (node == null || !node.isObject()) {
            String snippet = node == null ? "" : ApiKeyRedactor.createSnippet(node.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
            throw new ApiException("Unexpected " + label + " payload: expected JSON object.", 200, "", "", snippet, apiKey);
        }
        return node;
    }

    private static void requireArray(JsonNode node, String apiKey, String label) {
        if (!node.isArray()) {
            String snippet = ApiKeyRedactor.createSnippet(node.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
            throw new ApiException("Unexpected " + label + " payload: expected JSON array.", 200, "", "", snippet, apiKey);
        }
    }

    private static String readString(JsonNode node, String... keys) {
        for (String key : keys) {
            JsonNode value = node.get(key);
            if (!isNullOrMissing(value)) {
                return value.isString() ? value.asString() : value.toString();
            }
        }
        return "";
    }

    private static String readNullableString(JsonNode node, String... keys) {
        for (String key : keys) {
            JsonNode value = node.get(key);
            if (!isNullOrMissing(value)) {
                String str = value.isString() ? value.asString() : value.toString();
                if (!str.isEmpty()) {
                    return str;
                }
            }
        }
        return null;
    }

    private static long readLong(JsonNode node, String apiKey, String key) {
        JsonNode value = node.get(key);
        if (isNullOrMissing(value)) {
            return 0L;
        }
        return parseLongNode(value, apiKey, key);
    }

    private static long parseLongNode(JsonNode node, String apiKey, String field) {
        if (node.isIntegralNumber()) {
            return node.asLong();
        }
        if (node.isFloatingPointNumber()) {
            return (long) node.asDouble();
        }
        if (node.isString()) {
            String s = node.asString().trim();
            if (s.isEmpty()) {
                return 0L;
            }
            try {
                return Long.parseLong(s);
            } catch (NumberFormatException ignored) {
                throw new ApiException("invalid " + field + ": expected integer", 200, "", "",
                        ApiKeyRedactor.createSnippet(s, apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN), apiKey);
            }
        }
        throw new ApiException("invalid " + field + ": expected integer", 200, "", "",
                ApiKeyRedactor.createSnippet(node.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN), apiKey);
    }

    private static boolean readBool(JsonNode node, String apiKey, String key) {
        JsonNode value = node.get(key);
        if (isNullOrMissing(value)) {
            return false;
        }
        return parseBoolNode(value, apiKey, key);
    }

    private static boolean parseBoolNode(JsonNode node, String apiKey, String field) {
        if (isNullOrMissing(node)) {
            return false;
        }
        if (node.isBoolean()) {
            return node.asBoolean();
        }
        if (node.isString()) {
            String s = node.asString().trim().toLowerCase(Locale.ROOT);
            return switch (s) {
                case "true", "1" -> true;
                case "false", "0", "" -> false;
                default -> throw new ApiException("Unexpected boolean string for " + field, 200, "", "",
                        ApiKeyRedactor.createSnippet(node.asString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN), apiKey);
            };
        }
        if (node.isIntegralNumber()) {
            long v = node.asLong();
            if (v == 1L) {
                return true;
            }
            if (v == 0L) {
                return false;
            }
        }
        throw new ApiException("Unexpected boolean value for " + field, 200, "", "",
                ApiKeyRedactor.createSnippet(node.toString(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN), apiKey);
    }

    private static Integer parseStatusCode(JsonNode node) {
        if (isNullOrMissing(node) || node.isBoolean() || node.isFloatingPointNumber() || node.isObject() || node.isArray()) {
            return null;
        }
        if (node.isIntegralNumber()) {
            long val = node.asLong();
            if (val < Integer.MIN_VALUE || val > Integer.MAX_VALUE) {
                return null;
            }
            return (int) val;
        }
        if (node.isString()) {
            String s = node.asString().trim();
            if (s.isEmpty()) {
                return null;
            }
            try {
                return Integer.parseInt(s);
            } catch (NumberFormatException ignored) {
                return null;
            }
        }
        return null;
    }

    private static boolean isAuthFailureMsg(String msg) {
        if (msg == null || msg.isBlank()) {
            return false;
        }
        String lower = msg.trim().toLowerCase(Locale.ROOT);
        return lower.contains("invalid key")
                || lower.contains("invalid api key")
                || lower.contains("wrong auth");
    }

    private static ApiException nonJsonError(HttpResponse response, String apiKey) {
        String snippet = ApiKeyRedactor.createSnippet(response.body(), apiKey, ApiKeyRedactor.DEFAULT_SNIPPET_MAX_LEN);
        String msg = snippet.isEmpty()
                ? "Unexpected non-JSON response (HTTP " + response.statusCode() + ")."
                : "Unexpected non-JSON response (HTTP " + response.statusCode() + "): " + snippet;
        return switch (response.statusCode()) {
            case 401, 403 -> new AuthenticationException(msg, response.statusCode(), "", "", snippet, apiKey);
            case 404 -> new NotFoundException(msg, response.statusCode(), "", "", snippet, apiKey);
            case 429 -> new RateLimitException(msg, response.statusCode(), "", "", snippet, response.retryAfter(), apiKey);
            default -> new ApiException(msg, response.statusCode(), "", "", snippet, apiKey);
        };
    }

    private static ApiException mapEnvelopeError(
            int status,
            String apiMsg,
            String serverTime,
            String snippet,
            String apiKey,
            Duration retryAfter
    ) {
        String displayMsg = firstNonEmpty(apiMsg, snippet, "Request failed with status " + status + ".");
        displayMsg = ApiKeyRedactor.redact(displayMsg, apiKey);
        if (status == 401 || status == 403) {
            return new AuthenticationException(displayMsg, status, apiMsg, serverTime, snippet, apiKey);
        }
        if (status == 429) {
            return new RateLimitException(displayMsg, status, apiMsg, serverTime, snippet, retryAfter, apiKey);
        }
        if (status == 404) {
            return new NotFoundException(displayMsg, status, apiMsg, serverTime, snippet, apiKey);
        }
        return new ApiException(displayMsg, status, apiMsg, serverTime, snippet, apiKey);
    }

    private static String firstNonEmpty(String... values) {
        for (String v : values) {
            if (v != null && !v.isEmpty()) {
                return v;
            }
        }
        return "";
    }
}
