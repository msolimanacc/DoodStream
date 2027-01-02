/// `dart:io` helpers for streaming local filesystem uploads on mobile, desktop, CLI, and server.
///
/// Do **not** import this library on Flutter Web; use `package:doodstream_sdk/doodstream_sdk.dart`
/// with `client.upload.uploadFile` / `client.upload.uploadFileReplayable` instead.
library;

import 'dart:io';

import 'doodstream_sdk.dart';

/// Streams a local file from [filePath] to DoodStream without buffering it into RAM.
///
/// Uses `File(filePath).openRead()` as a replayable stream factory and passes
/// `File(filePath).length()` so the HTTP request includes an exact `Content-Length`
/// and can safely retry on HTTP/API `429` reusing the same `uploadServerUrl`.
Future<UploadedFile> uploadFileFromPath(
  DoodStreamClient client,
  String filePath, {
  String? folderId,
  String? fileName,
  String? contentType,
  String? uploadServerUrl,
}) =>
    client.upload.uploadFileFromPath(
      filePath,
      folderId: folderId,
      fileName: fileName,
      contentType: contentType,
      uploadServerUrl: uploadServerUrl,
    );

/// `dart:io` filesystem upload extension on [UploadService].
extension DoodStreamUploadServiceIo on UploadService {
  /// Streams a local file from [filePath] to DoodStream without buffering it into RAM.
  Future<UploadedFile> uploadFileFromPath(
    String filePath, {
    String? folderId,
    String? fileName,
    String? contentType,
    String? uploadServerUrl,
  }) async {
    final validPath = requireNonEmpty(filePath, 'filePath');
    final file = File(validPath);
    final length = await file.length();
    final resolvedName = fileName != null && fileName.trim().isNotEmpty
        ? fileName.trim()
        : _basename(validPath);

    return uploadFileReplayable(
      () => file.openRead(),
      fileName: resolvedName,
      folderId: folderId,
      contentType: contentType,
      contentLength: length,
      uploadServerUrl: uploadServerUrl,
    );
  }
}

String _basename(String path) {
  final normalized = path.replaceAll(r'\', '/');
  final index = normalized.lastIndexOf('/');
  final name = index >= 0 ? normalized.substring(index + 1) : normalized;
  return name.isEmpty ? 'upload.bin' : name;
}
