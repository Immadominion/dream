import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dream/core/services/logger_service.dart';
import 'package:dream/core/services/phoenix/phoenix_market_service.dart';
import 'package:dream/core/services/phoenix/phoenix_websocket_service.dart';
import 'package:dream/features/markets/data/markets_cache.dart';
import 'package:dream/features/markets/providers/markets_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _market(String symbol) => {
  'symbol': symbol,
  'marketStatus': 'active',
  'leverageTiers': [
    {'maxLeverage': 20},
  ],
  'takerFee': 0.035,
  'makerFee': 0.005,
};

DioException _rateLimited() {
  final options = RequestOptions(path: '/exchange/markets');
  return DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: 429),
    type: DioExceptionType.badResponse,
  );
}

class _FakeMarketService extends PhoenixMarketService {
  final List<FutureOr<List<dynamic>> Function()> answers;
  int calls = 0;

  _FakeMarketService(this.answers) : super(logger: LoggerService());

  @override
  Future<List<dynamic>> fetchMarketsJson() async {
    final answer = answers[calls < answers.length ? calls : answers.length - 1];
    calls++;
    return answer();
  }
}

class _FakeWebSocket extends PhoenixWebSocketService {
  final subscribed = <String>[];
  int connects = 0;

  _FakeWebSocket() : super(logger: LoggerService());

  @override
  Future<void> connect() async => connects++;

  @override
  void subscribeMarket(String symbol) => subscribed.add(symbol);
}

class _MemoryCache implements MarketsCache {
  List<dynamic>? saved;
  _MemoryCache([this.saved]);

  @override
  List<dynamic>? read() => saved;

  @override
  Future<void> write(List<dynamic> json) async => saved = json;
}

({ProviderContainer container, _FakeMarketService service, _FakeWebSocket ws})
_setUp(List<FutureOr<List<dynamic>> Function()> answers, _MemoryCache cache) {
  final service = _FakeMarketService(answers);
  final ws = _FakeWebSocket();
  final container = ProviderContainer(
    overrides: [
      phoenixMarketServiceProvider.overrideWithValue(service),
      phoenixWebSocketServiceProvider.overrideWithValue(ws),
      marketsCacheProvider.overrideWithValue(cache),
    ],
  );
  addTearDown(container.dispose);
  container.listen(marketsProvider, (_, _) {});
  return (container: container, service: service, ws: ws);
}

/// Lets the notifier's start-up microtask and fetch finish.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test(
    'the saved list shows at once, then the fresh list replaces it',
    () async {
      final fresh = Completer<List<dynamic>>();
      final cache = _MemoryCache([_market('BTC'), _market('ETH')]);
      final t = _setUp([() => fresh.future], cache);
      await _settle();

      var state = t.container.read(marketsProvider);
      expect(state.markets.map((m) => m.symbol), ['BTC-PERP', 'ETH-PERP']);
      expect(state.isLoading, isFalse);
      expect(state.error, isNull);

      fresh.complete([_market('BTC'), _market('ETH'), _market('SOL')]);
      await _settle();
      state = t.container.read(marketsProvider);
      expect(state.markets.map((m) => m.symbol), [
        'BTC-PERP',
        'ETH-PERP',
        'SOL-PERP',
      ]);
      expect(cache.saved, hasLength(3));
      // Each market is subscribed once, not again after the fresh list.
      expect(t.ws.subscribed, ['BTC-PERP', 'ETH-PERP', 'SOL-PERP']);
      expect(t.ws.connects, 1);
    },
  );

  test('a failed load keeps the saved list and shows no error', () async {
    final cache = _MemoryCache([_market('BTC')]);
    final t = _setUp([() => throw _rateLimited()], cache);
    await _settle();

    final state = t.container.read(marketsProvider);
    expect(state.markets.map((m) => m.symbol), ['BTC-PERP']);
    expect(state.error, isNull);
    expect(state.isLoading, isFalse);
  });

  test('with nothing saved, a failed load shows the error', () async {
    final t = _setUp([() => throw _rateLimited()], _MemoryCache());
    await _settle();

    final state = t.container.read(marketsProvider);
    expect(state.markets, isEmpty);
    expect(state.error, isNotNull);
  });

  test('a successful first load is saved for the next start', () async {
    final cache = _MemoryCache();
    _setUp([
      () => [_market('SOL')],
    ], cache);
    await _settle();
    expect(cache.saved, [_market('SOL')]);
  });

  test('an unreadable saved list is ignored', () async {
    final cache = _MemoryCache([
      {'symbol': 42},
    ]);
    final t = _setUp([
      () => [_market('SOL')],
    ], cache);
    await _settle();
    expect(t.container.read(marketsProvider).markets.map((m) => m.symbol), [
      'SOL-PERP',
    ]);
  });
}
