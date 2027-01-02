import '../domain/errors.dart';
import '../domain/models.dart';
import '../domain/ports.dart';
import '../infrastructure/doodstream_json.dart';
import 'validation.dart';

/// Folder creation, renaming, and listing operations (3 HTTP GETs).
final class FolderService {
  FolderService({
    required HttpTransport transport,
    required String apiKey,
    required Duration maxRetryAfter,
  })  : _transport = transport,
        _apiKey = apiKey,
        _maxRetryAfter = maxRetryAfter;

  final HttpTransport _transport;
  final String _apiKey;
  final Duration _maxRetryAfter;

  /// `GET /folder/create` (mutating GET — retries `429` only, never `5xx`).
  Future<CreatedFolder> create(String name, {String? parentId}) async {
    final validName = requireNonEmpty(name, 'name');
    final response = await _transport.get(
      '/folder/create',
      {
        'name': validName,
        'parent_id': parentId,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseCreatedFolder(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /folder/rename` (mutating GET — retries `429` only, never `5xx`).
  Future<bool> rename(String folderId, String name) async {
    final validId = requireNonEmpty(folderId, 'folderId');
    final validName = requireNonEmpty(name, 'name');
    final response = await _transport.get(
      '/folder/rename',
      {
        'fld_id': validId,
        'name': validName,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseBooleanResult(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /folder/list` (idempotent read).
  Future<FolderContents> list({
    String folderId = '0',
    bool? onlyFolders,
  }) async {
    final validId = requireNonEmpty(folderId, 'folderId');
    final response = await _transport.get(
      '/folder/list',
      {
        'fld_id': validId,
        'only_folders': onlyFolders == null ? null : (onlyFolders ? '1' : '0'),
      },
      isIdempotent: true,
    );
    return DoodStreamJson.parseFolderContents(response, _apiKey, _maxRetryAfter);
  }

  @override
  String toString() => 'FolderService(apiKey: $redactedMarker)';
}
