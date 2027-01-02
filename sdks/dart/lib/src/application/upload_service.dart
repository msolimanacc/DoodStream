import 'dart:async';

import '../domain/errors.dart';
import '../domain/models.dart';
import '../domain/ports.dart';
import '../infrastructure/doodstream_json.dart';
import 'validation.dart';

/// Upload server discovery, streaming local uploads, and file cloning (3 HTTP ops + helpers).
final class UploadService {
  UploadService({
    required HttpTransport transport,
    required String apiKey,
    required Duration maxRetryAfter,
  })  : _transport = transport,
        _apiKey = apiKey,
        _maxRetryAfter = maxRetryAfter;

  final HttpTransport _transport;
  final String _apiKey;
  final Duration _maxRetryAfter;

  /// `GET /upload/server` (idempotent read).
  Future<UploadServer> getServer() async {
    final response = await _transport.get('/upload/server', const {}, isIdempotent: true);
    return DoodStreamJson.parseUploadServer(response, _apiKey, _maxRetryAfter);
  }

  /// `POST {uploadServerUrl}?{api_key}` using a single-use (non-replayable) stream.
  ///
  /// Never buffers the stream into RAM and never retries on `429` or `5xx`.
  Future<UploadedFile> uploadLocalFile(
    String uploadServerUrl,
    Stream<List<int>> stream, {
    required String fileName,
    String? folderId,
    String? contentType,
    int? contentLength,
  }) async {
    final validUrl = validateHttpUrl(uploadServerUrl, 'uploadServerUrl', rejectFragment: true);
    final part = MultipartFilePart.singleUse(
      stream: stream,
      fileName: requireNonEmpty(fileName, 'fileName'),
      contentType: contentType ?? 'application/octet-stream',
      contentLength: contentLength,
    );
    return _postMultipart(validUrl, part, folderId: folderId);
  }

  /// `POST {uploadServerUrl}?{api_key}` using a replayable stream factory.
  ///
  /// Retries on HTTP or envelope `429` reusing the same [uploadServerUrl],
  /// never on `5xx`.
  Future<UploadedFile> uploadLocalFileReplayable(
    String uploadServerUrl,
    Stream<List<int>> Function() streamFactory, {
    required String fileName,
    String? folderId,
    String? contentType,
    int? contentLength,
  }) async {
    final validUrl = validateHttpUrl(uploadServerUrl, 'uploadServerUrl', rejectFragment: true);
    final part = MultipartFilePart.replayable(
      streamFactory: streamFactory,
      fileName: requireNonEmpty(fileName, 'fileName'),
      contentType: contentType ?? 'application/octet-stream',
      contentLength: contentLength,
    );
    return _postMultipart(validUrl, part, folderId: folderId);
  }

  /// High-level single-use streaming upload: fetches `GET /upload/server` (unless
  /// [uploadServerUrl] is provided) and streams [stream] via `POST {uploadServerUrl}?{api_key}`.
  Future<UploadedFile> uploadFile(
    Stream<List<int>> stream, {
    required String fileName,
    String? folderId,
    String? contentType,
    int? contentLength,
    String? uploadServerUrl,
  }) async {
    final target = uploadServerUrl ?? (await getServer()).url;
    return uploadLocalFile(
      target,
      stream,
      fileName: fileName,
      folderId: folderId,
      contentType: contentType,
      contentLength: contentLength,
    );
  }

  /// High-level replayable streaming upload: fetches `GET /upload/server` once
  /// (unless [uploadServerUrl] is provided) and retries `429` reusing that exact URL.
  Future<UploadedFile> uploadFileReplayable(
    Stream<List<int>> Function() streamFactory, {
    required String fileName,
    String? folderId,
    String? contentType,
    int? contentLength,
    String? uploadServerUrl,
  }) async {
    final target = uploadServerUrl ?? (await getServer()).url;
    return uploadLocalFileReplayable(
      target,
      streamFactory,
      fileName: fileName,
      folderId: folderId,
      contentType: contentType,
      contentLength: contentLength,
    );
  }

  /// `GET /file/clone` (mutating GET — retries `429` only, never `5xx`).
  Future<ClonedFile> cloneFile(String fileCode, {String? folderId}) async {
    final validCode = requireNonEmpty(fileCode, 'fileCode');
    final response = await _transport.get(
      '/file/clone',
      {
        'file_code': validCode,
        'fld_id': folderId,
      },
      isIdempotent: false,
    );
    return DoodStreamJson.parseClonedFile(response, _apiKey, _maxRetryAfter);
  }

  Future<UploadedFile> _postMultipart(
    String uploadServerUrl,
    MultipartFilePart filePart, {
    String? folderId,
  }) async {
    final fields = <String, String>{'api_key': _apiKey};
    if (folderId != null && folderId.isNotEmpty) {
      fields['fld_id'] = folderId;
    }
    final response = await _transport.postMultipart(uploadServerUrl, fields, filePart);
    return DoodStreamJson.parseUploadedFile(response, _apiKey, _maxRetryAfter);
  }

  @override
  String toString() => 'UploadService(apiKey: $redactedMarker)';
}
