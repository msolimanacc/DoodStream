import 'package:http/http.dart' as http;

import 'application/account_service.dart';
import 'application/extras_service.dart';
import 'application/file_service.dart';
import 'application/folder_service.dart';
import 'application/remote_upload_service.dart';
import 'application/upload_service.dart';
import 'domain/doodstream_config.dart';
import 'domain/errors.dart';
import 'domain/ports.dart';
import 'infrastructure/http_transport.dart';
import 'infrastructure/retrying_http_transport.dart';

/// Main entry point for the pure-Dart DoodStream API SDK (mobile, web, desktop, CLI, server).
final class DoodStreamClient {
  DoodStreamClient(
    this.config, {
    http.Client? httpClient,
    HttpTransport? transport,
    Sleeper sleeper = const DefaultSleeper(),
    double Function()? randomProvider,
    int Function()? nowMillis,
  }) : _transport = RetryingHttpTransport(
          inner: transport ??
              HttpTransportImpl(
                config: config,
                client: httpClient,
                nowMillis: nowMillis,
              ),
          policy: config.retryPolicy,
          apiKey: config.apiKey,
          sleeper: sleeper,
          randomProvider: randomProvider,
          rateLimiter: config.rateLimiter ??
              (config.enableRateLimiter
                  ? SlidingWindowRateLimiter(
                      maxRequests: DoodStreamConfig.defaultMaxRequestsPerSecond,
                      sleeper: sleeper,
                      nowMillis: nowMillis,
                    )
                  : null),
        ) {
    account = AccountService(
      transport: _transport,
      apiKey: config.apiKey,
      maxRetryAfter: config.retryPolicy.maxRetryAfter,
    );
    upload = UploadService(
      transport: _transport,
      apiKey: config.apiKey,
      maxRetryAfter: config.retryPolicy.maxRetryAfter,
    );
    remoteUpload = RemoteUploadService(
      transport: _transport,
      apiKey: config.apiKey,
      maxRetryAfter: config.retryPolicy.maxRetryAfter,
    );
    folders = FolderService(
      transport: _transport,
      apiKey: config.apiKey,
      maxRetryAfter: config.retryPolicy.maxRetryAfter,
    );
    files = FileService(
      transport: _transport,
      apiKey: config.apiKey,
      maxRetryAfter: config.retryPolicy.maxRetryAfter,
    );
    extras = ExtrasService(embedBaseUrl: config.embedBaseUrl);
  }

  /// Convenience factory using default settings and only an API key.
  factory DoodStreamClient.fromApiKey(
    String apiKey, {
    String baseUrl = DoodStreamConfig.defaultBaseUrl,
    String embedBaseUrl = DoodStreamConfig.defaultEmbedBaseUrl,
    http.Client? httpClient,
  }) =>
      DoodStreamClient(
        DoodStreamConfig(
          apiKey: apiKey,
          baseUrl: baseUrl,
          embedBaseUrl: embedBaseUrl,
        ),
        httpClient: httpClient,
      );

  final DoodStreamConfig config;
  final RetryingHttpTransport _transport;

  late final AccountService account;
  late final UploadService upload;
  late final RemoteUploadService remoteUpload;
  late final FolderService folders;
  late final FileService files;
  late final ExtrasService extras;

  /// Releases underlying HTTP client resources if owned by this SDK instance.
  void close() => _transport.close();

  @override
  String toString() =>
      'DoodStreamClient(apiKey: $redactedMarker, baseUrl: ${config.baseUrl}, '
      'embedBaseUrl: ${config.embedBaseUrl})';
}
