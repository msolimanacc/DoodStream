import 'dart:convert';

/// Marker used in place of sensitive API keys in logs, exceptions, and `toString()`.
const String redactedMarker = '[REDACTED]';

/// Percent-encodes a UTF-8 string according to RFC 3986 unreserved characters.
String percentEncodeComponent(String value) {
  final bytes = utf8.encode(value);
  final buffer = StringBuffer();
  const hex = '0123456789ABCDEF';
  for (final byte in bytes) {
    final isUnreserved = (byte >= 0x41 && byte <= 0x5A) || // A-Z
        (byte >= 0x61 && byte <= 0x7A) || // a-z
        (byte >= 0x30 && byte <= 0x39) || // 0-9
        byte == 0x2D || // -
        byte == 0x2E || // .
        byte == 0x5F || // _
        byte == 0x7E; // ~
    if (isUnreserved) {
      buffer.writeCharCode(byte);
    } else {
      buffer
        ..write('%')
        ..write(hex[(byte >> 4) & 0x0F])
        ..write(hex[byte & 0x0F]);
    }
  }
  return buffer.toString();
}

final RegExp _jsonKeyRegex = RegExp(
  r'("(?:api_key|key)"\s*:\s*")((?:\\.|[^"\\])*)(")',
  caseSensitive: false,
);
final RegExp _formKeyRegex = RegExp(
  r'((?:^|[\s,;&?])(?:api_key|key)=)([^&\s"' '#,;]*)' '',
  caseSensitive: false,
);
final RegExp _bareKeyRegex = RegExp(r'''(\?)([^=&\s"'#]+)([&\s"'#]|$)''');

/// Redacts exact API key occurrences (raw and percent-encoded) plus known
/// JSON `"api_key"`/`"key"`, query/form `api_key=`/`key=`, and bare `?{api_key}` patterns.
String redactApiKey(String? input, [String? apiKey]) {
  if (input == null || input.isEmpty) return '';
  var out = input;
  if (apiKey != null && apiKey.isNotEmpty) {
    out = out.replaceAll(apiKey, redactedMarker);
    final encoded = percentEncodeComponent(apiKey);
    if (encoded != apiKey) {
      out = out.replaceAll(encoded, redactedMarker);
    }
  }
  out = out.replaceAllMapped(
    _jsonKeyRegex,
    (m) => '${m.group(1)}$redactedMarker${m.group(3)}',
  );
  out = out.replaceAllMapped(
    _formKeyRegex,
    (m) => '${m.group(1)}$redactedMarker',
  );
  out = out.replaceAllMapped(
    _bareKeyRegex,
    (m) => '${m.group(1)}$redactedMarker${m.group(3)}',
  );
  return out;
}

/// Base exception for all DoodStream SDK errors.
///
/// Messages are always redacted, and raw underlying transport exceptions are
/// never attached as a cause to avoid leaking `?key=` query strings.
class DoodStreamException implements Exception {
  DoodStreamException(String message, {String? apiKey})
      : message = redactApiKey(message, apiKey);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// HTTP or API-level error returned by DoodStream.
class ApiException extends DoodStreamException {
  ApiException(
    super.message, {
    required this.statusCode,
    String apiMessage = '',
    this.serverTime,
    String responseSnippet = '',
    super.apiKey,
  })  : apiMessage = redactApiKey(apiMessage, apiKey),
        responseSnippet = redactApiKey(responseSnippet, apiKey);

  final int statusCode;
  final String apiMessage;
  final String? serverTime;
  final String responseSnippet;
}

/// Raised when API credentials are missing, invalid, or rejected (`401`/`403`
/// or canonical 2xx auth failure phrases).
class AuthenticationException extends ApiException {
  AuthenticationException(
    super.message, {
    super.statusCode = 403,
    super.apiMessage = '',
    super.serverTime,
    super.responseSnippet = '',
    super.apiKey,
  });
}

/// Raised when a requested resource is not found (`404`).
class NotFoundException extends ApiException {
  NotFoundException(
    super.message, {
    super.statusCode = 404,
    super.apiMessage = '',
    super.serverTime,
    super.responseSnippet = '',
    super.apiKey,
  });
}

/// Raised when rate limiting (`429` HTTP or envelope) persists after retries.
class RateLimitException extends ApiException {
  RateLimitException(
    super.message, {
    super.statusCode = 429,
    super.apiMessage = '',
    super.serverTime,
    super.responseSnippet = '',
    this.retryAfter,
    super.apiKey,
  });

  final Duration? retryAfter;
}

/// Raised on network, transport, or timeout failures (no raw cause attached).
class NetworkException extends DoodStreamException {
  NetworkException(
    super.message, {
    this.isTimeout = false,
    super.apiKey,
  });

  final bool isTimeout;
}

/// Raised on invalid SDK configuration or request parameters before any HTTP call.
class ValidationException extends DoodStreamException {
  ValidationException(
    this.field,
    super.message, {
    super.apiKey,
  });

  final String field;
}
