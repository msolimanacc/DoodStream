import 'package:doodstream_sdk/doodstream_sdk.dart';
import 'package:test/test.dart';

void main() {
  late ExtrasService extras;

  setUp(() {
    extras = ExtrasService(embedBaseUrl: 'https://dood.so/');
  });

  group('ExtrasService URL builders', () {
    test('extracts code from bare code, /e/ path, mirror URL, and protocol-relative URL', () {
      expect(extras.extractFileCode('abc123'), 'abc123');
      expect(extras.extractFileCode('/e/abc123'), 'abc123');
      expect(extras.extractFileCode('https://dood.re/e/abc123'), 'abc123');
      expect(extras.extractFileCode('http://dood.to/e/abc123'), 'abc123');
      expect(extras.extractFileCode('//dood.la/e/abc123'), 'abc123');
    });

    test('builds splash, subtitles, subtitleJson, and combined embed URLs', () {
      expect(
        extras.buildRemoteSplashUrl('https://dood.re/e/abc123', 'https://cdn.example/poster.jpg'),
        'https://dood.so/e/abc123?c_poster=${Uri.encodeQueryComponent('https://cdn.example/poster.jpg')}',
      );
      expect(
        extras.buildRemoteSubtitlesUrl('/e/abc123', const [
          SubtitleTrack(fileUrl: 'https://cdn.example/en.vtt', label: 'English'),
          SubtitleTrack(fileUrl: 'https://cdn.example/ar.vtt', label: 'Arabic'),
        ]),
        'https://dood.so/e/abc123'
        '?c1_file=${Uri.encodeQueryComponent('https://cdn.example/en.vtt')}&c1_label=English'
        '&c2_file=${Uri.encodeQueryComponent('https://cdn.example/ar.vtt')}&c2_label=Arabic',
      );
      expect(
        extras.buildRemoteSubtitleJsonUrl('abc123', 'https://cdn.example/subs.json'),
        'https://dood.so/e/abc123?subtitle_json=${Uri.encodeQueryComponent('https://cdn.example/subs.json')}',
      );
      expect(
        extras.buildEmbedUrl(
          'https://dood.re/e/abc123',
          const EmbedUrlOptions(
            posterUrl: 'https://cdn.example/p.jpg',
            subtitleJsonUrl: 'https://cdn.example/s.json',
          ),
        ),
        'https://dood.so/e/abc123'
        '?c_poster=${Uri.encodeQueryComponent('https://cdn.example/p.jpg')}'
        '&subtitle_json=${Uri.encodeQueryComponent('https://cdn.example/s.json')}',
      );
    });

    test('rejects internal whitespace, query/fragment, extra segments, and non-/e/ URLs', () {
      final invalidInputs = [
        '',
        '   ',
        'abc 123',
        'abc\t123',
        'abc\n123',
        'abc123?',
        'abc123#',
        'https://dood.re/e/abc123?foo=1',
        'https://dood.re/e/abc123#top',
        'https://dood.re/e/abc123?',
        'https://dood.re/e/abc123#',
        'https://dood.re/d/abc123',
        'https://dood.re/e/abc123/extra',
        'abc123/extra',
        '/d/abc123',
        '/e/',
        'ftp://dood.re/e/abc123',
      ];
      for (final bad in invalidInputs) {
        expect(
          () => extras.extractFileCode(bad),
          throwsA(isA<ValidationException>()),
          reason: 'Expected ValidationException for "$bad"',
        );
      }
    });

    test('path-escapes special characters in code', () {
      final url = extras.buildRemoteSplashUrl('code:1+2', 'https://cdn.example/p.jpg');
      expect(url, startsWith('https://dood.so/e/code%3A1%2B2?'));
    });

    test('rejects simultaneous subtitles and subtitleJsonUrl', () {
      expect(
        () => extras.buildEmbedUrl(
          'abc123',
          const EmbedUrlOptions(
            subtitles: [SubtitleTrack(fileUrl: 'https://cdn.example/en.vtt', label: 'EN')],
            subtitleJsonUrl: 'https://cdn.example/subs.json',
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
    });

    test('rejects empty subtitles list', () {
      expect(
        () => extras.buildRemoteSubtitlesUrl('abc123', const []),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('Config & request validation', () {
    test('rejects ? or # in baseUrl and embedBaseUrl', () {
      for (final bad in [
        'https://doodapi.co/api?',
        'https://doodapi.co/api?foo=1',
        'https://doodapi.co/api#',
        'https://doodapi.co/api#frag',
        'ftp://doodapi.co/api',
      ]) {
        expect(() => DoodStreamConfig(apiKey: 'k', baseUrl: bad), throwsA(isA<ValidationException>()));
        expect(() => DoodStreamConfig(apiKey: 'k', embedBaseUrl: bad), throwsA(isA<ValidationException>()));
      }
    });

    test('strips trailing slashes and rejects blank apiKey', () {
      final cfg = DoodStreamConfig(
        apiKey: '  mykey  ',
        baseUrl: 'https://doodapi.co/api///',
        embedBaseUrl: 'https://dood.so/',
      );
      expect(cfg.baseUrl, 'https://doodapi.co/api');
      expect(cfg.embedBaseUrl, 'https://dood.so');
      expect(() => DoodStreamConfig(apiKey: '   '), throwsA(isA<ValidationException>()));
    });

    test('validates strict Gregorian calendar dates in created filter', () {
      final valid = ['0', '60', '2024-02-29 23:59:59', '2026-01-31 00:00:00'];
      for (final v in valid) {
        expect(() => validateCreatedFilter(v), returnsNormally, reason: 'Expected valid: $v');
      }
      final invalid = [
        '2026-02-30 12:00:00',
        '2025-02-29 12:00:00',
        '2026-13-01 00:00:00',
        '2026-00-10 00:00:00',
        '2026-01-01 24:00:00',
        '2026-01-01 12:60:00',
        '2026-01-01 12:00:60',
        '-5',
        'not-a-date',
      ];
      for (final bad in invalid) {
        expect(
          () => validateCreatedFilter(bad),
          throwsA(isA<ValidationException>()),
          reason: 'Expected ValidationException for "$bad"',
        );
      }
    });
  });
}
