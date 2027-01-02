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
    final source = filePart.openStream();

    final request = http.StreamedRequest('POST', uploadUri)
      ..followRedirects = false
      ..headers['content-type'] = envelope.contentTypeHeader;

    final totalLength = envelope.computeTotalLength(filePart.contentLength);
    if (totalLength != null) {
      request.contentLength = totalLength;
    }

    final stopwatch = Stopwatch()..start();
    Duration remaining() {
      final left = _config.uploadTimeout - stopwatch.elapsed;
      return left.isNegative ? Duration.zero : left;
    }

    var settled = false;
    var cancelled = false;
    var hasSourceError = false;
    StreamSubscription<List<int>>? sourceSub;
    StreamController<List<int>>? composedController;
    Future<http.StreamedResponse>? responseFuture;
    final outcome = Completer<http.StreamedResponse>();
    Timer? timeoutTimer;

    void cancelSource({Object? abortError, StackTrace? abortStackTrace}) {
      cancelled = true;
      final sub = sourceSub;
      sourceSub = null;
      if (sub != null) {
        unawaited(sub.cancel().catchError((Object _) {}));
      }
      final controller = composedController;
      if (controller != null && !controller.isClosed) {
        if (abortError != null) {
          controller.addError(abortError, abortStackTrace);
        }
        unawaited(controller.close().catchError((Object _) {}));
      }
    }

    void failOnce(Object error, [StackTrace? stackTrace]) {
      if (settled) return;
      settled = true;
      timeoutTimer?.cancel();
      cancelSource(abortError: error, abortStackTrace: stackTrace);
      outcome.completeError(error, stackTrace);
    }

    timeoutTimer = Timer(_config.uploadTimeout, () {
      failOnce(
        NetworkException(
          'Upload request timed out after ${_config.uploadTimeout}.',
          isTimeout: true,
          apiKey: _config.apiKey,
        ),
      );
    });

    try {
      responseFuture = _client.send(request);
    } on DoodStreamException catch (e, st) {
      _cancelUnlistenedStream(source);
      failOnce(e, st);
      return await outcome.future.then((_) => throw StateError('unreachable'));
    } on http.ClientException catch (e, st) {
      _cancelUnlistenedStream(source);
      failOnce(
        NetworkException('Upload request failed: ${e.message}', apiKey: _config.apiKey),
        st,
      );
      return await outcome.future.then((_) => throw StateError('unreachable'));
    } on Object catch (_, st) {
      _cancelUnlistenedStream(source);
      failOnce(
        NetworkException(
          'Upload request failed due to a network error.',
          apiKey: _config.apiKey,
        ),
        st,
      );
      return await outcome.future.then((_) => throw StateError('unreachable'));
    }

    // Observe early server responses or transport failures concurrently with upload pumping.
    unawaited(
      responseFuture.then(
        (response) {
          if (settled) {
            _drainResponseStream(response);
            return;
          }
          settled = true;
          timeoutTimer?.cancel();
          // Cancel source stream immediately if server answered before EOF (e.g. early 403/413).
          cancelSource();
          outcome.complete(response);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (hasSourceError) return;
          if (error is DoodStreamException) {
            failOnce(error, stackTrace);
          } else if (error is TimeoutException) {
            failOnce(
              NetworkException(
                'Upload request timed out after ${_config.uploadTimeout}.',
                isTimeout: true,
                apiKey: _config.apiKey,
              ),
              stackTrace,
            );
          } else if (error is http.ClientException) {
            failOnce(
              NetworkException('Upload request failed: ${error.message}', apiKey: _config.apiKey),
              stackTrace,
            );
          } else {
            failOnce(
              NetworkException(
                'Upload request failed due to a network error.',
                apiKey: _config.apiKey,
              ),
              stackTrace,
            );
          }
        },
      ),
    );

    final composed = _composeMultipartStream(
      envelope,
      source,
      onControllerCreated: (controller) => composedController = controller,
      onSourceSubscription: (sub) => sourceSub = sub,
      isCancelled: () => cancelled,
      onMarkSourceError: () => hasSourceError = true,
      onSourceError: (error, stackTrace) {
        final wrapped = error is DoodStreamException
            ? error
            : DoodStreamException(
                'Upload source stream failed: $error',
                apiKey: _config.apiKey,
              );
        failOnce(wrapped, stackTrace);
      },
    );

    // Pipe via addStream so IOClient pause/backpressure propagates to the source stream.
    unawaited(
      _pumpMultipartStream(
        request,
        composed,
        shouldAwaitClose: () => !cancelled && !hasSourceError,
        onPumpError: (error, stackTrace) {
          if (hasSourceError || settled) return;
          failOnce(
            NetworkException(
              'Upload request failed while streaming body.',
              apiKey: _config.apiKey,
            ),
            stackTrace,
          );
        },
      ),
    );

    final streamed = await outcome.future;
    try {
      final bodyBytes = await streamed.stream.toBytes().timeout(remaining());
      final retryAfter = _extractRetryAfter(streamed.headers);
      return HttpResponse(
        statusCode: streamed.statusCode,
        body: utf8.decode(bodyBytes, allowMalformed: true),
        retryAfter: retryAfter,
      );
    } on TimeoutException {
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
      throw NetworkException(
        'Upload request failed due to a network error.',
        apiKey: _config.apiKey,
      );
    }
  }

  Stream<List<int>> _composeMultipartStream(
    EncodedMultipartEnvelope envelope,
    Stream<List<int>> source, {
    required void Function(StreamController<List<int>>) onControllerCreated,
    required void Function(StreamSubscription<List<int>>?) onSourceSubscription,
    required bool Function() isCancelled,
    required void Function() onMarkSourceError,
    required void Function(Object error, StackTrace stackTrace) onSourceError,
  }) {
    late final StreamController<List<int>> controller;
    // Lifecycle is managed by controller.onCancel and caller's cancelSource().
    // ignore: cancel_subscriptions
    StreamSubscription<List<int>>? sourceSub;

    controller = StreamController<List<int>>(
      onListen: () {
        if (isCancelled()) {
          unawaited(controller.close());
          return;
        }
        controller.add(envelope.preamble);
        if (isCancelled()) {
          unawaited(controller.close());
          return;
        }
        sourceSub = source.listen(
          (chunk) {
            if (!isCancelled() && chunk.isNotEmpty) {
              controller.add(chunk);
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            // Mark error before emitting so sync listeners cannot race with responseFuture.onError.
            onMarkSourceError();
            // Propagate error downstream BEFORE closing so chunked transfer aborts
            // instead of sending a clean 0\r\n\r\n terminator (silently truncated upload).
            if (!controller.isClosed) {
              controller.addError(error, stackTrace);
              unawaited(controller.close());
            }
            onSourceError(error, stackTrace);
          },
          onDone: () {
            if (!isCancelled() && !controller.isClosed) {
              controller.add(envelope.epilogue);
            }
            if (!controller.isClosed) {
              unawaited(controller.close());
            }
          },
          cancelOnError: true,
        );
        onSourceSubscription(sourceSub);
      },
      onPause: () => sourceSub?.pause(),
      onResume: () => sourceSub?.resume(),
      onCancel: () {
        final sub = sourceSub;
        sourceSub = null;
        onSourceSubscription(null);
        return sub?.cancel();
      },
    );

    onControllerCreated(controller);
    return controller.stream;
  }

  Future<void> _pumpMultipartStream(
    http.StreamedRequest request,
    Stream<List<int>> composed, {
    required bool Function() shouldAwaitClose,
    required void Function(Object error, StackTrace stackTrace) onPumpError,
  }) async {
    try {
      await request.sink.addStream(composed);
      if (shouldAwaitClose()) {
        await request.sink.close();
      } else {
        // Always close the sink after abort/early-response so request.finalize() never hangs.
        // Unawaited because a buggy custom client may never subscribe to request.finalize().
        unawaited(request.sink.close().catchError((Object _) {}));
      }
    } on Object catch (error, stackTrace) {
      unawaited(request.sink.close().catchError((Object _) {}));
      onPumpError(error, stackTrace);
    }
  }

  void _cancelUnlistenedStream(Stream<List<int>> stream) {
    try {
      unawaited(
        stream
            .listen(
              (_) {},
              onError: (Object _) {},
              cancelOnError: true,
            )
            .cancel()
            .catchError((Object _) {}),
      );
    } on StateError {
      // Stream was already listened to or cancelled.
    }
  }

  void _drainResponseStream(http.StreamedResponse response) {
    try {
      unawaited(
        response.stream
            .listen(
              (_) {},
              onError: (Object _) {},
              cancelOnError: true,
            )
            .cancel()
            .catchError((Object _) {}),
      );
    } on StateError {
      // Stream was already consumed or listened to by caller/transport.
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
