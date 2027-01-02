import '../application/validation.dart';
import 'errors.dart';
import 'ports.dart';
import 'retry_policy.dart';

/// Immutable configuration for [DoodStreamClient].
class DoodStreamConfig {
  DoodStreamConfig({
    required String apiKey,
    String baseUrl = defaultBaseUrl,
    String embedBaseUrl = defaultEmbedBaseUrl,
    this.timeout = defaultTimeout,
    this.uploadTimeout = defaultUploadTimeout,
    this.retryPolicy = const RetryPolicy(),
    this.enableRateLimiter = false,
    this.rateLimiter,
  })  : apiKey = requireNonEmpty(apiKey, 'apiKey'),
        baseUrl = normalizeHttpBaseUrl(baseUrl, 'baseUrl'),
        embedBaseUrl = normalizeHttpBaseUrl(embedBaseUrl, 'embedBaseUrl') {
    if (timeout <= Duration.zero) {
      throw ValidationException('timeout', 'timeout must be positive.');
    }
    if (uploadTimeout <= Duration.zero) {
      throw ValidationException('uploadTimeout', 'uploadTimeout must be positive.');
    }
    if (retryPolicy.maxRetries < 0) {
      throw ValidationException('retryPolicy.maxRetries', 'maxRetries must be >= 0.');
    }
  }

  static const String defaultBaseUrl = 'https://doodapi.co/api';
  static const String defaultEmbedBaseUrl = 'https://dood.so';
  static const Duration defaultTimeout = Duration(seconds: 30);
  static const Duration defaultUploadTimeout = Duration(minutes: 10);
  static const int defaultMaxRequestsPerSecond = 10;

  final String apiKey;
  final String baseUrl;
  final String embedBaseUrl;
  final Duration timeout;
  final Duration uploadTimeout;
  final RetryPolicy retryPolicy;
  final bool enableRateLimiter;
  final RateLimiter? rateLimiter;

  @override
  String toString() => 'DoodStreamConfig(apiKey: $redactedMarker, baseUrl: $baseUrl, '
      'embedBaseUrl: $embedBaseUrl, timeout: $timeout, uploadTimeout: $uploadTimeout, '
      'retryPolicy: $retryPolicy, enableRateLimiter: $enableRateLimiter, '
      'rateLimiterEnabled: ${rateLimiter != null || enableRateLimiter})';
}
