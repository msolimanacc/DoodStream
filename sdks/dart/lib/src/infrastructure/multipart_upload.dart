import 'dart:convert';
import 'dart:typed_data';

import '../domain/ports.dart';
import 'api_key_redactor.dart';

/// Pre-encoded multipart preamble and epilogue surrounding a streamed file body.
///
/// Encoding headers manually gives exact RFC 7578 control over filename escaping
/// (`\` before `"`, ASCII control characters stripped), `Content-Type` header
/// sanitization, and CR/LF stripping on form values — without buffering the file in RAM.
final class EncodedMultipartEnvelope {
  const EncodedMultipartEnvelope({
    required this.boundary,
    required this.preamble,
    required this.epilogue,
  });

  final String boundary;
  final Uint8List preamble;
  final Uint8List epilogue;

  String get contentTypeHeader => 'multipart/form-data; boundary=$boundary';

  /// Returns exact total HTTP `Content-Length` if [fileContentLength] is known, else `null`.
  int? computeTotalLength(int? fileContentLength) {
    if (fileContentLength == null || fileContentLength < 0) return null;
    return preamble.length + fileContentLength + epilogue.length;
  }
}

/// Builds a streaming RFC 7578 multipart envelope around a [MultipartFilePart].
EncodedMultipartEnvelope buildMultipartEnvelope({
  required Map<String, String> fields,
  required MultipartFilePart filePart,
  String? boundary,
}) {
  final actualBoundary = boundary ?? ApiKeyRedactor.generateBoundary();
  final buffer = StringBuffer();

  for (final entry in fields.entries) {
    final safeName = ApiKeyRedactor.escapeMultipartFilename(entry.key);
    final safeValue = ApiKeyRedactor.stripCrLf(entry.value);
    buffer
      ..write('--$actualBoundary\r\n')
      ..write('Content-Disposition: form-data; name="$safeName"\r\n')
      ..write('\r\n')
      ..write(safeValue)
      ..write('\r\n');
  }

  final safeFileName = ApiKeyRedactor.escapeMultipartFilename(filePart.fileName);
  final safeContentType = ApiKeyRedactor.sanitizeHeaderValue(
    filePart.contentType,
    'application/octet-stream',
  );
  buffer
    ..write('--$actualBoundary\r\n')
    ..write('Content-Disposition: form-data; name="file"; filename="$safeFileName"\r\n')
    ..write('Content-Type: $safeContentType\r\n')
    ..write('\r\n');

  final preamble = Uint8List.fromList(utf8.encode(buffer.toString()));
  final epilogue = Uint8List.fromList(utf8.encode('\r\n--$actualBoundary--\r\n'));

  return EncodedMultipartEnvelope(
    boundary: actualBoundary,
    preamble: preamble,
    epilogue: epilogue,
  );
}
