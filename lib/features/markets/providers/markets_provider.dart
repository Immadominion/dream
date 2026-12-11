import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/phoenix/phoenix_models.dart';
import '../../../core/services/phoenix/phoenix_market_service.dart';
import '../../../core/services/phoenix/phoenix_websocket_service.dart';
import '../data/markets_cache.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class MarketsState {
  final List<PhoenixMarket> markets;
  final Map<String, double> mids; // symbol → live mark price
  final Map<String, PhoenixMarketSnapshot> snapshots;
  final bool isLoading;
  final String? error;

  const MarketsState({
    this.markets = const [],
    this.mids = const {},
    this.snapshots = const {},
    this.isLoading = false,
    this.error,
  });

  MarketsState copyWith({
    List<PhoenixMarket>? markets,
    Map<String, double>? mids,
    Map<String, PhoenixMarketSnapshot>? snapshots,
    bool? isLoading,
    String? error,
  }) => MarketsState(
    markets: markets ?? this.markets,
    mids: mids ?? this.mids,
    snapshots: snapshots ?? this.snapshots,
    isLoading: isLoading ?? this.isLoading,
    error: error,
  );

  /// Return the best available price for [symbol]: WS snapshot → allMids → 0
  double priceFor(String symbol) {
    if (snapshots.containsKey(symbol)) return snapshots[symbol]!.markPrice;
    return mids[symbol] ?? 0;
  }

  /// Return 24h change % for [symbol] from last WS snapshot
  double changeFor(String symbol) => snapshots[symbol]?.change24hPercent ?? 0;

  /// Return funding rate for [symbol] from last WS snapshot
  double fundingFor(String symbol) => snapshots[symbol]?.fundingRate ?? 0;
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class MarketsNotifier extends Notifier<MarketsState> {
  StreamSubscription<AllMidsMessage>? _midsSub;
  StreamSubscription<MarketSnapshotMessage>? _snapshotSub;
  bool _wsStarted = false;
  final _subscribedSymbols = <String>{};
  Timer? _quietRetry;
  int _quietRetries = 0;

  /// After a failed load with a list already on screen, try again quietly.
  static const _quietRetryDelays = [
    Duration(seconds: 30),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  @override
  MarketsState build() {
    ref.onDispose(_dispose);
    // Kick off initialization once the ref is valid
    Future.microtask(_init);
    return const MarketsState(isLoading: true);
  }

  Future<void> _init() async {
    // Show the last list at once; live prices fill in over the WebSocket
    // while the fresh list loads.
    final saved = _readSaved();
    if (saved.isNotEmpty) {
      state = state.copyWith(markets: saved, isLoading: false);
      _ensureWebSocketStarted();
      _subscribeMarketChannels();
    }
    await _fetchMarkets();
  }

  List<PhoenixMarket> _readSaved() {
    final json = ref.read(marketsCacheProvider).read();
    if (json == null) return const [];
    try {
      return PhoenixMarketService.parseMarkets(json);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _fetchMarkets() async {
    try {
      final json = await ref
          .read(phoenixMarketServiceProvider)
          .fetchMarketsJson();
      final markets = PhoenixMarketService.parseMarkets(json);
      if (!ref.mounted) return;
      _quietRetry?.cancel();
      _quietRetries = 0;
      state = state.copyWith(markets: markets, isLoading: false);
      unawaited(ref.read(marketsCacheProvider).write(json));
      _ensureWebSocketStarted();
      _subscribeMarketChannels();
    } catch (e) {
      if (!ref.mounted) return;
      if (state.markets.isNotEmpty) {
        // Keep the list on screen and try again later, without an error.
        state = state.copyWith(isLoading: false);
        _scheduleQuietRetry();
        return;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load markets: $e',
      );
    }
  }

  void _scheduleQuietRetry() {
    if (_quietRetries >= _quietRetryDelays.length) return;
    _quietRetry?.cancel();
    _quietRetry = Timer(_quietRetryDelays[_quietRetries++], _fetchMarkets);
  }

  void _ensureWebSocketStarted() {
    if (_wsStarted || state.markets.isEmpty) return;
    _wsStarted = true;

    final ws = ref.read(phoenixWebSocketServiceProvider);

    // All-mids stream → update live prices (only when values actually changed)
    _midsSub = ws.allMidsStream.listen((msg) {
      var hasChange = false;
      for (final entry in msg.mids.entries) {
        if (state.mids[entry.key] != entry.value) {
          hasChange = true;
          break;
        }
      }
      if (!hasChange) return;
      final updated = Map<String, double>.from(state.mids)..addAll(msg.mids);
      state = state.copyWith(mids: updated);
    });

    // Per-market snapshots → richer data (OI, funding, 24h change)
    // Skip update if this exact snapshot is already stored (same object identity)
    _snapshotSub = ws.marketStream.listen((msg) {
      final snap = msg.snapshot;
      if (snap.symbol.isEmpty) return;
      final existing = state.snapshots[snap.symbol];
      if (existing != null &&
          existing.fundingRate == snap.fundingRate &&
          existing.change24hPercent == snap.change24hPercent &&
          existing.volume24hUsd == snap.volume24hUsd) {
        return;
      }
      final updated = Map<String, PhoenixMarketSnapshot>.from(state.snapshots)
        ..[snap.symbol] = snap;
      state = state.copyWith(snapshots: updated);
    });

    // Connect and subscribe to allMids (done inside service on connect)
    ws.connect();
  }

  void _subscribeMarketChannels() {
    if (!_wsStarted) return;
    final ws = ref.read(phoenixWebSocketServiceProvider);

    // Subscribe to each market's detailed channel, once per market.
    for (final m in state.markets) {
      if (_subscribedSymbols.add(m.symbol)) ws.subscribeMarket(m.symbol);
    }
  }

  Future<void> refresh() async {
    state = state.copyWith(isLoading: true, error: null);
    await _fetchMarkets();
  }

  void _dispose() {
    _midsSub?.cancel();
    _snapshotSub?.cancel();
    _quietRetry?.cancel();
    _wsStarted = false;
    _subscribedSymbols.clear();
  }
}

final marketsProvider = NotifierProvider<MarketsNotifier, MarketsState>(
  MarketsNotifier.new,
);
