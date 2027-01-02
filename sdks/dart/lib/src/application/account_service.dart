import '../domain/errors.dart';
import '../domain/models.dart';
import '../domain/ports.dart';
import '../infrastructure/doodstream_json.dart';
import 'validation.dart';

/// Account profile, earnings stats, and DMCA report operations (3 HTTP GETs).
final class AccountService {
  AccountService({
    required HttpTransport transport,
    required String apiKey,
    required Duration maxRetryAfter,
  })  : _transport = transport,
        _apiKey = apiKey,
        _maxRetryAfter = maxRetryAfter;

  final HttpTransport _transport;
  final String _apiKey;
  final Duration _maxRetryAfter;

  /// `GET /account/info` (idempotent read).
  Future<AccountInfo> getInfo() async {
    final response = await _transport.get('/account/info', const {}, isIdempotent: true);
    return DoodStreamJson.parseAccountInfo(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /account/stats` (idempotent read).
  Future<List<AccountStat>> getStats({
    int? last,
    String? fromDate,
    String? toDate,
  }) async {
    final validLast = requirePositive(last, 'last');
    final validFrom = validateDateOnly(fromDate, 'fromDate');
    final validTo = validateDateOnly(toDate, 'toDate');
    final response = await _transport.get(
      '/account/stats',
      {
        'last': validLast?.toString(),
        'from_date': validFrom,
        'to_date': validTo,
      },
      isIdempotent: true,
    );
    return DoodStreamJson.parseAccountStats(response, _apiKey, _maxRetryAfter);
  }

  /// `GET /dmca/list` (idempotent read).
  Future<List<DmcaItem>> getDmcaList({
    int? perPage,
    int? page,
  }) async {
    final validPerPage = requirePositive(perPage, 'perPage');
    final validPage = requirePositive(page, 'page');
    final response = await _transport.get(
      '/dmca/list',
      {
        'per_page': validPerPage?.toString(),
        'page': validPage?.toString(),
      },
      isIdempotent: true,
    );
    return DoodStreamJson.parseDmcaList(response, _apiKey, _maxRetryAfter);
  }

  @override
  String toString() => 'AccountService(apiKey: $redactedMarker)';
}
