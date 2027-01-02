import 'dart:convert';

import '../domain/errors.dart';
import '../domain/models.dart';
import '../domain/ports.dart';
import 'api_key_redactor.dart';

/// Parsed and verified DoodStream JSON envelope.
final class ParsedEnvelope {
  const ParsedEnvelope({
    required this.root,
    required this.metadata,
  });

  final Map<String, Object?> root;
  final ResponseMetadata metadata;
}

/// Strict JSON envelope validator and normalizer for all 21 DoodStream operations.
final class DoodStreamJson {
  const DoodStreamJson._();

  static final RegExp _asciiIntRegex = RegExp(r'^[+-]?\d+$');
  static const Set<int> _overrideAllowlist = {401, 403, 404, 429};
  static const List<String> _authPhrases = [
    'invalid key',
    'invalid api key',
    'wrong auth',
  ];

  /// Attempts to read an integer envelope `status` (int or numeric string) without throwing.
  static int? tryReadEnvelopeStatus(String? body) {
    if (body == null) return null;
    final trimmed = body.trim();
    if (!trimmed.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, Object?>) {
        return _parseStatusCode(decoded['status']);
      }
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Resolves the effective HTTP/API status code matching [parseEnvelope] override rules:
  /// - HTTP 2xx (or sentinel `<= 0`): valid envelope status overrides HTTP status.
  /// - Non-2xx HTTP status (including `3xx`): envelope status overrides ONLY when in `{401, 403, 404, 429}`.
  static int effectiveStatus(HttpResponse response) {
    final httpStatus = response.statusCode;
    final envStatus = tryReadEnvelopeStatus(response.body);
    if (httpStatus <= 0) return envStatus ?? 200;
    if (httpStatus >= 200 && httpStatus <= 299) return envStatus ?? httpStatus;
    if (envStatus != null && _overrideAllowlist.contains(envStatus)) {
      return envStatus;
    }
    return httpStatus;
  }

  static bool isRateLimited(HttpResponse response) => effectiveStatus(response) == 429;

  static Duration? capRetryAfter(Duration? retryAfter, Duration maxRetryAfter) {
    if (retryAfter == null) return null;
    if (retryAfter.isNegative) return Duration.zero;
    final cap = maxRetryAfter.isNegative ? Duration.zero : maxRetryAfter;
    return retryAfter > cap ? cap : retryAfter;
  }

  /// Validates the JSON envelope and maps HTTP/API errors to typed [DoodStreamException]s.
  static ParsedEnvelope parseEnvelope(
    HttpResponse response,
    String apiKey, {
    Duration maxRetryAfter = ApiKeyRedactor.defaultMaxRetryAfter,
  }) {
    final body = response.body;
    final trimmed = body.trim();
    final cappedRetryAfter = capRetryAfter(response.retryAfter, maxRetryAfter);

    if (trimmed.isEmpty || !trimmed.startsWith('{')) {
      throw _nonJsonError(response, apiKey, cappedRetryAfter);
    }

    Map<String, Object?>? root;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, Object?>) {
        root = decoded;
      }
    } on FormatException {
      root = null;
    }

    if (root == null) {
      throw _nonJsonError(response, apiKey, cappedRetryAfter);
    }

    final apiMsg = ApiKeyRedactor.redact(_readString(root, ['msg']), apiKey);
    final serverTime = _readNullableString(root, ['server_time']);
    final snippet = ApiKeyRedactor.createSnippet(body, apiKey);
    final envStatus = _parseStatusCode(root['status']);
    final httpStatus = response.statusCode;

