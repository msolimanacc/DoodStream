import '../domain/doodstream_config.dart';
import '../domain/errors.dart';
import '../domain/models.dart';
import 'validation.dart';

/// Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
final class ExtrasService {
  ExtrasService({String embedBaseUrl = DoodStreamConfig.defaultEmbedBaseUrl})
      : embedBaseUrl = normalizeHttpBaseUrl(embedBaseUrl, 'embedBaseUrl');

  final String embedBaseUrl;

  static final RegExp _absoluteUrlRegex = RegExp(r'^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]+)(.*)$');

  /// Extracts and validates the bare file code from a code, `/e/{code}` path, or mirror embed URL.
  ///
  /// Checks internal whitespace BEFORE URI parsing, rejects `?query` and `#fragment`
  /// (even empty trailing `?` or `#`), rejects extra path segments, and rejects non-`/e/` URLs.
  String extractFileCode(String fileCodeOrEmbedPath) {
    final raw = requireNonEmpty(fileCodeOrEmbedPath, 'fileCodeOrEmbedPath');

    // Check internal whitespace and control chars BEFORE URI parsing.
    if (hasWhitespaceOrControl(raw)) {
      throw ValidationException(
        'fileCodeOrEmbedPath',
        'fileCodeOrEmbedPath must not contain whitespace or control characters.',
      );
    }

    // Reject any query or fragment (even empty trailing '?' or '#').
    if (raw.contains('?') || raw.contains('#')) {
      throw ValidationException(
        'fileCodeOrEmbedPath',
        'Embed URL or path must not include a query string or fragment.',
      );
    }

    final lower = raw.toLowerCase();
    final String code;
    if (lower.startsWith('http://') || lower.startsWith('https://') || raw.startsWith('//')) {
      final toParse = raw.startsWith('//') ? 'https:$raw' : raw;
      final match = _absoluteUrlRegex.firstMatch(toParse);
      if (match == null) {
        throw ValidationException('fileCodeOrEmbedPath', 'Invalid embed URL.');
      }
      final scheme = match.group(1)!.toLowerCase();
      final authority = match.group(2)!;
      final path = match.group(3)!;
      if ((scheme != 'http' && scheme != 'https') ||
          authority.isEmpty ||
          authority.startsWith(':') ||
          authority.endsWith(':')) {
        throw ValidationException('fileCodeOrEmbedPath', 'Invalid embed URL.');
      }
      if (!path.startsWith('/e/')) {
        throw ValidationException('fileCodeOrEmbedPath', 'Embed URL path must start with /e/.');
      }
      code = path.substring(3);
    } else if (raw.contains('://')) {
      throw ValidationException(
        'fileCodeOrEmbedPath',
        'Embed URL must use the http or https scheme.',
      );
    } else if (raw.startsWith('/e/')) {
      code = raw.substring(3);
    } else if (raw.startsWith('/')) {
      throw ValidationException(
        'fileCodeOrEmbedPath',
        'Relative embed path must start with /e/.',
      );
    } else {
      code = raw;
    }

    if (code.isEmpty || code.contains('/')) {
      throw ValidationException(
        'fileCodeOrEmbedPath',
        'Could not extract a valid file code without extra path segments.',
      );
    }
    return code;
  }

  /// Builds `{embedBaseUrl}/e/{code}?c_poster={encoded}`.
  String buildRemoteSplashUrl(String fileCodeOrEmbedPath, String posterUrl) {
    final code = extractFileCode(fileCodeOrEmbedPath);
    final cleanPoster = validateHttpUrl(posterUrl, 'posterUrl');
    return '$embedBaseUrl/e/${percentEncodeComponent(code)}'
        '?c_poster=${percentEncodeComponent(cleanPoster)}';
  }

  /// Builds `{embedBaseUrl}/e/{code}?c1_file={encoded}&c1_label={encoded}&c2_file=...`.
  String buildRemoteSubtitlesUrl(
    String fileCodeOrEmbedPath,
    List<SubtitleTrack> subtitles,
  ) {
    final code = extractFileCode(fileCodeOrEmbedPath);
    if (subtitles.isEmpty) {
      throw ValidationException('subtitles', 'At least one subtitle track is required.');
    }
    final params = _buildSubtitleParams(subtitles);
    return '$embedBaseUrl/e/${percentEncodeComponent(code)}?${params.join('&')}';
  }

  /// Builds `{embedBaseUrl}/e/{code}?subtitle_json={encoded}`.
  String buildRemoteSubtitleJsonUrl(String fileCodeOrEmbedPath, String subtitleJsonUrl) {
    final code = extractFileCode(fileCodeOrEmbedPath);
    final cleanJson = validateHttpUrl(subtitleJsonUrl, 'subtitleJsonUrl');
    return '$embedBaseUrl/e/${percentEncodeComponent(code)}'
        '?subtitle_json=${percentEncodeComponent(cleanJson)}';
  }

  /// Composes an embed URL combining optional `posterUrl` with either
  /// `subtitles` OR `subtitleJsonUrl` (mutually exclusive).
  String buildEmbedUrl(String fileCodeOrEmbedPath, EmbedUrlOptions options) {
    final code = extractFileCode(fileCodeOrEmbedPath);
    final subs = options.subtitles;
    final jsonUrl = options.subtitleJsonUrl;
    final hasSubs = subs != null && subs.isNotEmpty;
    final hasJson = jsonUrl != null && jsonUrl.trim().isNotEmpty;
    if (hasSubs && hasJson) {
      throw ValidationException(
        'options',
        'subtitles and subtitleJsonUrl cannot both be specified at the same time.',
      );
    }

    final params = <String>[];
    final poster = options.posterUrl;
    if (poster != null && poster.trim().isNotEmpty) {
      final cleanPoster = validateHttpUrl(poster, 'posterUrl');
      params.add('c_poster=${percentEncodeComponent(cleanPoster)}');
    }
    if (hasSubs) {
      params.addAll(_buildSubtitleParams(subs));
    } else if (hasJson) {
      final cleanJson = validateHttpUrl(jsonUrl, 'subtitleJsonUrl');
      params.add('subtitle_json=${percentEncodeComponent(cleanJson)}');
    }

    final base = '$embedBaseUrl/e/${percentEncodeComponent(code)}';
    return params.isEmpty ? base : '$base?${params.join('&')}';
  }

  List<String> _buildSubtitleParams(List<SubtitleTrack> subtitles) {
    final params = <String>[];
    for (var i = 0; i < subtitles.length; i++) {
      final idx = i + 1;
      final track = subtitles[i];
      final cleanUrl = validateHttpUrl(track.fileUrl, 'subtitles[$i].fileUrl');
      final cleanLabel = requireNonEmpty(track.label, 'subtitles[$i].label');
      params
        ..add('c${idx}_file=${percentEncodeComponent(cleanUrl)}')
        ..add('c${idx}_label=${percentEncodeComponent(cleanLabel)}');
    }
    return params;
  }

  @override
  String toString() => 'ExtrasService(embedBaseUrl: $embedBaseUrl)';
}
