import 'dart:math';

import '../domain/errors.dart';

/// Pure-Dart utility for API-key redaction, redact-before-truncate snippets,
/// RFC 7578 multipart escaping, strict Gregorian date validation, and `Retry-After` parsing.
final class ApiKeyRedactor {
  const ApiKeyRedactor._();

  static const String redactedValue = redactedMarker;
  static const int defaultSnippetMaxLen = 300;
  static const Duration defaultMaxRetryAfter = Duration(hours: 1);

  static final RegExp _asciiNumberRegex =
      RegExp(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _imfFixdateRegex = RegExp(
    r'^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun),\s+(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+(?:GMT|UTC)$',
  );

  static const Map<String, int> _monthMap = {
    'Jan': 1,
    'Feb': 2,
    'Mar': 3,
    'Apr': 4,
    'May': 5,
    'Jun': 6,
    'Jul': 7,
    'Aug': 8,
    'Sep': 9,
    'Oct': 10,
    'Nov': 11,
    'Dec': 12,
  };

  /// Redacts exact API key occurrences and known JSON/query/bare-URL patterns.
  static String redact(String? input, [String? apiKey]) => redactApiKey(input, apiKey);

  /// Redacts sensitive key material FIRST, normalizes whitespace, then truncates to [maxLen].
  static String createSnippet(
    String? body,
    String? apiKey, {
    int maxLen = defaultSnippetMaxLen,
  }) {
    if (body == null || body.trim().isEmpty) return '';
    final limit = maxLen > 0 ? maxLen : defaultSnippetMaxLen;
    final redacted = redact(body, apiKey).trim().replaceAll(_whitespaceRegex, ' ');
    if (redacted.isEmpty) return '';
    if (redacted.length <= limit) return redacted;
    return '${redacted.substring(0, limit)}...';
  }

  /// Strips ASCII control characters (`0x00..0x1F`, `0x7F`, including CR/LF)
  /// and escapes `\` BEFORE `"` for RFC 7578 `Content-Disposition` filenames.
  static String escapeMultipartFilename(String? fileName) {
    if (fileName == null || fileName.isEmpty) return 'upload.bin';
    final cleaned = stripControlChars(fileName);
    if (cleaned.isEmpty) return 'upload.bin';
    return cleaned.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  }

  /// Strips ASCII control characters (`0x00..0x1F`, `0x7F`, including CR/LF)
  /// from MIME header values, returning [fallback] if the result is empty.
  static String sanitizeHeaderValue(String? value, String fallback) {
    if (value == null || value.isEmpty) return fallback;
    final cleaned = stripControlChars(value).trim();
    return cleaned.isEmpty ? fallback : cleaned;
  }

  /// Strips CR and LF characters from multipart form field values.
  static String stripCrLf(String? value) {
    if (value == null || value.isEmpty) return '';
    return value.replaceAll('\r', '').replaceAll('\n', '');
  }

  /// Strips all ASCII control characters (`0x00..0x1F` and `0x7F`).
  static String stripControlChars(String value) {
    final buffer = StringBuffer();
    for (final codeUnit in value.codeUnits) {
      if (codeUnit >= 0x20 && codeUnit != 0x7F) {
        buffer.writeCharCode(codeUnit);
      }
    }
    return buffer.toString();
  }

  /// Parses HTTP `Retry-After` as strict ASCII delta-seconds or IMF-fixdate (RFC 1123 GMT/UTC).
  ///
  /// - Rejects `NaN`, `Inf`/`Infinity`, `-Inf`/`-Infinity`, and non-ASCII digits (returns `null`).
  /// - Clamps negative finite values to [Duration.zero].
  /// - Clamps positive overflow or values exceeding [maxRetryAfter] to [maxRetryAfter].
  static Duration? parseRetryAfter(
    String? headerValue,
    int nowEpochMillis, {
    Duration maxRetryAfter = defaultMaxRetryAfter,
  }) {
    if (headerValue == null || headerValue.trim().isEmpty) return null;
    final trimmed = headerValue.trim();
    final cap = maxRetryAfter.isNegative ? Duration.zero : maxRetryAfter;

    if (_asciiNumberRegex.hasMatch(trimmed)) {
      final seconds = double.tryParse(trimmed);
      if (seconds == null || !seconds.isFinite) {
        return trimmed.startsWith('-') ? Duration.zero : cap;
      }
      if (seconds <= 0.0) return Duration.zero;
      final capMillis = cap.inMilliseconds.toDouble();
      final millis = seconds * 1000.0;
      if (!millis.isFinite || millis >= capMillis) return cap;
      final rounded = millis.round();
      if (rounded <= 0) return Duration.zero;
      final parsed = Duration(milliseconds: rounded);
      return parsed > cap ? cap : parsed;
    }

    final match = _imfFixdateRegex.firstMatch(trimmed);
    if (match == null) return null;
    final day = int.tryParse(match.group(1)!);
    final month = _monthMap[match.group(2)!];
    final year = int.tryParse(match.group(3)!);
    final hour = int.tryParse(match.group(4)!);
    final minute = int.tryParse(match.group(5)!);
    final second = int.tryParse(match.group(6)!);
    if (day == null || month == null || year == null || hour == null || minute == null || second == null) {
      return null;
    }
    if (!isValidCalendarDateTime(year, month, day, hour, minute, second)) {
      return null;
    }
    final targetMillis = DateTime.utc(year, month, day, hour, minute, second).millisecondsSinceEpoch;
    final deltaMillis = targetMillis - nowEpochMillis;
    if (deltaMillis <= 0) return Duration.zero;
    final delta = Duration(milliseconds: deltaMillis);
    return delta > cap ? cap : delta;
  }

  /// Strictly validates a Gregorian calendar date and 24-hour time (preventing
  /// Dart `DateTime` rollover such as Feb 30 → Mar 2).
  static bool isValidCalendarDateTime(
    int year,
    int month,
    int day,
    int hour,
    int minute,
    int second,
  ) {
    if (year < 1 || month < 1 || month > 12) return false;
    final maxDay = _daysInMonth(year, month);
    if (day < 1 || day > maxDay) return false;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 59) {
      return false;
    }
    final dt = DateTime.utc(year, month, day, hour, minute, second);
    return dt.year == year &&
        dt.month == month &&
        dt.day == day &&
        dt.hour == hour &&
        dt.minute == minute &&
        dt.second == second;
  }

  static bool _isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

  static int _daysInMonth(int year, int month) => switch (month) {
        1 || 3 || 5 || 7 || 8 || 10 || 12 => 31,
        4 || 6 || 9 || 11 => 30,
        2 => _isLeapYear(year) ? 29 : 28,
        _ => 0,
      };

  /// Generates a random boundary string safe for `multipart/form-data`.
  static String generateBoundary([Random? random]) {
    final rng = random ?? Random();
    final buffer = StringBuffer('----DoodStreamBoundary');
    for (var i = 0; i < 16; i++) {
      buffer.write(rng.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }
}
