import 'dart:io' show HttpDate;
import 'dart:math' as math;

import 'package:dio/dio.dart';

/// Retries Phoenix reads that were rate-limited (HTTP 429).
///
/// Phoenix limits requests per network address, and many phones can share
/// one address behind a mobile carrier or a hotspot. A short wait and a
/// retry turns those into a slightly slower load instead of an error screen.
///
/// It waits as long as Phoenix asks (`Retry-After`, capped at [maxWait]) or
/// backs off 1 s, 2 s, 4 s with a little jitter. Only GET and HEAD are
/// retried: a write such as an order is never sent twice.
class PhoenixRateLimitRetry extends Interceptor {
  static const defaultMaxWait = Duration(seconds: 8);
  static const _attemptKey = 'phoenixRateLimitAttempt';

  final Dio _dio;
  final int maxRetries;
  final Duration maxWait;
  final Duration Function(int attempt) _jitter;
  final Future<void> Function(Duration wait) _sleep;

  PhoenixRateLimitRetry(
    this._dio, {
    this.maxRetries = 3,
    this.maxWait = defaultMaxWait,
    Duration Function(int attempt)? jitter,
    Future<void> Function(Duration wait)? sleep,
  }) : _jitter = jitter ?? _randomJitter,
       _sleep = sleep ?? Future<void>.delayed;

  static final _random = math.Random();

  static Duration _randomJitter(int _) =>
      Duration(milliseconds: _random.nextInt(250));

  /// Adds the retry to a Phoenix client. Call it last, after any logging.
  static void attach(Dio dio) =>
      dio.interceptors.add(PhoenixRateLimitRetry(dio));

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final attempt = (options.extra[_attemptKey] as int?) ?? 0;
    final method = options.method.toUpperCase();
    final retryable =
        err.response?.statusCode == 429 &&
        (method == 'GET' || method == 'HEAD') &&
        attempt < maxRetries;
    if (!retryable) {
      handler.next(err);
      return;
    }

    await _sleep(_waitFor(err.response!, attempt));
    options.extra[_attemptKey] = attempt + 1;
    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  Duration _waitFor(Response<dynamic> response, int attempt) {
    final asked = _retryAfter(response.headers.value('retry-after'));
    final wait = asked ?? Duration(seconds: 1 << attempt) + _jitter(attempt);
    return wait > maxWait ? maxWait : wait;
  }

  /// `Retry-After` is either whole seconds or an HTTP date.
  static Duration? _retryAfter(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds != null) return Duration(seconds: math.max(0, seconds));
    try {
      final at = HttpDate.parse(value.trim());
      final wait = at.difference(DateTime.now().toUtc());
      return wait.isNegative ? Duration.zero : wait;
    } catch (_) {
      return null;
    }
  }
}
