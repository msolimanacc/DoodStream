import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../application/validation.dart';
import '../domain/doodstream_config.dart';
import '../domain/errors.dart';
import '../domain/ports.dart';
import 'api_key_redactor.dart';
import 'multipart_upload.dart';

/// Pure-Dart [HttpTransport] backed by `package:http` (works on mobile, desktop, CLI, and web).
final class HttpTransportImpl implements HttpTransport {
  HttpTransportImpl({
    required DoodStreamConfig config,
    http.Client? client,
    int Function()? nowMillis,
  })  : _config = config,
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _nowMillis = nowMillis ?? _defaultNowMillis;

  final DoodStreamConfig _config;
  final http.Client _client;
  final bool _ownsClient;
  final int Function() _nowMillis;

  static int _defaultNowMillis() => DateTime.now().millisecondsSinceEpoch;

  @override
  Future<HttpResponse> get(
    String path,
    Map<String, String?> query, {
    required bool isIdempotent,
  }) async {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final queryParams = <String, String>{'key': _config.apiKey};
    for (final entry in query.entries) {
      final value = entry.value;
      if (value != null) {
        queryParams[entry.key] = value;
      }
    }
    final uri = Uri.parse('${_config.baseUrl}$normalizedPath')
        .replace(queryParameters: queryParams);

    final request = http.Request('GET', uri)..followRedirects = false;
    try {
      final streamed = await _client.send(request).timeout(_config.timeout);
      final response = await http.Response.fromStream(streamed).timeout(_config.timeout);
      final retryAfter = _extractRetryAfter(response.headers);
      return HttpResponse(
        statusCode: response.statusCode,
        body: utf8.decode(response.bodyBytes, allowMalformed: true),
        retryAfter: retryAfter,
      );
    } on TimeoutException {
      throw NetworkException(
        'Request to $normalizedPath timed out after ${_config.timeout}.',
        isTimeout: true,
        apiKey: _config.apiKey,
      );
    } on http.ClientException catch (e) {
      throw NetworkException(
        'HTTP request to $normalizedPath failed: ${e.message}',
        apiKey: _config.apiKey,
      );
    } on Object {
      throw NetworkException(
        'HTTP request to $normalizedPath failed due to a network error.',
        apiKey: _config.apiKey,
      );
    }
  }

  @override
  Future<HttpResponse> postMultipart(
    String absoluteUrl,
    Map<String, String> fields,
    MultipartFilePart filePart,
  ) async {
    final validBase = validateHttpUrl(absoluteUrl, 'uploadServerUrl', rejectFragment: true);
    final uploadUri = _appendBareApiKey(validBase, _config.apiKey);
    final envelope = buildMultipartEnvelope(fields: fields, filePart: filePart);

    final request = http.StreamedRequest('POST', uploadUri)
      ..followRedirects = false
      ..headers['content-type'] = envelope.contentTypeHeader;

    final totalLength = envelope.computeTotalLength(filePart.contentLength);
    if (totalLength != null) {
      request.contentLength = totalLength;
    }

    Future<http.StreamedResponse>? responseFuture;
    try {
      responseFuture = _client.send(request);
      await _pumpMultipartStream(request, envelope, filePart);
      final streamed = await responseFuture.timeout(_config.uploadTimeout);
      final bodyBytes = await streamed.stream.toBytes().timeout(_config.uploadTimeout);
      final retryAfter = _extractRetryAfter(streamed.headers);
      return HttpResponse(
        statusCode: streamed.statusCode,
        body: utf8.decode(bodyBytes, allowMalformed: true),
        retryAfter: retryAfter,
      );
    } on StateError {
      if (responseFuture != null) {
        unawaited(
          responseFuture.catchError((Object _) => http.StreamedResponse(const Stream.empty(), 0)),
        );
      }
      rethrow;
    } on TimeoutException {
      if (responseFuture != null) {
        unawaited(
          responseFuture.catchError((Object _) => http.StreamedResponse(const Stream.empty(), 0)),
        );
      }
      throw NetworkException(
        'Upload request timed out after ${_config.uploadTimeout}.',
        isTimeout: true,
        apiKey: _config.apiKey,
      );
    } on http.ClientException catch (e) {
      throw NetworkException(
        'Upload request failed: ${e.message}',
        apiKey: _config.apiKey,
      );
    } on DoodStreamException {
      rethrow;
    } on Object {
      if (responseFuture != null) {
        unawaited(
          responseFuture.catchError((Object _) => http.StreamedResponse(const Stream.empty(), 0)),
        );
      }
      throw NetworkException(
        'Upload request failed due to a network error.',
        apiKey: _config.apiKey,
      );
    }
  }

  Future<void> _pumpMultipartStream(
    http.StreamedRequest request,
    EncodedMultipartEnvelope envelope,
    MultipartFilePart filePart,
  ) async {
    try {
      request.sink.add(envelope.preamble);
      await for (final chunk in filePart.openStream()) {
        if (chunk.isNotEmpty) {
          request.sink.add(chunk);
        }
      }
      request.sink.add(envelope.epilogue);
      await request.sink.close();
    } on Object {
      unawaited(request.sink.close().catchError((Object _) {}));
      rethrow;
    }
  }

  Uri _appendBareApiKey(String baseUrl, String apiKey) {
    final encodedKey = percentEncodeComponent(apiKey);
    final String joined;
    if (baseUrl.endsWith('?') || baseUrl.endsWith('&')) {
      joined = '$baseUrl$encodedKey';
    } else if (baseUrl.contains('?')) {
      joined = '$baseUrl&$encodedKey';
    } else {
      joined = '$baseUrl?$encodedKey';
    }
    return Uri.parse(joined);
  }

  Duration? _extractRetryAfter(Map<String, String> headers) {
    String? raw;
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'retry-after') {
        raw = entry.value;
        break;
      }
    }
    return ApiKeyRedactor.parseRetryAfter(
      raw,
      _nowMillis(),
      maxRetryAfter: _config.retryPolicy.maxRetryAfter,
    );
  }

  @override
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  @override
  String toString() =>
      'HttpTransportImpl(baseUrl: ${_config.baseUrl}, apiKey: $redactedMarker)';
}
