import '../domain/errors.dart';
import '../infrastructure/api_key_redactor.dart';

final RegExp _dateOnlyRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final RegExp _dateTimeRegex = RegExp(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$');
final RegExp _asciiDigitsRegex = RegExp(r'^\d+$');
final RegExp _httpUrlHostRegex = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#\s]+)(.*)$');

/// Checks whether [value] contains ASCII control characters or whitespace.
bool hasWhitespaceOrControl(String value) {
  for (final codeUnit in value.codeUnits) {
    if (codeUnit <= 0x20 || codeUnit == 0x7F) return true;
  }
  return value.contains(RegExp(r'\s'));
}

/// Requires a non-empty, non-whitespace string and returns its trimmed value.
String requireNonEmpty(String? value, String field) {
  if (value == null || value.trim().isEmpty) {
    throw ValidationException(field, '$field is required and cannot be empty or whitespace.');
  }
  return value.trim();
}

/// Requires [value] (when provided) to be `>= 1`.
int? requirePositive(int? value, String field) {
  if (value != null && value < 1) {
    throw ValidationException(field, '$field must be >= 1.');
  }
  return value;
}

/// Requires [value] (when provided) to be within `[min, max]`.
int? requireRange(int? value, int min, int max, String field) {
  if (value != null && (value < min || value > max)) {
    throw ValidationException(field, '$field must be between $min and $max.');
  }
  return value;
}

/// Joins a non-empty list of non-empty IDs/codes with `,`.
String requireNonEmptyJoined(List<String> values, String field) {
  if (values.isEmpty) {
    throw ValidationException(field, '$field must contain at least one value.');
  }
  return values.map((v) => requireNonEmpty(v, field)).join(',');
}

/// Validates an absolute `http://` or `https://` URL without whitespace or control chars.
String validateHttpUrl(
  String? value,
  String field, {
  bool rejectQuery = false,
  bool rejectFragment = false,
}) {
  final trimmed = requireNonEmpty(value, field);
  if (hasWhitespaceOrControl(trimmed)) {
    throw ValidationException(
      field,
      '$field must be a valid HTTP/HTTPS URL without whitespace or control characters.',
    );
  }
  if (rejectQuery && trimmed.contains('?')) {
    throw ValidationException(field, '$field must not include a query string.');
  }
  if (rejectFragment && trimmed.contains('#')) {
    throw ValidationException(field, '$field must not include a fragment.');
  }
  final match = _httpUrlHostRegex.firstMatch(trimmed);
  if (match == null) {
    throw ValidationException(field, '$field must be a valid http:// or https:// URL.');
  }
  final scheme = match.group(1)!.toLowerCase();
  final authority = match.group(2)!;
  if (scheme != 'http' && scheme != 'https') {
    throw ValidationException(field, '$field must use the http or https scheme.');
  }
  if (authority.isEmpty || authority.startsWith(':') || authority.endsWith(':')) {
    throw ValidationException(field, '$field must include a valid host.');
  }
  return trimmed;
}

/// Validates an HTTP/HTTPS base URL, rejecting `?` and `#`, and strips trailing slashes.
String normalizeHttpBaseUrl(String? value, String field) {
  final valid = validateHttpUrl(
    value,
    field,
    rejectQuery: true,
    rejectFragment: true,
  );
  var end = valid.length;
  while (end > 0 && valid[end - 1] == '/') {
    end--;
  }
  return valid.substring(0, end);
}

/// Validates a strict Gregorian `YYYY-MM-DD` date string.
String? validateDateOnly(String? value, String field) {
  if (value == null) return null;
  final trimmed = requireNonEmpty(value, field);
  final match = _dateOnlyRegex.firstMatch(trimmed);
  if (match == null) {
    throw ValidationException(field, '$field must match YYYY-MM-DD.');
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (!ApiKeyRedactor.isValidCalendarDateTime(year, month, day, 0, 0, 0)) {
    throw ValidationException(field, '$field is not a valid calendar date: $trimmed');
  }
  return trimmed;
}

/// Validates the `created` filter on `GET /file/list` as either a non-negative
/// integer (minutes ago) or a strict Gregorian `"YYYY-MM-DD HH:MM:SS"` timestamp.
String? validateCreatedFilter(String? value, {String field = 'created'}) {
  if (value == null) return null;
  final trimmed = requireNonEmpty(value, field);
  if (_asciiDigitsRegex.hasMatch(trimmed)) {
    return trimmed;
  }
  final match = _dateTimeRegex.firstMatch(trimmed);
  if (match == null) {
    throw ValidationException(
      field,
      '$field must be a non-negative integer (minutes ago) or strict YYYY-MM-DD HH:MM:SS timestamp.',
    );
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  final second = int.parse(match.group(6)!);
  if (!ApiKeyRedactor.isValidCalendarDateTime(year, month, day, hour, minute, second)) {
    throw ValidationException(field, '$field is not a valid calendar date/time: $trimmed');
  }
  return trimmed;
}
