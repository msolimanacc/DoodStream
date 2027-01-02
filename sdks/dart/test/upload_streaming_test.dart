import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';
import 'package:doodstream_sdk/doodstream_sdk_io.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

const _secret = 'key+with/special=chars&more';

String _fixture(String name) => File('../../spec/fixtures/$name').readAsStringSync();

class _RecordingClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request, List<int> bodyBytes) handler;
  final List<http.BaseRequest> requests = [];
  final List<List<int>> bodies = [];

  _RecordingClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final bytes = await request.finalize().toBytes();
    bodies.add(bytes);
    return handler(request, bytes);
  }
}

http.StreamedResponse _jsonResponse(String body, int status, {Map<String, String> headers = const {}}) {
  return http.StreamedResponse(
    Stream.value(utf8.encode(body)),
    status,
    headers: {'content-type': 'application/json', ...headers},
  );
}

void main() {
  group('Streaming multipart uploads (web-safe core)', () {
    test('uploadFile streams multipart without retry on 429 and disables redirects', () async {
      var uploadCalls = 0;
      final clientHttp = _RecordingClient((req, bodyBytes) async {
        if (req.url.path == '/api/upload/server') {
          return _jsonResponse(_fixture('upload_server.json'), 200);
        }
        uploadCalls++;
        expect(req.followRedirects, isFalse);
        expect(req.url.query, Uri.encodeQueryComponent(_secret));
        final text = utf8.decode(bodyBytes);
        expect(text, contains('name="api_key"'));
        expect(text, contains(_secret));
        expect(text, contains('name="fld_id"'));
        expect(text, contains('42'));
        expect(text, contains('filename="video.mp4"'));
        expect(text, contains('chunk1chunk2'));
        return _jsonResponse(_fixture('error_rate_limit_429_string_status.json'), 429);
      });

      final client = DoodStreamClient(
        DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 3)),
        httpClient: clientHttp,
      );
      final singleUseStream = Stream<List<int>>.fromIterable([
        utf8.encode('chunk1'),
        utf8.encode('chunk2'),
      ]);
      await expectLater(
        client.upload.uploadFile(
          singleUseStream,
          fileName: 'video.mp4',
          folderId: '42',
          contentType: 'video/mp4',
          contentLength: 12,
        ),
        throwsA(isA<RateLimitException>()),
      );
      expect(uploadCalls, 1, reason: 'Non-replayable stream must NOT retry on 429');
      expect(clientHttp.requests.last.contentLength, greaterThan(12));
      client.close();
    });

    test('uploadFileReplayable retries on 429 reusing the SAME uploadServerUrl', () async {
      var serverCalls = 0;
      var uploadCalls = 0;
      var factoryCalls = 0;
      final clientHttp = _RecordingClient((req, bodyBytes) async {
        if (req.url.path == '/api/upload/server') {
          serverCalls++;
          return _jsonResponse(_fixture('upload_server.json'), 200);
        }
        uploadCalls++;
        expect(utf8.decode(bodyBytes), contains('hello-stream'));
        if (uploadCalls == 1) {
          return _jsonResponse(_fixture('error_rate_limit_429_string_status.json'), 200);
        }
        return _jsonResponse(_fixture('upload_local_file.json'), 200);
      });

      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          retryPolicy: const RetryPolicy(maxRetries: 2, baseDelay: Duration(milliseconds: 1)),
        ),
        httpClient: clientHttp,
      );
      final uploaded = await client.upload.uploadFileReplayable(
        () {
          factoryCalls++;
          return Stream.value(utf8.encode('hello-stream'));
        },
        fileName: 'movie.mp4',
      );
      expect(uploaded.fileCode, 'xxx');
      expect(uploaded.protectedDownload, 'https://dood.to/d/zzz');
      expect(uploaded.canPlay, isTrue);
      expect(serverCalls, 1);
      expect(uploadCalls, 2);
      expect(factoryCalls, 2);
      client.close();
    });

    test('uploadFileReplayable does NOT retry on 502 HTML CDN error', () async {
      var uploadCalls = 0;
      final clientHttp = _RecordingClient((req, _) async {
        uploadCalls++;
        return http.StreamedResponse(
          Stream.value(utf8.encode(_fixture('upload_cdn_html_error.txt'))),
          502,
          headers: {'content-type': 'text/html'},
        );
      });
      final client = DoodStreamClient(
        DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 3)),
        httpClient: clientHttp,
      );
      await expectLater(
        client.upload.uploadFileReplayable(
          () => Stream.value([1, 2, 3]),
          fileName: 'a.mp4',
          uploadServerUrl: 'https://cdn.example/upload/01',
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 502)),
      );
      expect(uploadCalls, 1);
      client.close();
    });

    test('appends &{encodedKey} when uploadServerUrl already has query string and rejects #fragment', () async {
      final clientHttp = _RecordingClient((req, _) async {
        expect(req.url.toString(), 'https://cdn.example/upload/01?node=1&${Uri.encodeQueryComponent(_secret)}');
        return _jsonResponse(_fixture('upload_local_file.json'), 200);
      });
      final client = DoodStreamClient(DoodStreamConfig(apiKey: _secret), httpClient: clientHttp);
      await client.upload.uploadFile(
        Stream.value([1, 2]),
        fileName: 'a.mp4',
        uploadServerUrl: 'https://cdn.example/upload/01?node=1',
      );
      await expectLater(
        client.upload.uploadFile(
          Stream.value([1, 2]),
          fileName: 'a.mp4',
          uploadServerUrl: 'https://cdn.example/upload/01#frag',
        ),
        throwsA(isA<ValidationException>()),
      );
      client.close();
    });

    test('sanitizes multipart filename (escape \\ before "), Content-Type, and form values', () async {
      late String captured;
      final clientHttp = _RecordingClient((req, bodyBytes) async {
        captured = utf8.decode(bodyBytes);
        return _jsonResponse(_fixture('upload_local_file.json'), 200);
      });
      final client = DoodStreamClient(DoodStreamConfig(apiKey: _secret), httpClient: clientHttp);
      await client.upload.uploadFile(
        Stream.value(utf8.encode('data')),
        fileName: 'a\\b"c\r\nX-Injected: yes\x00\x7f.mp4',
        folderId: '42\r\nInjected: bad',
        contentType: 'video/mp4\r\nX-Evil: 1\x01',
        uploadServerUrl: 'https://cdn.example/upload/01',
      );
      expect(captured, contains(r'filename="a\\b\"cX-Injected: yes.mp4"'));
      expect(captured, contains('Content-Type: video/mp4X-Evil: 1\r\n'));
      expect(captured, contains('\r\n42Injected: bad\r\n'));
      expect(captured, isNot(contains('\r\nX-Injected')));
      expect(captured, isNot(contains('\r\nX-Evil')));
      client.close();
    });
  });

  group('dart:io helper (doodstream_sdk_io.dart)', () {
    test('uploadFileFromPath streams temp file with Content-Length and retries on 429', () async {
      final tempDir = await Directory.systemTemp.createTemp('doodstream_dart_test_');
      final file = File('${tempDir.path}/sample.mp4');
      await file.writeAsBytes(utf8.encode('streaming-file-bytes-12345'));
      try {
        var uploadCalls = 0;
        final clientHttp = _RecordingClient((req, bodyBytes) async {
          if (req.url.path == '/api/upload/server') {
            return _jsonResponse(_fixture('upload_server.json'), 200);
          }
          uploadCalls++;
          expect(utf8.decode(bodyBytes), contains('streaming-file-bytes-12345'));
          expect(utf8.decode(bodyBytes), contains('filename="sample.mp4"'));
          if (uploadCalls == 1) return _jsonResponse('Too Many', 429);
          return _jsonResponse(_fixture('upload_local_file.json'), 200);
        });
        final client = DoodStreamClient(
          DoodStreamConfig(
            apiKey: _secret,
            retryPolicy: const RetryPolicy(maxRetries: 2, baseDelay: Duration(milliseconds: 1)),
          ),
          httpClient: clientHttp,
        );
        final uploaded = await uploadFileFromPath(client, file.path, folderId: '7');
        expect(uploaded.fileCode, 'xxx');
        expect(uploadCalls, 2);
        expect(clientHttp.requests.last.contentLength, isNotNull);

        // Also verify extension method on UploadService
        final uploaded2 = await client.upload.uploadFileFromPath(
          file.path,
          uploadServerUrl: 'https://cdn.example/upload/01',
        );
        expect(uploaded2.fileCode, 'xxx');
        client.close();
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('Streaming resilience regressions', () {
    test('propagates pause/resume backpressure from HTTP sink to source stream', () async {
      var paused = false;
      var resumed = false;
      final sourceDone = Completer<void>();
      late final StreamController<List<int>> source;
      source = StreamController<List<int>>(
        onPause: () => paused = true,
        onResume: () {
          resumed = true;
          source.add(utf8.encode('chunk2'));
          unawaited(source.close().then((_) => sourceDone.complete()));
        },
      );

      final clientHttp = _CallbackClient((request) async {
        final received = <int>[];
        final sub = request.finalize().listen(received.addAll);
        source.add(utf8.encode('chunk1'));
        await Future<void>.delayed(Duration.zero);
        sub.pause();
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(paused, isTrue);
        sub.resume();
        await sourceDone.future;
        await sub.asFuture<void>();
        await sub.cancel();
        expect(resumed, isTrue);
        expect(utf8.decode(received), contains('chunk1chunk2'));
        return _jsonResponse(_fixture('upload_local_file.json'), 200);
      });

      final client = DoodStreamClient(
        DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 0)),
        httpClient: clientHttp,
      );
      final uploaded = await client.upload.uploadFile(
        source.stream,
        fileName: 'backpressure.mp4',
        uploadServerUrl: 'https://cdn.example/upload/01',
      );
      expect(uploaded.fileCode, 'xxx');
      await source.close();
      client.close();
    });

    test('mid-stream error propagates via addError (no truncated clean close) and drains late response', () async {
      Object? downstreamError;
      var downstreamSawDone = false;
      var lateResponseCancelled = false;
      final lateResponseCompleter = Completer<http.StreamedResponse>();
      final source = StreamController<List<int>>();

      final clientHttp = _CallbackClient((request) {
        request.finalize().listen(
          (_) {},
          onError: (Object error) => downstreamError = error,
          onDone: () => downstreamSawDone = true,
          cancelOnError: true,
        );
        return lateResponseCompleter.future;
      });

      final client = DoodStreamClient(
        DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 0)),
        httpClient: clientHttp,
      );

      final uploadFuture = client.upload.uploadFile(
        source.stream,
        fileName: 'broken.mp4',
        uploadServerUrl: 'https://cdn.example/upload/01',
      );
      source.add(utf8.encode('partial'));
      await Future<void>.delayed(Duration.zero);
      source.addError(StateError('disk read failed $_secret'));

      try {
        await uploadFuture;
        fail('Expected DoodStreamException');
      } on DoodStreamException catch (e) {
        expect(e, isNot(isA<NetworkException>()));
        expect(e.message, contains('disk read failed'));
        expect(e.message, isNot(contains(_secret)));
      }

      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(downstreamError, isA<StateError>());
      expect(downstreamSawDone, isFalse);

      // Late server response must be drained/cancelled cleanly without leaking or throwing.
      final lateStream = StreamController<List<int>>(
        onCancel: () => lateResponseCancelled = true,
      );
      lateResponseCompleter.complete(http.StreamedResponse(lateStream.stream, 200));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(lateResponseCancelled, isTrue);
      await lateStream.close();
      await source.close();
      client.close();
    });

    test('stalled source stream triggers uploadTimeout, aborts request.finalize(), cancels source, and drains late response', () async {
      var sourceCancelled = false;
      var lateResponseCancelled = false;
      final requestTerminated = Completer<Object?>();
      final lateResponseCompleter = Completer<http.StreamedResponse>();
      final source = StreamController<List<int>>(
        onCancel: () => sourceCancelled = true,
      );

      final clientHttp = _CallbackClient((request) {
        // Do NOT manually cancel sub: verify HttpTransportImpl terminates request.finalize().
        request.finalize().listen(
          (_) {},
          onError: (Object error) {
            if (!requestTerminated.isCompleted) requestTerminated.complete(error);
          },
          onDone: () {
            if (!requestTerminated.isCompleted) requestTerminated.complete(null);
          },
          cancelOnError: true,
        );
        return lateResponseCompleter.future;
      });

      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          uploadTimeout: const Duration(milliseconds: 40),
          retryPolicy: const RetryPolicy(maxRetries: 0),
        ),
        httpClient: clientHttp,
      );

      await expectLater(
        client.upload.uploadFile(
          source.stream,
          fileName: 'stalled.mp4',
          uploadServerUrl: 'https://cdn.example/upload/01',
        ),
        throwsA(isA<NetworkException>().having((e) => e.isTimeout, 'isTimeout', isTrue)),
      );
      expect(sourceCancelled, isTrue);

      final termError = await requestTerminated.future.timeout(const Duration(milliseconds: 200));
      expect(termError, isA<NetworkException>());

      final lateStream = StreamController<List<int>>(
        onCancel: () => lateResponseCancelled = true,
      );
      lateResponseCompleter.complete(http.StreamedResponse(lateStream.stream, 200));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(lateResponseCancelled, isTrue);
      await lateStream.close();
      await source.close();
      client.close();
    });

    test('early server rejection cancels source stream immediately without waiting for EOF', () async {
      var sourceCancelled = false;
      final source = StreamController<List<int>>(
        onCancel: () => sourceCancelled = true,
      );

      final clientHttp = _CallbackClient((request) async {
        final receivedChunk = Completer<void>();
        final sub = request.finalize().listen((_) {
          if (!receivedChunk.isCompleted) receivedChunk.complete();
        });
        await receivedChunk.future;
        unawaited(sub.cancel());
        return _jsonResponse(_fixture('error_invalid_key_403.json'), 403);
      });

      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          uploadTimeout: const Duration(seconds: 5),
          retryPolicy: const RetryPolicy(maxRetries: 0),
        ),
        httpClient: clientHttp,
      );

      final uploadFuture = client.upload.uploadFile(
        source.stream,
        fileName: 'rejected.mp4',
        uploadServerUrl: 'https://cdn.example/upload/01',
      );
      source.add(utf8.encode('first-chunk'));

      await expectLater(
        uploadFuture,
        throwsA(isA<AuthenticationException>()),
      );
      expect(sourceCancelled, isTrue);
      await source.close();
      client.close();
    });

    test('synchronous throw from http.Client.send cancels source and does not hang on request.sink.close', () async {
      var sourceCancelled = false;
      final source = StreamController<List<int>>(
        onCancel: () => sourceCancelled = true,
      );
      final clientHttp = _CallbackClient((_) {
        throw http.ClientException('sync boom $_secret');
      });

      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          uploadTimeout: const Duration(milliseconds: 200),
          retryPolicy: const RetryPolicy(maxRetries: 0),
        ),
        httpClient: clientHttp,
      );

      await expectLater(
        client.upload.uploadFile(
          source.stream,
          fileName: 'sync_fail.mp4',
          uploadServerUrl: 'https://cdn.example/upload/01',
        ),
        throwsA(
          isA<NetworkException>()
              .having((e) => e.message, 'message', isNot(contains(_secret)))
              .having((e) => e.isTimeout, 'isTimeout', isFalse),
        ),
      );
      expect(sourceCancelled, isTrue);
      await source.close();
      client.close();
    });

    test('async ClientException from send cancels source stream and redacts message', () async {
      var sourceCancelled = false;
      final source = StreamController<List<int>>(
        onCancel: () => sourceCancelled = true,
      );
      final clientHttp = _CallbackClient((request) async {
        final sub = request.finalize().listen((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 5));
        unawaited(sub.cancel());
        throw http.ClientException('socket reset $_secret');
      });

      final client = DoodStreamClient(
        DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 0)),
        httpClient: clientHttp,
      );

      await expectLater(
        client.upload.uploadFile(
          source.stream,
          fileName: 'reset.mp4',
          uploadServerUrl: 'https://cdn.example/upload/01',
        ),
        throwsA(
          isA<NetworkException>().having((e) => e.message, 'message', isNot(contains(_secret))),
        ),
      );
      expect(sourceCancelled, isTrue);
      await source.close();
      client.close();
    });
  });

  group('Web safety', () {
    test('lib/doodstream_sdk.dart and lib/src/** have zero dart:io imports', () {
      final coreFiles = [
        File('lib/doodstream_sdk.dart'),
        ...Directory('lib/src').listSync(recursive: true).whereType<File>(),
      ];
      for (final file in coreFiles) {
        final content = file.readAsStringSync();
        expect(
          content,
          isNot(contains("import 'dart:io'")),
          reason: '${file.path} must remain web-safe without dart:io',
        );
        expect(
          content,
          isNot(contains('import "dart:io"')),
          reason: '${file.path} must remain web-safe without dart:io',
        );
      }
    });
  });
}

class _CallbackClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;
  _CallbackClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => handler(request);
}
