/// Pure-Dart, web-safe SDK for the DoodStream API.
///
/// Zero `dart:io` imports are reachable from this entrypoint so it compiles cleanly
/// on Flutter Web, mobile, desktop, CLI, and server targets. For local filesystem
/// uploads via `dart:io` `File`, import `package:doodstream_sdk/doodstream_sdk_io.dart`.
library;

export 'src/application/account_service.dart';
export 'src/application/extras_service.dart';
export 'src/application/file_service.dart';
export 'src/application/folder_service.dart';
export 'src/application/remote_upload_service.dart';
export 'src/application/upload_service.dart';
export 'src/application/validation.dart';
export 'src/domain/doodstream_config.dart';
export 'src/domain/errors.dart';
export 'src/domain/models.dart';
export 'src/domain/ports.dart';
export 'src/domain/retry_policy.dart';
export 'src/doodstream_client.dart';
export 'src/infrastructure/api_key_redactor.dart';
export 'src/infrastructure/doodstream_json.dart';
export 'src/infrastructure/http_transport.dart';
export 'src/infrastructure/multipart_upload.dart';
export 'src/infrastructure/retrying_http_transport.dart';