    if (envStatus == null) {
      final effStatus = httpStatus > 0 ? httpStatus : 200;
      final is2xx = httpStatus <= 0 || (httpStatus >= 200 && httpStatus <= 299);
      final statusMissingOrNull = root['status'] == null;

      if (httpStatus == 401 ||
          httpStatus == 403 ||
          (is2xx && statusMissingOrNull && _isAuthFailureMsg(apiMsg))) {
        throw AuthenticationException(
          apiMsg.isEmpty ? 'Authentication failed.' : apiMsg,
          statusCode: effStatus,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          apiKey: apiKey,
        );
      }
      if (httpStatus == 429) {
        throw RateLimitException(
          _firstNonEmpty([apiMsg, snippet, 'Too Many Requests']),
          statusCode: 429,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          retryAfter: cappedRetryAfter,
          apiKey: apiKey,
        );
      }
      if (httpStatus == 404) {
        throw NotFoundException(
          _firstNonEmpty([apiMsg, snippet, 'Not Found']),
          statusCode: 404,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          apiKey: apiKey,
        );
      }
      final errMsg = snippet.isEmpty
          ? 'Response envelope is missing a valid integer status.'
          : 'Response envelope is missing a valid integer status. Body: $snippet';
      throw ApiException(
        errMsg,
        statusCode: effStatus,
        apiMessage: apiMsg,
        serverTime: serverTime,
        responseSnippet: snippet,
        apiKey: apiKey,
      );
    }

    // ALL non-2xx HTTP statuses (including 3xx) are treated as non-2xx.
    // Overridden by envelope status ONLY when envelope status is in {401, 403, 404, 429}.
    if (httpStatus > 0 && (httpStatus < 200 || httpStatus >= 300)) {
      final effStatus = _overrideAllowlist.contains(envStatus) ? envStatus : httpStatus;
      throw _mapEnvelopeError(effStatus, apiMsg, serverTime, snippet, apiKey, cappedRetryAfter);
    }

    if (envStatus != 200) {
      throw _mapEnvelopeError(envStatus, apiMsg, serverTime, snippet, apiKey, cappedRetryAfter);
    }

