import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dream/core/services/phoenix/phoenix_rate_limit_retry.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers each request with the next queued (status, headers) pair and
/// counts the calls.
class _ScriptedAdapter implements HttpClientAdapter {
  final List<(int, Map<String, List<String>>)> script;
  int calls = 0;

  _ScriptedAdapter(this.script);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, headers) =
        script[calls < script.length ? calls : script.length - 1];
    calls++;
    final body = status == 429 ? '{"error":"rate_limited"}' : '[]';
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        ...headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _limited = (429, <String, List<String>>{});
const _ok = (200, <String, List<String>>{});

({Dio dio, _ScriptedAdapter adapter, List<Duration> waits}) _client(
  List<(int, Map<String, List<String>>)> script, {
  int maxRetries = 3,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://phoenix.test'));
  final adapter = _ScriptedAdapter(script);
  dio.httpClientAdapter = adapter;
  final waits = <Duration>[];
  dio.interceptors.add(
    PhoenixRateLimitRetry(
      dio,
      maxRetries: maxRetries,
      jitter: (_) => Duration.zero,
      sleep: (d) async => waits.add(d),
    ),
  );
  return (dio: dio, adapter: adapter, waits: waits);
}

void main() {
  test('a rate-limited read is retried until it succeeds', () async {
    final c = _client([_limited, _limited, _ok]);
    final res = await c.dio.get<List<dynamic>>('/exchange/markets');
    expect(res.statusCode, 200);
    expect(c.adapter.calls, 3);
    expect(c.waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);
  });

  test('Retry-After is honoured, up to the cap', () async {
    final c = _client([
      (
        429,
        {
          'retry-after': ['3'],
        },
      ),
      (
        429,
        {
          'retry-after': ['120'],
        },
      ),
      _ok,
    ]);
    await c.dio.get<List<dynamic>>('/exchange/markets');
    expect(c.waits, [
      const Duration(seconds: 3),
      PhoenixRateLimitRetry.defaultMaxWait,
    ]);
  });

  test('it gives up after the last retry and reports the 429', () async {
    final c = _client([_limited], maxRetries: 2);
    await expectLater(
      c.dio.get<List<dynamic>>('/exchange/markets'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          429,
        ),
      ),
    );
    expect(c.adapter.calls, 3);
  });

  test('a write is never sent twice', () async {
    final c = _client([_limited, _ok]);
    await expectLater(
      c.dio.post<dynamic>('/v1/ix/place-order', data: jsonEncode({})),
      throwsA(isA<DioException>()),
    );
    expect(c.adapter.calls, 1);
    expect(c.waits, isEmpty);
  });

  test('other errors are not retried', () async {
    final c = _client([(500, {}), _ok]);
    await expectLater(
      c.dio.get<List<dynamic>>('/exchange/markets'),
      throwsA(isA<DioException>()),
    );
    expect(c.adapter.calls, 1);
  });
}
