import 'dart:math';

import '../domain/errors.dart';
import '../domain/ports.dart';
import '../domain/retry_policy.dart';
import 'doodstream_json.dart';

/// Idempotency-safe retry decorator wrapping any [HttpTransport].
///
/// - HTTP `429` or API-level envelope `429` is retried on ALL 20 GETs and
///   ONLY replayable `POST` uploads.
/// - Transient `5xx` is retried ONLY on the 13 idempotent read GETs, NEVER on
///   the 7 mutating GETs or `POST` uploads.
/// - Optional [RateLimiter] is invoked once per attempt inside this decorator
///   so custom transports and custom `http.Client` instances are rate-limited uniformly.
final class RetryingHttpTransport implements HttpTransport {
  RetryingHttpTransport({
    required HttpTransport inner,
    required RetryPolicy policy,
    required String apiKey,
    Sleeper sleeper = const DefaultSleeper(),
    double Function()? randomProvider,
    RateLimiter? rateLimiter,
  })  : _inner = inner,
        _policy = policy,
        _apiKey = apiKey,
        _sleeper = sleeper,
        _randomProvider = randomProvider ?? _defaultRandom,
        _rateLimiter = rateLimiter;

  final HttpTransport _inner;
  final RetryPolicy _policy;
  // Kept only so toString/future diagnostics remain explicit about redaction.
  // ignore: unused_field
  final String _apiKey;
  final Sleeper _sleeper;
  final double Function() _randomProvider;
  final RateLimiter? _rateLimiter;

  static double _defaultRandom() => Random().nextDouble();

  @override
  Future<HttpResponse> get(
    String path,
    Map<String, String?> query, {
    required bool isIdempotent,
  }) async {
    var attempt = 0;
    while (true) {
      await _rateLimiter?.acquire();
      final raw = await _inner.get(path, query, isIdempotent: isIdempotent);
      final response = _withCappedRetryAfter(raw);
      if (!_shouldRetryGet(response, isIdempotent) || attempt >= _policy.maxRetries) {
        return response;
      }
      await _sleeper.sleep(_computeDelay(attempt, response.retryAfter));
      attempt++;
    }
  }

  @override
  Future<HttpResponse> postMultipart(
    String absoluteUrl,
    Map<String, String> fields,
    MultipartFilePart filePart,
  ) async {
    if (!filePart.isReplayable) {
      await _rateLimiter?.acquire();
      final raw = await _inner.postMultipart(absoluteUrl, fields, filePart);
      return _withCappedRetryAfter(raw);
    }
    var attempt = 0;
    while (true) {
      await _rateLimiter?.acquire();
      final raw = await _inner.postMultipart(absoluteUrl, fields, filePart);
      final response = _withCappedRetryAfter(raw);
      if (!DoodStreamJson.isRateLimited(response) || attempt >= _policy.maxRetries) {
        return response;
      }
      await _sleeper.sleep(_computeDelay(attempt, response.retryAfter));
      attempt++;
    }
  }

  HttpResponse _withCappedRetryAfter(HttpResponse response) {
    final capped = DoodStreamJson.capRetryAfter(response.retryAfter, _policy.maxRetryAfter);
    if (capped == response.retryAfter) return response;
    return response.copyWith(retryAfter: capped, clearRetryAfter: capped == null);
  }

  bool _shouldRetryGet(HttpResponse response, bool isIdempotent) {
    final effective = DoodStreamJson.effectiveStatus(response);
    if (effective == 429) return true;
    if (!isIdempotent) return false;
    return effective >= 500 && effective <= 599;
  }

  Duration _computeDelay(int attempt, Duration? retryAfter) {
    if (retryAfter != null) {
      return DoodStreamJson.capRetryAfter(retryAfter, _policy.maxRetryAfter) ?? Duration.zero;
    }
    final baseMs = _policy.baseDelay.inMilliseconds.toDouble();
    final maxMs = _policy.maxDelay.inMilliseconds.toDouble();
    if (baseMs <= 0.0 || maxMs <= 0.0) return Duration.zero;

    var expMs = baseMs * pow(2.0, attempt).toDouble();
    if (!expMs.isFinite || expMs > maxMs) expMs = maxMs;
    if (_policy.jitterFactor > 0.0) {
      final sample = _randomProvider().clamp(0.0, 1.0);
      expMs *= 1.0 + _policy.jitterFactor * sample;
      if (!expMs.isFinite || expMs > maxMs) expMs = maxMs;
    }
    final rounded = expMs.round();
    return rounded <= 0 ? Duration.zero : Duration(milliseconds: rounded);
  }

  @override
  void close() => _inner.close();

  @override
  String toString() =>
      'RetryingHttpTransport(apiKey: $redactedMarker, maxRetries: ${_policy.maxRetries}, '
      'maxRetryAfter: ${_policy.maxRetryAfter}, rateLimiterEnabled: ${_rateLimiter != null})';
}
