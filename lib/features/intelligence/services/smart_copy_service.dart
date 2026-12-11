import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/logger_service.dart';
import '../data/smart_copy_fixtures.dart';
import '../models/smart_copy_models.dart';

// ─────────────────────────────────────────────────────────────────────────────
// THE FIXTURE SWITCH
//
// Smart Copy reads dream-server's /v1/intel/* endpoints. While those are being
// built, a debug or profile build can answer from local fixtures instead:
//
//   flutter run --dart-define=SMART_COPY_FIXTURES=true
//
// Release builds can never use fixtures: `kReleaseMode` makes this constant
// false, so the fixture code is not even compiled into a release APK.
// ─────────────────────────────────────────────────────────────────────────────
const bool kSmartCopyFixtures =
    !kReleaseMode && bool.fromEnvironment('SMART_COPY_FIXTURES');

// A debug or profile build can also send the intel calls alone to another
// dream-server, such as one on a dev machine reached over `adb reverse`:
//
//   --dart-define=SMART_COPY_SERVER_URL=http://127.0.0.1:3102
//
// The copy engine keeps using AppConstants.dreamServerUrl, so a test build
// never touches the user's real follows. Ignored in release builds.
const String _intelServerOverride = kReleaseMode
    ? ''
    : String.fromEnvironment('SMART_COPY_SERVER_URL');

String get smartCopyServerUrl => _intelServerOverride.isNotEmpty
    ? _intelServerOverride
    : AppConstants.dreamServerUrl;

/// Where Smart Copy data comes from.
abstract interface class SmartCopySource {
  /// True when answers are local fixtures, so the UI can say so.
  bool get isSample;

  /// Bots come back too (marked `kind: bot`) so the list can say how many it
  /// hides. [seekerOnly] asks for Seeker Genesis Token holders across the
  /// whole index, not just the top of the list.
  Future<IntelTradersResponse> fetchTraders({
    TraderSort sort = TraderSort.pnl7d,
    int limit = 100,
    bool seekerOnly = false,
  });

  Future<WalletReport> fetchWallet(String address);

  Future<MarketCheck> fetchMarket(MarketCheckQuery query);
}

final smartCopySourceProvider = Provider<SmartCopySource>((ref) {
  if (kSmartCopyFixtures) return FixtureSmartCopySource();
  return HttpSmartCopySource(logger: ref.watch(loggerServiceProvider));
});

/// A failure the UI can put into plain words.
class SmartCopyException implements Exception {
  final String message;
  final bool isNotFound;

  /// Worth asking again on its own (network or server trouble). A 4xx is not.
  final bool isRetryable;

  const SmartCopyException(
    this.message, {
    this.isNotFound = false,
    this.isRetryable = false,
  });

  @override
  String toString() => message;
}

/// Talks to dream-server (`AppConstants.dreamServerUrl`). The server holds the
/// market-data key; nothing secret ships in the app.
class HttpSmartCopySource implements SmartCopySource {
  HttpSmartCopySource({required LoggerService logger, Dio? dio})
    : _logger = logger,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: smartCopyServerUrl,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 15),
              responseType: ResponseType.json,
            ),
          );

  final LoggerService _logger;
  final Dio _dio;

  @override
  bool get isSample => false;

  @override
  Future<IntelTradersResponse> fetchTraders({
    TraderSort sort = TraderSort.pnl7d,
    int limit = 100,
    bool seekerOnly = false,
  }) async {
    final data = await _get(
      '/v1/intel/traders',
      query: {
        'sort': sort.apiValue,
        'limit': limit,
        'includeBots': 'true',
        if (seekerOnly) 'seeker': 'true',
      },
    );
    return IntelTradersResponse.fromJson(data);
  }

  @override
  Future<WalletReport> fetchWallet(String address) async {
    final data = await _get('/v1/intel/wallet/${Uri.encodeComponent(address)}');
    return WalletReport.fromJson(data);
  }

  @override
  Future<MarketCheck> fetchMarket(MarketCheckQuery q) async {
    final data = await _get(
      '/v1/intel/market/${Uri.encodeComponent(q.symbol)}',
      query: {'side': q.side, 'sizeUsd': q.sizeUsd, 'leverage': q.leverage},
    );
    return MarketCheck.fromJson(data);
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      final resp = await _dio.get<dynamic>(path, queryParameters: query);
      final data = resp.data;
      if (data is Map) return data.cast<String, dynamic>();
      throw const SmartCopyException('Unexpected reply from the server.');
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      _logger.warning('GET $path failed ($status)', tag: '[SmartCopy]');
      if (status == 404) {
        throw SmartCopyException(
          path.startsWith('/v1/intel/market')
              ? 'No data for this market yet.'
              : path.startsWith('/v1/intel/wallet')
              ? 'No record for this wallet yet.'
              : 'Nothing found.',
          isNotFound: true,
        );
      }
      if (status == 400) {
        throw SmartCopyException(
          path.startsWith('/v1/intel/wallet')
              ? 'That address isn\'t valid.'
              : 'That market isn\'t covered yet.',
        );
      }
      if (status == 429) {
        throw const SmartCopyException('Too many requests. Try again shortly.');
      }
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw const SmartCopyException(
          'No connection. Check your network.',
          isRetryable: true,
        );
      }
      throw SmartCopyException(
        'Couldn\'t reach the server.',
        isRetryable: status == null || status >= 500,
      );
    }
  }
}
