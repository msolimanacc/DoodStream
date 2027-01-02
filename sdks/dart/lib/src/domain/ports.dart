import 'dart:async';
import 'dart:collection';

/// Normalized HTTP response returned by an [HttpTransport].
class HttpResponse {
  const HttpResponse({
    required this.statusCode,
    required this.body,
    this.retryAfter,
  });

  final int statusCode;
  final String body;
  final Duration? retryAfter;

  HttpResponse copyWith({
    int? statusCode,
    String? body,
    Duration? retryAfter,
    bool clearRetryAfter = false,
  }) =>
      HttpResponse(
        statusCode: statusCode ?? this.statusCode,
        body: body ?? this.body,
        retryAfter: clearRetryAfter ? null : (retryAfter ?? this.retryAfter),
      );
}

/// Streaming multipart file source passed to [HttpTransport.postMultipart].
///
/// Use [MultipartFilePart.singleUse] for non-replayable streams (never retried on `429`),
/// or [MultipartFilePart.replayable] with a stream factory (safe to retry on `429`).
class MultipartFilePart {
  MultipartFilePart.singleUse({
    required Stream<List<int>> stream,
    required this.fileName,
    this.contentType = 'application/octet-stream',
    this.contentLength,
  })  : _stream = stream,
        _streamFactory = null,
        isReplayable = false;

  MultipartFilePart.replayable({
    required Stream<List<int>> Function() streamFactory,
    required this.fileName,
    this.contentType = 'application/octet-stream',
    this.contentLength,
  })  : _stream = null,
        _streamFactory = streamFactory,
        isReplayable = true;

  final Stream<List<int>>? _stream;
  final Stream<List<int>> Function()? _streamFactory;
  final String fileName;
  final String contentType;
  final int? contentLength;
  final bool isReplayable;
  bool _consumed = false;

  /// Opens a fresh byte stream for the current upload attempt.
  Stream<List<int>> openStream() {
    final factory = _streamFactory;
    if (factory != null) {
      return factory();
    }
    if (_consumed || _stream == null) {
      throw StateError('Non-replayable MultipartFilePart stream has already been consumed.');
    }
    _consumed = true;
    return _stream;
  }
}

/// Abstract HTTP transport port for unit testing and custom stacks.
abstract interface class HttpTransport {
  Future<HttpResponse> get(
    String path,
    Map<String, String?> query, {
    required bool isIdempotent,
  });

  Future<HttpResponse> postMultipart(
    String absoluteUrl,
    Map<String, String> fields,
    MultipartFilePart filePart,
  );

  void close();
}

/// Delay hook used by `RetryingHttpTransport` for deterministic testing.
abstract interface class Sleeper {
  Future<void> sleep(Duration duration);
}

/// Default wall-clock sleeper using `Future<void>.delayed`.
class DefaultSleeper implements Sleeper {
  const DefaultSleeper();

  @override
  Future<void> sleep(Duration duration) => Future<void>.delayed(duration);
}

/// Client-side rate limiter hook invoked once per HTTP attempt inside `RetryingHttpTransport`.
abstract interface class RateLimiter {
  Future<void> acquire();
}

/// Pure-Dart sliding-window rate limiter defaulting to 10 requests per second.
class SlidingWindowRateLimiter implements RateLimiter {
  SlidingWindowRateLimiter({
    this.maxRequests = 10,
    this.window = const Duration(seconds: 1),
    Sleeper sleeper = const DefaultSleeper(),
    int Function()? nowMillis,
  })  : assert(maxRequests > 0, 'maxRequests must be > 0'),
        _sleeper = sleeper,
        _nowMillis = nowMillis ?? _defaultNowMillis;

  final int maxRequests;
  final Duration window;
  final Sleeper _sleeper;
  final int Function() _nowMillis;
  final Queue<int> _timestamps = Queue<int>();

  static int _defaultNowMillis() => DateTime.now().millisecondsSinceEpoch;

  @override
  Future<void> acquire() async {
    final windowMs = window.inMilliseconds;
    while (true) {
      final now = _nowMillis();
      while (_timestamps.isNotEmpty && now - _timestamps.first >= windowMs) {
        _timestamps.removeFirst();
      }
      if (_timestamps.length < maxRequests) {
        _timestamps.addLast(now);
        return;
      }
      final waitMs = windowMs - (now - _timestamps.first);
      if (waitMs > 0) {
        await _sleeper.sleep(Duration(milliseconds: waitMs));
      }
    }
  }
}
