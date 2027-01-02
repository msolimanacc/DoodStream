import 'dart:convert';
import 'dart:io';

import 'package:doodstream_sdk/doodstream_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _secret = 'SUPER_SECRET_KEY_abc123+xyz=';

String _fixture(String name) => File('../../spec/fixtures/$name').readAsStringSync();

class _RecordingSleeper implements Sleeper {
  final List<Duration> delays = [];
  @override
  Future<void> sleep(Duration duration) async => delays.add(duration);
}

class _CountingRateLimiter implements RateLimiter {
  int count = 0;
  @override
  Future<void> acquire() async => count++;
}

class _StubTransport implements HttpTransport {
  final List<HttpResponse> queue;
  int calls = 0;
  _StubTransport(this.queue);

  @override
  Future<HttpResponse> get(String path, Map<String, String?> query, {required bool isIdempotent}) async {
    return queue[calls++];
  }

  @override
  Future<HttpResponse> postMultipart(
    String absoluteUrl,
    Map<String, String> fields,
    MultipartFilePart filePart,
  ) async {
    return queue[calls++];
  }

  @override
  void close() {}
}

void main() {
  group('Exact 13-read / 7-mutating GET retry matrix', () {
    test('all 13 read GETs retry on 5xx and 429', () async {
      final ops = <String, Future<Object?> Function(DoodStreamClient)>{
        'account.getInfo': (c) => c.account.getInfo(),
        'account.getStats': (c) => c.account.getStats(),
        'account.getDmcaList': (c) => c.account.getDmcaList(),
        'upload.getServer': (c) => c.upload.getServer(),
        'remoteUpload.list': (c) => c.remoteUpload.list(),
        'remoteUpload.getStatus': (c) => c.remoteUpload.getStatus('abc'),
        'remoteUpload.getSlots': (c) => c.remoteUpload.getSlots(),
        'folders.list': (c) => c.folders.list(),
        'files.list': (c) => c.files.list(),
        'files.check': (c) => c.files.check('abc'),
        'files.getInfo': (c) => c.files.getInfo('abc'),
        'files.getImages': (c) => c.files.getImages('abc'),
        'files.search': (c) => c.files.search('q'),
      };
      expect(ops, hasLength(13));

      for (final entry in ops.entries) {
        var attempts = 0;
        final sleeper = _RecordingSleeper();
        final mock = MockClient((req) async {
          attempts++;
          if (attempts == 1) return http.Response('Bad Gateway', 502);
          if (attempts == 2) return http.Response(_fixture('error_rate_limit_429_string_status.json'), 200);
          return http.Response(jsonEncode({'msg': 'OK', 'status': 200}), 200);
        });
        final client = DoodStreamClient(
          DoodStreamConfig(
            apiKey: _secret,
            retryPolicy: const RetryPolicy(maxRetries: 2, baseDelay: Duration(milliseconds: 10)),
          ),
          httpClient: mock,
          sleeper: sleeper,
        );
        try {
          await entry.value(client);
        } on ApiException {
          // Minimal OK payload may fail model parsing after retry succeeds; we only assert attempts here.
        }
        expect(attempts, 3, reason: '${entry.key} should retry both 502 and 429');
        expect(sleeper.delays, hasLength(2));
        client.close();
      }
    });

    test('all 7 mutating GETs retry on 429 but NEVER on 5xx', () async {
      final ops = <String, Future<Object?> Function(DoodStreamClient)>{
        'upload.cloneFile': (c) => c.upload.cloneFile('abc'),
        'remoteUpload.add': (c) => c.remoteUpload.add('https://example.com/v.mp4'),
        'remoteUpload.performActions': (c) => c.remoteUpload.restartErrors(),
        'folders.create': (c) => c.folders.create('Movies'),
        'folders.rename': (c) => c.folders.rename('1', 'Docs'),
        'files.rename': (c) => c.files.rename('abc', 'New'),
        'files.move': (c) => c.files.move('abc', '0'),
      };
      expect(ops, hasLength(7));

      for (final entry in ops.entries) {
        // 5xx must NOT retry
        var attempts5xx = 0;
        final c5 = DoodStreamClient(
          DoodStreamConfig(
            apiKey: _secret,
            retryPolicy: const RetryPolicy(maxRetries: 3, baseDelay: Duration(milliseconds: 10)),
          ),
          httpClient: MockClient((_) async {
            attempts5xx++;
            return http.Response('Server Error', 503);
          }),
          sleeper: _RecordingSleeper(),
        );
        await expectLater(entry.value(c5), throwsA(isA<ApiException>()));
        expect(attempts5xx, 1, reason: '${entry.key} must NOT retry 503');
        c5.close();

        // 429 MUST retry
        var attempts429 = 0;
        final c429 = DoodStreamClient(
          DoodStreamConfig(
            apiKey: _secret,
            retryPolicy: const RetryPolicy(maxRetries: 2, baseDelay: Duration(milliseconds: 10)),
          ),
          httpClient: MockClient((_) async {
            attempts429++;
            if (attempts429 == 1) return http.Response('Too Many', 429);
            return http.Response(jsonEncode({'msg': 'OK', 'status': 200}), 200);
          }),
          sleeper: _RecordingSleeper(),
        );
        try {
          await entry.value(c429);
        } on ApiException {
          // Ignore minimal OK payload shape mismatch
        }
        expect(attempts429, 2, reason: '${entry.key} MUST retry 429');
        c429.close();
      }
    });
  });

  group('effectiveStatus retry gating parity', () {
    test('HTTP 401/403/404/302 + body 500 is NOT retried', () async {
      for (final code in [401, 403, 404, 302]) {
        var attempts = 0;
        final client = DoodStreamClient(
          DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 2)),
          httpClient: MockClient((_) async {
            attempts++;
            return http.Response(jsonEncode({'msg': 'err', 'status': 500}), code);
          }),
          sleeper: _RecordingSleeper(),
        );
        await expectLater(client.account.getInfo(), throwsA(isA<ApiException>()));
        expect(attempts, 1, reason: 'HTTP $code + body 500 must NOT retry');
        client.close();
      }
    });

    test('HTTP 429 + body 401/403/404 is NOT retried', () async {
      for (final bodyCode in [401, 403, 404]) {
        var attempts = 0;
        final client = DoodStreamClient(
          DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 2)),
          httpClient: MockClient((_) async {
            attempts++;
            return http.Response(jsonEncode({'msg': 'override', 'status': bodyCode}), 429);
          }),
          sleeper: _RecordingSleeper(),
        );
        await expectLater(client.account.getInfo(), throwsA(isA<ApiException>()));
        expect(attempts, 1, reason: 'HTTP 429 + body $bodyCode must NOT retry');
        client.close();
      }
    });

    test('non-2xx + body 429 IS retried (even on mutating GET)', () async {
      var attempts = 0;
      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          retryPolicy: const RetryPolicy(maxRetries: 2, baseDelay: Duration(milliseconds: 5)),
        ),
        httpClient: MockClient((_) async {
          attempts++;
          if (attempts == 1) {
            return http.Response(jsonEncode({'msg': 'Slow down', 'status': '429'}), 500);
          }
          return http.Response(_fixture('file_rename.json'), 200);
        }),
        sleeper: _RecordingSleeper(),
      );
      expect(await client.files.rename('xxx', 'Title'), isTrue);
      expect(attempts, 2);
      client.close();
    });
  });

  group('RateLimiter placement & Retry-After guards', () {
    test('RateLimiter acquires once per attempt inside RetryingHttpTransport with custom transport', () async {
      final limiter = _CountingRateLimiter();
      final sleeper = _RecordingSleeper();
      final stub = _StubTransport([
        const HttpResponse(statusCode: 429, body: 'Too fast', retryAfter: Duration(hours: 2)),
        HttpResponse(statusCode: 200, body: _fixture('upload_server.json')),
      ]);
      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          retryPolicy: const RetryPolicy(maxRetries: 2, maxRetryAfter: Duration(seconds: 30)),
          rateLimiter: limiter,
        ),
        transport: stub,
        sleeper: sleeper,
      );
      final server = await client.upload.getServer();
      expect(server.url, 'https://xxx.cloudatacdn.com/upload/01');
      expect(limiter.count, 2);
      expect(sleeper.delays, [const Duration(seconds: 30)]);
      client.close();
    });

    test('caps Retry-After propagated to RateLimitException from custom transport', () async {
      final stub = _StubTransport([
        const HttpResponse(statusCode: 429, body: 'Too fast', retryAfter: Duration(minutes: 10)),
      ]);
      final client = DoodStreamClient(
        DoodStreamConfig(
          apiKey: _secret,
          retryPolicy: const RetryPolicy(maxRetries: 0, maxRetryAfter: Duration(seconds: 15)),
        ),
        transport: stub,
        sleeper: _RecordingSleeper(),
      );
      await expectLater(
        client.account.getInfo(),
        throwsA(isA<RateLimitException>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 15))),
      );
      client.close();
    });

    test('parseRetryAfter handles delta-seconds, HTTP-date, NaN/Inf/-Inf/negative/non-ASCII/overflow', () {
      final now = DateTime.utc(2027, 1, 1, 12, 0, 0).millisecondsSinceEpoch;
      const cap = Duration(seconds: 60);
      expect(ApiKeyRedactor.parseRetryAfter('5', now, maxRetryAfter: cap), const Duration(seconds: 5));
      expect(ApiKeyRedactor.parseRetryAfter('1.5', now, maxRetryAfter: cap), const Duration(milliseconds: 1500));
      expect(ApiKeyRedactor.parseRetryAfter('-5', now, maxRetryAfter: cap), Duration.zero);
      expect(ApiKeyRedactor.parseRetryAfter('999', now, maxRetryAfter: cap), cap);
      expect(ApiKeyRedactor.parseRetryAfter('1e309', now, maxRetryAfter: cap), cap);
      expect(ApiKeyRedactor.parseRetryAfter('NaN', now, maxRetryAfter: cap), isNull);
      expect(ApiKeyRedactor.parseRetryAfter('Inf', now, maxRetryAfter: cap), isNull);
      expect(ApiKeyRedactor.parseRetryAfter('Infinity', now, maxRetryAfter: cap), isNull);
      expect(ApiKeyRedactor.parseRetryAfter('-Inf', now, maxRetryAfter: cap), isNull);
      expect(ApiKeyRedactor.parseRetryAfter('-Infinity', now, maxRetryAfter: cap), isNull);
      expect(ApiKeyRedactor.parseRetryAfter('٢', now, maxRetryAfter: cap), isNull);
      expect(
        ApiKeyRedactor.parseRetryAfter('Fri, 01 Jan 2027 12:00:12 GMT', now, maxRetryAfter: cap),
        const Duration(seconds: 12),
      );
      expect(ApiKeyRedactor.parseRetryAfter('Tue, 30 Feb 2027 12:00:00 GMT', now, maxRetryAfter: cap), isNull);
    });
  });

  group('API-key redaction across toString, snippets, and errors', () {
    test('toString redacts API key on config, client, services, and transports', () {
      final config = DoodStreamConfig(apiKey: _secret);
      final transport = RetryingHttpTransport(
        inner: HttpTransportImpl(config: config),
        policy: config.retryPolicy,
        apiKey: config.apiKey,
        sleeper: const DefaultSleeper(),
      );
      final client = DoodStreamClient(config, transport: transport);

      for (final obj in [
        config,
        client,
        client.account,
        client.upload,
        client.remoteUpload,
        client.folders,
        client.files,
        client.extras,
        transport,
      ]) {
        expect(obj.toString(), isNot(contains(_secret)), reason: '${obj.runtimeType}.toString leaked key');
      }
      client.close();
    });

    test('redacts JSON quotes, query params, bare ?key while preserving & and ?page=1', () {
      expect(
        ApiKeyRedactor.redact('{"api_key":"$_secret","key":"other"}', _secret),
        '{"api_key":"[REDACTED]","key":"[REDACTED]"}',
      );
      expect(
        ApiKeyRedactor.redact('https://cdn.example/upload/01?$_secret&foo=1', _secret),
        'https://cdn.example/upload/01?[REDACTED]&foo=1',
      );
      expect(
        ApiKeyRedactor.redact('https://doodapi.co/api/file/list?page=1&key=$_secret'),
        'https://doodapi.co/api/file/list?page=1&key=[REDACTED]',
      );
      expect(
        ApiKeyRedactor.redact('https://doodapi.co/api/file/list?key=[REDACTED]'),
        'https://doodapi.co/api/file/list?key=[REDACTED]',
      );
    });

    test('snippet redacts BEFORE truncation', () {
      final prefix = 'x' * 20;
      final body = '$prefix$_secret${'y' * 50}';
      final snippet = ApiKeyRedactor.createSnippet(body, _secret, maxLen: 30);
      expect(snippet, isNot(contains(_secret.substring(0, 6))));
      expect(snippet, contains('[REDACTED]'));
      expect(snippet, endsWith('...'));
    });

    test('wraps raw ClientException into NetworkException with redacted message', () async {
      final encoded = Uri.encodeQueryComponent(_secret);
      final client = DoodStreamClient(
        DoodStreamConfig(apiKey: _secret, retryPolicy: const RetryPolicy(maxRetries: 0)),
        httpClient: MockClient((_) async {
          throw http.ClientException(
            'Connection failed',
            Uri.parse('https://doodapi.co/api/account/info?key=$encoded'),
          );
        }),
      );
      await expectLater(
        client.account.getInfo(),
        throwsA(
          isA<NetworkException>()
              .having((e) => e.message, 'message', isNot(contains(_secret)))
              .having((e) => e.message, 'message', isNot(contains(encoded))),
        ),
      );
      client.close();
    });
  });
}
