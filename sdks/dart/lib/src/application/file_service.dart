import '../domain/errors.dart';
import '../domain/models.dart';
import '../domain/ports.dart';
import '../infrastructure/doodstream_json.dart';
import 'validation.dart';

/// File listing, inspection, rename, move, and search operations (7 HTTP GETs).
final class FileService {
  FileService({
    required HttpTransport transport,
    required String apiKey,
    required Duration maxRetryAfter,
  })  : _transport = transport,
        _apiKey = apiKey,
        _maxRetryAfter = maxRetryAfter;

  final HttpTransport _transport;
  final String _apiKey;
  final Duration _maxRetryAfter;

  /// `GET /file/list` (idempotent read).
  Future<FileListPage> list({
    int? page,
    int? perPage,
    String? folderId,
    String? created,
  }) async {
    final validPage = requirePositive(page, 'page');
    final validPerPage = requireRange(perPage, 1, 200, 'perPage');
    final validCreated = validateCreatedFilter(created);
    final response = await _transport.get(
      '/file/list',
      {
        'page': validPage?.toString(),
        'per_page': validPerPage?.toString(),
        'fld_id': folderId,
        'created': validCreated,
      },
      isIdempotent: true,
    );
    return DoodStreamJson.parseFileListPage(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /file/check` for a single file code (idempotent read).
  Future<List<FileStatusItem>> check(String fileCode) => checkMany([fileCode]);

  /// `GET /file/check` for one or more file codes joined with `,` (idempotent read).
  Future<List<FileStatusItem>> checkMany(List<String> fileCodes) async {
    final joined = requireNonEmptyJoined(fileCodes, 'fileCodes');
    final response = await _transport.get(
      '/file/check',
      {'file_code': joined},
      isIdempotent: true,
    );
    return DoodStreamJson.parseFileStatusList(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /file/info` for a single file code (idempotent read).
  Future<List<FileInfoItem>> getInfo(String fileCode) => getInfoMany([fileCode]);

  /// `GET /file/info` for one or more file codes joined with `,` (idempotent read).
  Future<List<FileInfoItem>> getInfoMany(List<String> fileCodes) async {
    final joined = requireNonEmptyJoined(fileCodes, 'fileCodes');
    final response = await _transport.get(
      '/file/info',
      {'file_code': joined},
      isIdempotent: true,
    );
    return DoodStreamJson.parseFileInfoList(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /file/image` for a single file code (idempotent read).
  Future<List<FileImageItem>> getImages(String fileCode) => getImagesMany([fileCode]);

  /// `GET /file/image` for one or more file codes joined with `,` (idempotent read).
  Future<List<FileImageItem>> getImagesMany(List<String> fileCodes) async {
    final joined = requireNonEmptyJoined(fileCodes, 'fileCodes');
    final response = await _transport.get(
      '/file/image',
      {'file_code': joined},
      isIdempotent: true,
    );
    return DoodStreamJson.parseFileImageList(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /file/rename` (mutating GET — retries `429` only, never `5xx`).
  Future<bool> rename(String fileCode, String title) async {
    final validCode = requireNonEmpty(fileCode, 'fileCode');
    final validTitle = requireNonEmpty(title, 'title');
    final response = await _transport.get(
      '/file/rename',
      {
        'file_code': validCode,
        'title': validTitle,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseBooleanResult(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /file/move` (mutating GET — retries `429` only, never `5xx`).
  Future<bool> move(String fileCode, String folderId) async {
    final validCode = requireNonEmpty(fileCode, 'fileCode');
    final validFolderId = requireNonEmpty(folderId, 'folderId');
    final response = await _transport.get(
      '/file/move',
      {
        'file_code': validCode,
        'fld_id': validFolderId,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseBooleanResult(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /search/videos` (idempotent read).
  Future<List<FileListItem>> search(String searchTerm) async {
    final validTerm = requireNonEmpty(searchTerm, 'searchTerm');
    final response = await _transport.get(
      '/search/videos',
      {'search_term': validTerm},
      isIdempotent: true,
    );
    return DoodStreamJson.parseSearchVideos(response, _apiKey, _maxRetryAfter);
  }

  @override
  String toString() => 'FileService(apiKey: $redactedMarker)';
}
