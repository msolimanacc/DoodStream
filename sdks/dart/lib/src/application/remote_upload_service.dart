import '../domain/errors.dart';
import '../domain/models.dart';
import '../domain/ports.dart';
import '../infrastructure/doodstream_json.dart';
import 'validation.dart';

/// URL-based remote upload queue and action operations (5 HTTP GETs + helpers).
final class RemoteUploadService {
  RemoteUploadService({
    required HttpTransport transport,
    required String apiKey,
    required Duration maxRetryAfter,
  })  : _transport = transport,
        _apiKey = apiKey,
        _maxRetryAfter = maxRetryAfter;

  final HttpTransport _transport;
  final String _apiKey;
  final Duration _maxRetryAfter;

  /// `GET /upload/url` (mutating GET — retries `429` only, never `5xx`).
  Future<RemoteUploadAdded> add(
    String url, {
    String? folderId,
    String? newTitle,
  }) async {
    final validUrl = validateHttpUrl(url, 'url');
    final response = await _transport.get(
      '/upload/url',
      {
        'url': validUrl,
        'fld_id': folderId,
        'new_title': newTitle,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseRemoteUploadAdded(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /urlupload/list` (idempotent read).
  Future<List<RemoteUploadItem>> list() async {
    final response = await _transport.get('/urlupload/list', const {}, isIdempotent: true);
    return DoodStreamJson.parseRemoteUploadList(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /urlupload/status` (idempotent read).
  Future<List<RemoteUploadItem>> getStatus(String fileCode) async {
    final validCode = requireNonEmpty(fileCode, 'fileCode');
    final response = await _transport.get(
      '/urlupload/status',
      {'file_code': validCode},
      isIdempotent: true,
    );
    return DoodStreamJson.parseRemoteUploadList(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /urlupload/slots` (idempotent read).
  Future<RemoteUploadSlots> getSlots() async {
    final response = await _transport.get('/urlupload/slots', const {}, isIdempotent: true);
    return DoodStreamJson.parseRemoteUploadSlots(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /urlupload/actions` (mutating GET — retries `429` only, never `5xx`).
  Future<RemoteUploadActionResult> performActions({
    bool restartErrors = false,
    bool clearErrors = false,
    bool clearAll = false,
    String? deleteCode,
  }) async {
    final validDeleteCode = deleteCode == null ? null : requireNonEmpty(deleteCode, 'deleteCode');
    if (!restartErrors && !clearErrors && !clearAll && validDeleteCode == null) {
      throw ValidationException(
        'actions',
        'At least one remote upload action must be specified.',
      );
    }
    final response = await _transport.get(
      '/urlupload/actions',
      {
        'restart_errors': restartErrors ? '1' : null,
        'clear_errors': clearErrors ? '1' : null,
        'clear_all': clearAll ? '1' : null,
        'delete_code': validDeleteCode,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseRemoteUploadActionResult(response, _apiKey, _maxRetryAfter);
  }

  /// Restarts all failed remote upload transfers.
  Future<RemoteUploadActionResult> restartErrors() => performActions(restartErrors: true);

  /// Clears all failed remote upload transfers.
  Future<RemoteUploadActionResult> clearErrors() => performActions(clearErrors: true);

  /// Clears all queued and active remote upload transfers.
  Future<RemoteUploadActionResult> clearAll() => performActions(clearAll: true);

  /// Deletes a single remote upload transfer by [fileCode].
  Future<RemoteUploadActionResult> deleteTransfer(String fileCode) =>
      performActions(deleteCode: fileCode);

  @override
  String toString() => 'RemoteUploadService(apiKey: $redactedMarker)';
}
