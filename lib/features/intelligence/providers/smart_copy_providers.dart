import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../navigation/providers/bottom_nav_providers.dart';

import '../models/intelligence_models.dart';
import '../models/smart_copy_models.dart';
import '../services/leader_discovery_service.dart';
import '../services/smart_copy_service.dart';

/// Data older than this is fetched again, quietly, the next time it is shown:
/// when its screen opens, when the Copy tab is picked, or when the app comes
/// back to the front. The old numbers stay on screen while it loads.
/// (The server rebuilds the trader index every 5 minutes.)
const Duration kTradersStaleAfter = Duration(minutes: 1);
const Duration kWalletStaleAfter = Duration(minutes: 2);
const Duration kMarketStaleAfter = Duration(minutes: 2);

/// The bottom-nav index of the Copy tab.
const int _kCopyTabIndex = 4;

bool isStale(DateTime? updatedAt, Duration maxAge, {DateTime? now}) {
  if (updatedAt == null) return false;
  final n = (now ?? DateTime.now()).toUtc();
  return n.difference(updatedAt.toUtc()) > maxAge;
}

// ── Discover ─────────────────────────────────────────────────────────────────

class DiscoverState {
  final TraderSort sort;
  final bool showBots;

  /// Only traders whose wallet holds a Seeker Genesis Token.
  final bool seekerOnly;
  final IntelTradersResponse? data;
  final bool isLoading;

  /// Set when the latest load failed. If [data] is also set, the screen keeps
  /// showing it and says the refresh failed (the stale state).
  final String? error;

  const DiscoverState({
    this.sort = TraderSort.pnl7d,
    this.showBots = false,
    this.seekerOnly = false,
    this.data,
    this.isLoading = false,
    this.error,
  });

  List<IntelTrader> get all => data?.traders ?? const [];
  int get botCount => all.where((t) => t.isBot).length;
  int get seekerCount =>
      all.where((t) => t.seeker && (showBots || !t.isBot)).length;

  /// The rows to show: bots filtered unless asked for, in sort order.
  List<IntelTrader> get visible => sortTraders(
    all
        .where((t) => showBots || !t.isBot)
        .where((t) => !seekerOnly || t.seeker)
        .toList(),
    sort,
  );