    return ParsedEnvelope(
      root: root,
      metadata: ResponseMetadata(
        status: envStatus,
        msg: apiMsg,
        serverTime: serverTime,
      ),
    );
  }

  static AccountInfo parseAccountInfo(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final r = _requireObject(root['result'], apiKey, 'account/info result');
    final storageUsed = _readInt(r, apiKey, 'storage_used');
    int? storageLeft;
    var isUnlimited = false;
    final leftNode = r['storage_left'];
    if (leftNode != null) {
      if (leftNode is String && leftNode.trim().toLowerCase() == 'unlimited') {
        isUnlimited = true;
      } else {
        storageLeft = _parseIntValue(leftNode, apiKey, 'storage_left');
      }
    }
    return AccountInfo(
      email: _readString(r, ['email']),
      balance: _readString(r, ['balance']),
      storageUsed: storageUsed,
      storageLeft: storageLeft,
      isStorageUnlimited: isUnlimited,
      premiumExpire: _readNullableString(r, ['premim_expire', 'premium_expire']),
    );
  }

  static List<AccountStat> parseAccountStats(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    if (res is Map<String, Object?>) {
      if (res.isEmpty) return const [];
      final snippet = ApiKeyRedactor.createSnippet(jsonEncode(res), apiKey);
      throw ApiException(
        'Unexpected non-empty object for account/stats result.',
        statusCode: 200,
        responseSnippet: snippet,
        apiKey: apiKey,
      );
    }
    final arr = _requireArray(res, apiKey, 'account/stats result');
    return arr.map((item) {
      final obj = _requireObject(item, apiKey, 'account stat');
      return AccountStat(
        day: _readString(obj, ['day']),
        views: _readInt(obj, apiKey, 'views'),
        downloads: _readInt(obj, apiKey, 'downloads'),
        profitViews: _readString(obj, ['profit_views']),
        profitTotal: _readString(obj, ['profit_total']),
      );
    }).toList(growable: false);
  }

  static List<DmcaItem> parseDmcaList(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    return _requireArray(res, apiKey, 'dmca/list result').map((item) {
      final obj = _requireObject(item, apiKey, 'dmca item');
      return DmcaItem(
        fileCode: _readString(obj, ['file_code', 'filecode']),
        folderId: _readString(obj, ['fld_id', 'folder_id']),
        reportedOn: _readString(obj, ['reported_on']),
        disabledOn: _readString(obj, ['disabled_on']),
        protectedEmbed: _readString(obj, ['protected_embed']),
        protectedDownload: _readString(obj, ['protected_download', 'protected_dl']),
      );
    }).toList(growable: false);
  }

  static UploadServer parseUploadServer(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final url = _readString(root, ['result']).trim();
    if (url.isEmpty) {
      throw ApiException(
        'upload/server returned an empty upload server URL.',
        statusCode: 200,
        apiKey: apiKey,
      );
    }
    return UploadServer(url: url);
  }

  static UploadedFile parseUploadedFile(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    final Map<String, Object?> obj;
    if (res is List<Object?> && res.isNotEmpty) {
      obj = _requireObject(res.first, apiKey, 'upload result[0]');
    } else if (res is Map<String, Object?>) {
      obj = res;
    } else {
      throw ApiException(
        'upload returned an empty or invalid result.',
        statusCode: 200,
        responseSnippet: ApiKeyRedactor.createSnippet(response.body, apiKey),
        apiKey: apiKey,
      );
    }
    return UploadedFile(
      downloadUrl: _readString(obj, ['download_url']),
      singleImg: _readString(obj, ['single_img']),
      status: _readInt(obj, apiKey, 'status', defaultValue: 200),
      fileCode: _readString(obj, ['filecode', 'file_code']),
      splashImg: _readString(obj, ['splash_img']),
      canPlay: _readBool(obj, 'canplay'),
      size: _readInt(obj, apiKey, 'size'),
      length: _readInt(obj, apiKey, 'length'),
      uploaded: _readString(obj, ['uploaded']),
      protectedEmbed: _readString(obj, ['protected_embed']),
      protectedDownload: _readString(obj, ['protected_dl', 'protected_download']),
      title: _readString(obj, ['title']),
    );
  }

  static ClonedFile parseClonedFile(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final obj = _requireObject(root['result'], apiKey, 'file/clone result');
    return ClonedFile(
      embedUrl: _readString(obj, ['embed_url']),
      downloadUrl: _readString(obj, ['download_url']),
      protectedDownload: _readString(obj, ['protected_download', 'protected_dl']),
      protectedEmbed: _readString(obj, ['protected_embed']),
      fileCode: _readString(obj, ['filecode', 'file_code']),
    );
  }

  static RemoteUploadAdded parseRemoteUploadAdded(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final obj = _requireObject(root['result'], apiKey, 'upload/url result');
    return RemoteUploadAdded(
      fileCode: _readString(obj, ['filecode', 'file_code']),
      newTitle: _readString(root, ['new_title']),
      totalSlots: _readInt(root, apiKey, 'total_slots'),
      usedSlots: _readInt(root, apiKey, 'used_slots'),
    );
  }

  static List<RemoteUploadItem> parseRemoteUploadList(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    return _requireArray(res, apiKey, 'urlupload list result').map((item) {
      final obj = _requireObject(item, apiKey, 'remote upload item');
      return RemoteUploadItem(
        bytesTotal: _readInt(obj, apiKey, 'bytes_total'),
        created: _readString(obj, ['created']),
        remoteUrl: _readString(obj, ['remote_url']),
        status: _readString(obj, ['status']),
        fileCode: _readString(obj, ['file_code', 'filecode']),
        bytesDownloaded: _readInt(obj, apiKey, 'bytes_downloaded'),
        folderId: _readString(obj, ['folder_id', 'fld_id']),
      );
    }).toList(growable: false);
  }

  static RemoteUploadSlots parseRemoteUploadSlots(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    return RemoteUploadSlots(
      totalSlots: _readInt(root, apiKey, 'total_slots'),
      usedSlots: _readInt(root, apiKey, 'used_slots'),
    );
  }

  static RemoteUploadActionResult parseRemoteUploadActionResult(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final meta = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).metadata;
    return RemoteUploadActionResult(
      msg: meta.msg,
      status: meta.status,
      serverTime: meta.serverTime,
    );
  }

  static CreatedFolder parseCreatedFolder(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final obj = _requireObject(root['result'], apiKey, 'folder/create result');
    return CreatedFolder(folderId: _readString(obj, ['fld_id', 'folder_id']));
  }

  static bool parseBooleanResult(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    return _parseBoolValue(res);
  }

  static FolderContents parseFolderContents(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final obj = _requireObject(root['result'], apiKey, 'folder/list result');
    final foldersEl = obj['folders'];
    final filesEl = obj['files'];

    final folders = foldersEl == null
        ? const <FolderItem>[]
        : _requireArray(foldersEl, apiKey, 'folder/list folders').map((item) {
            final f = _requireObject(item, apiKey, 'folder item');
            return FolderItem(
              name: _readString(f, ['name']),
              code: _readString(f, ['code']),
              folderId: _readString(f, ['fld_id', 'folder_id']),
            );
          }).toList(growable: false);

    final files = filesEl == null
        ? const <FileListItem>[]
        : _requireArray(filesEl, apiKey, 'folder/list files')
            .map((item) => _parseFileListItem(item, apiKey))
            .toList(growable: false);

    return FolderContents(folders: folders, files: files);
  }

  static FileListPage parseFileListPage(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final root = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root;
    final obj = _requireObject(root['result'], apiKey, 'file/list result');
    final filesEl = obj['files'];
    final files = filesEl == null
        ? const <FileListItem>[]
        : _requireArray(filesEl, apiKey, 'file/list files')
            .map((item) => _parseFileListItem(item, apiKey))
            .toList(growable: false);
    return FileListPage(
      totalPages: _readInt(obj, apiKey, 'total_pages'),
      resultsTotal: _readInt(obj, apiKey, 'results_total'),
      results: _readInt(obj, apiKey, 'results'),
      files: files,
    );
  }

  static List<FileStatusItem> parseFileStatusList(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    return _requireArray(res, apiKey, 'file/check result').map((item) {
      final obj = _requireObject(item, apiKey, 'file status item');
      return FileStatusItem(
        status: _readString(obj, ['status']),
        fileCode: _readString(obj, ['filecode', 'file_code']),
      );
    }).toList(growable: false);
  }

  static List<FileInfoItem> parseFileInfoList(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    return _requireArray(res, apiKey, 'file/info result').map((item) {
      final obj = _requireObject(item, apiKey, 'file info item');
      return FileInfoItem(
        singleImg: _readString(obj, ['single_img']),
        status: _readInt(obj, apiKey, 'status', defaultValue: 200),
        fileCode: _readString(obj, ['filecode', 'file_code']),
        splashImg: _readString(obj, ['splash_img']),
        canPlay: _readBool(obj, 'canplay'),
        size: _readInt(obj, apiKey, 'size'),
        views: _readInt(obj, apiKey, 'views'),
        length: _readInt(obj, apiKey, 'length'),
        uploaded: _readString(obj, ['uploaded']),
        lastView: _readNullableString(obj, ['last_view']),
        protectedEmbed: _readString(obj, ['protected_embed']),
        protectedDownload: _readString(obj, ['protected_dl', 'protected_download']),
        title: _readString(obj, ['title']),
      );
    }).toList(growable: false);
  }

  static List<FileImageItem> parseFileImageList(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    return _requireArray(res, apiKey, 'file/image result').map((item) {
      final obj = _requireObject(item, apiKey, 'file image item');
      return FileImageItem(
        status: _readInt(obj, apiKey, 'status', defaultValue: 200),
        fileCode: _readString(obj, ['filecode', 'file_code']),
        title: _readString(obj, ['title']),
        singleImg: _readString(obj, ['single_img']),
        thumbImg: _readString(obj, ['thumb_img']),
        splashImg: _readString(obj, ['splash_img']),
      );
    }).toList(growable: false);
  }

  static List<FileListItem> parseSearchVideos(
    HttpResponse response,
    String apiKey,
    Duration maxRetryAfter,
  ) {
    final res = parseEnvelope(response, apiKey, maxRetryAfter: maxRetryAfter).root['result'];
    if (res == null) return const [];
    if (res is List<Object?>) {
      return res.map((item) => _parseFileListItem(item, apiKey)).toList(growable: false);
    }
    if (res is Map<String, Object?> && res.isEmpty) {
      return const [];
    }
    if (res is String) {
      final normalized = res.trim().toLowerCase();
      if (normalized.isEmpty || normalized == 'true' || normalized == 'false') {
        return const [];
      }
    }
    final snippet = ApiKeyRedactor.createSnippet(jsonEncode(res), apiKey);
    throw ApiException(
      'Unexpected search/videos result value. Body: $snippet',
      statusCode: 200,
      responseSnippet: snippet,
      apiKey: apiKey,
    );
  }

  static FileListItem _parseFileListItem(Object? el, String apiKey) {
    final obj = _requireObject(el, apiKey, 'file list item');
    return FileListItem(
      downloadUrl: _readString(obj, ['download_url']),
      singleImg: _readString(obj, ['single_img']),
      fileCode: _readString(obj, ['file_code', 'filecode']),
      canPlay: _readBool(obj, 'canplay'),
      length: _readInt(obj, apiKey, 'length'),
      views: _readInt(obj, apiKey, 'views'),
      uploaded: _readString(obj, ['uploaded']),
      isPublic: _readBool(obj, 'public'),
      folderId: _readString(obj, ['fld_id', 'folder_id']),
      title: _readString(obj, ['title']),
    );
  }

  static ApiException _nonJsonError(
    HttpResponse response,
    String apiKey,
    Duration? retryAfter,
  ) {
    final status = response.statusCode;
    final snippet = ApiKeyRedactor.createSnippet(response.body, apiKey);
    final suffix = snippet.isEmpty ? '' : ': $snippet';
    return switch (status) {
      401 || 403 => AuthenticationException(
          'HTTP $status authentication failed$suffix',
          statusCode: status,
          responseSnippet: snippet,
          apiKey: apiKey,
        ),
      404 => NotFoundException(
          'HTTP 404 Not Found$suffix',
          statusCode: 404,
          responseSnippet: snippet,
          apiKey: apiKey,
        ),
      429 => RateLimitException(
          'HTTP 429 Too Many Requests$suffix',
          statusCode: 429,
          responseSnippet: snippet,
          retryAfter: retryAfter,
          apiKey: apiKey,
        ),
      _ => ApiException(
          'HTTP $status non-JSON response$suffix',
          statusCode: status,
          responseSnippet: snippet,
          apiKey: apiKey,
        ),
    };
  }

  static ApiException _mapEnvelopeError(
    int status,
    String apiMsg,
    String? serverTime,
    String snippet,
    String apiKey,
    Duration? retryAfter,
  ) {
    final message = switch (status) {
      401 || 403 => _firstNonEmpty([apiMsg, snippet, 'Authentication failed.']),
      404 => _firstNonEmpty([apiMsg, snippet, 'Not Found']),
      429 => _firstNonEmpty([apiMsg, snippet, 'Too Many Requests']),
      _ => _firstNonEmpty([apiMsg, snippet, 'API error (status $status).']),
    };
    return switch (status) {
      401 || 403 => AuthenticationException(
          message,
          statusCode: status,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          apiKey: apiKey,
        ),
      404 => NotFoundException(
          message,
          statusCode: 404,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          apiKey: apiKey,
        ),
      429 => RateLimitException(
          message,
          statusCode: 429,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          retryAfter: retryAfter,
          apiKey: apiKey,
        ),
      _ => ApiException(
          message,
          statusCode: status,
          apiMessage: apiMsg,
          serverTime: serverTime,
          responseSnippet: snippet,
          apiKey: apiKey,
        ),
    };
  }

  static bool _isAuthFailureMsg(String apiMsg) {
    final lower = apiMsg.trim().toLowerCase();
    return _authPhrases.any(lower.contains);
  }

  static int? _parseStatusCode(Object? value) {
    if (value == null || value is bool) return null;
    if (value is int) return value;
    if (value is double) return null;
    if (value is String) {
      final trimmed = value.trim();
      if (!_asciiIntRegex.hasMatch(trimmed)) return null;
      return int.tryParse(trimmed);
    }
    return null;
  }

  static Map<String, Object?> _requireObject(Object? el, String apiKey, String label) {
    if (el is Map<String, Object?>) return el;
    final snippet = ApiKeyRedactor.createSnippet(el == null ? null : jsonEncode(el), apiKey);
    throw ApiException(
      'Expected JSON object for $label.',
      statusCode: 200,
      responseSnippet: snippet,
      apiKey: apiKey,
    );
  }

  static List<Object?> _requireArray(Object? el, String apiKey, String label) {
    if (el is List<Object?>) return el;
    final snippet = ApiKeyRedactor.createSnippet(el == null ? null : jsonEncode(el), apiKey);
    throw ApiException(
      'Expected JSON array for $label.',
      statusCode: 200,
      responseSnippet: snippet,
      apiKey: apiKey,
    );
  }

  static String _readString(Map<String, Object?> obj, List<String> keys) {
    for (final k in keys) {
      final el = obj[k];
      if (el == null) continue;
      if (el is String) return el;
      if (el is num || el is bool) return el.toString();
    }
    return '';
  }

  static String? _readNullableString(Map<String, Object?> obj, List<String> keys) {
    for (final k in keys) {
      final el = obj[k];
      if (el == null) continue;
      final str = el is String ? el : (el is num || el is bool ? el.toString() : null);
      if (str != null && str.isNotEmpty) return str;
    }
    return null;
  }

  static int _readInt(
    Map<String, Object?> obj,
    String apiKey,
    String key, {
    int defaultValue = 0,
  }) {
    final el = obj[key];
    if (el == null) return defaultValue;
    return _parseIntValue(el, apiKey, key);
  }

  static int _parseIntValue(Object? el, String apiKey, String key) {
    if (el is int) return el;
    if (el is bool) {
      throw ApiException(
        'Expected integer for field $key, got boolean.',
        statusCode: 200,
        apiKey: apiKey,
      );
    }
    if (el is double) {
      throw ApiException(
        'Expected integer for field $key, got floating-point number.',
        statusCode: 200,
        apiKey: apiKey,
      );
    }
    if (el is String) {
      final trimmed = el.trim();
      if (_asciiIntRegex.hasMatch(trimmed)) {
        final parsed = int.tryParse(trimmed);
        if (parsed != null) return parsed;
        throw ApiException(
          'Integer overflow for field $key.',
          statusCode: 200,
          apiKey: apiKey,
        );
      }
      throw ApiException(
        'Expected integer for field $key.',
        statusCode: 200,
        responseSnippet: ApiKeyRedactor.createSnippet(trimmed, apiKey),
        apiKey: apiKey,
      );
    }
    throw ApiException(
      'Expected integer for field $key.',
      statusCode: 200,
      apiKey: apiKey,
    );
  }

  static bool _readBool(Map<String, Object?> obj, String key) => _parseBoolValue(obj[key]);

  static bool _parseBoolValue(Object? el) {
    if (el == null) return false;
    if (el is bool) return el;
    if (el is int) return el == 1;
    if (el is String) {
      final normalized = el.trim().toLowerCase();
      return normalized == 'true' || normalized == '1';
    }
    return false;
  }

  static String _firstNonEmpty(List<String> candidates) {
    for (final c in candidates) {
      if (c.trim().isNotEmpty) return c;
    }
    return '';
  }
}