  DiscoverState copyWith({
    TraderSort? sort,
    bool? showBots,
    bool? seekerOnly,
    IntelTradersResponse? data,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) => DiscoverState(
    sort: sort ?? this.sort,
    showBots: showBots ?? this.showBots,
    seekerOnly: seekerOnly ?? this.seekerOnly,
    data: data ?? this.data,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Highest first; rows without the metric go last, in their original order.
List<IntelTrader> sortTraders(List<IntelTrader> traders, TraderSort sort) {
  final indexed = traders.asMap().entries.toList();
  indexed.sort((a, b) {
    final av = a.value.metric(sort);
    final bv = b.value.metric(sort);
    if (av == null && bv == null) return a.key.compareTo(b.key);
    if (av == null) return 1;
    if (bv == null) return -1;
    final cmp = bv.compareTo(av);
    return cmp != 0 ? cmp : a.key.compareTo(b.key);
  });
  return indexed.map((e) => e.value).toList(growable: false);
}

/// Marks rows whose wallet is a registered broadcaster, and takes the
/// broadcaster's display name where the index has none. The server already
/// tags broadcasters (`source`); this keeps the badge right if the registry
/// is ahead of the index.
List<IntelTrader> applyBroadcasterRegistry(
  List<IntelTrader> traders,
  List<LeaderProfile> registry,
) {
  if (registry.isEmpty) return traders;
  final byAddress = {for (final b in registry) b.address: b};
  return traders
      .map((t) {
        final b = byAddress[t.address];
        if (b == null) return t;
        return t.copyWith(
          source: TraderSource.broadcaster,
          label: t.label ?? b.label,
        );
      })
      .toList(growable: false);
}

final discoverProvider = NotifierProvider<DiscoverNotifier, DiscoverState>(
  DiscoverNotifier.new,
);

class DiscoverNotifier extends Notifier<DiscoverState> {
  int _generation = 0;
  DateTime? _fetchedAt;

  @override
  DiscoverState build() {
    final lifecycle = AppLifecycleListener(onResume: refreshIfStale);
    ref.onDispose(lifecycle.dispose);
    ref.listen<int>(bottomNavIndexProvider, (prev, next) {
      if (next == _kCopyTabIndex && prev != next) refreshIfStale();
    });
    Future.microtask(load);
    return const DiscoverState(isLoading: true);
  }

  /// Fetches again, without a spinner, if what is shown is older than
  /// [kTradersStaleAfter]. Safe to call as often as screens like.
  void refreshIfStale() {
    if (state.isLoading) return;
    final at = _fetchedAt;
    if (at != null && !isStale(at, kTradersStaleAfter)) return;
    load(silent: true);
  }

  /// [silent] keeps what is on screen while it loads and, if it fails, keeps
  /// it without an error (the next open or resume tries again). A pull or a
  /// sort change is not silent, so a failure there is said.
  Future<void> load({bool silent = false}) async {
    final generation = ++_generation;
    final sort = state.sort;
    final seekerOnly = state.seekerOnly;
    if (!silent || state.data == null) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final source = ref.read(smartCopySourceProvider);
    try {
      final result = await source.fetchTraders(
        sort: sort,
        seekerOnly: seekerOnly,
      );
      var traders = result.traders;
      if (!source.isSample) {
        traders = applyBroadcasterRegistry(traders, await _registry());
      }
      if (generation != _generation) return;
      _fetchedAt = DateTime.now().toUtc();
      state = state.copyWith(
        data: IntelTradersResponse(
          traders: traders,
          updatedAt: result.updatedAt,
          attribution: result.attribution,
        ),
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      if (generation != _generation) return;
      if (silent && state.data != null) {
        state = state.copyWith(isLoading: false);
        return;
      }
      state = state.copyWith(isLoading: false, error: _message(e));
    }
  }

  Future<List<LeaderProfile>> _registry() async {
    try {
      return await ref
          .read(leaderDiscoveryServiceProvider)
          .loadBroadcasterRegistry();
    } catch (_) {
      return const [];
    }
  }

  void setSort(TraderSort sort) {
    if (sort == state.sort) return;
    state = state.copyWith(sort: sort);
    load();
  }

  void setShowBots(bool show) => state = state.copyWith(showBots: show);

  /// Filters at once from what is loaded, then asks the server for every
  /// Seeker owner it knows (they can sit below the top of the list).
  void setSeekerOnly(bool only) {
    if (only == state.seekerOnly) return;
    state = state.copyWith(seekerOnly: only);
    load();
  }
}

// ── Report card ──────────────────────────────────────────────────────────────

/// Network or server trouble is asked again twice (1 s, then 3 s); a wallet
/// that isn't found or a bad request is shown at once, never retried.
Duration? smartCopyRetry(int retryCount, Object error) {
  if (error is! SmartCopyException || !error.isRetryable) return null;
  return switch (retryCount) {
    0 => const Duration(seconds: 1),
    1 => const Duration(seconds: 3),
    _ => null,
  };
}

final walletReportProvider = FutureProvider.autoDispose
    .family<WalletReport, String>((ref, address) {
      _refetchOnResumeWhenStale(ref, kWalletStaleAfter);
      return ref.read(smartCopySourceProvider).fetchWallet(address);
    }, retry: smartCopyRetry);

// ── Before you copy ──────────────────────────────────────────────────────────

final marketCheckProvider = FutureProvider.autoDispose
    .family<MarketCheck, MarketCheckQuery>((ref, query) {
      _refetchOnResumeWhenStale(ref, kMarketStaleAfter);
      return ref.read(smartCopySourceProvider).fetchMarket(query);
    }, retry: smartCopyRetry);

/// While a report is on screen, coming back to the app after [maxAge] fetches
/// it again. Riverpod keeps the old value on screen while the new one loads.
void _refetchOnResumeWhenStale(Ref ref, Duration maxAge) {
  final fetchedAt = DateTime.now().toUtc();
  final lifecycle = AppLifecycleListener(
    onResume: () {
      if (isStale(fetchedAt, maxAge)) ref.invalidateSelf();
    },
  );
  ref.onDispose(lifecycle.dispose);
}

String _message(Object e) =>
    e is SmartCopyException ? e.message : 'Couldn\'t load. Pull to retry.';

String smartCopyErrorMessage(Object e) => _message(e);
