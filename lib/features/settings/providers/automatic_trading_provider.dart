import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth/client_auth_provider.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/services/phoenix/phoenix_auth_service.dart';
import '../../agents/models/agent_models.dart';
import '../../agents/providers/agents_providers.dart';
import '../../intelligence/providers/copy_trading_provider.dart';
import '../../intelligence/services/server_signer_grants.dart';

/// Whether Dream's server may trade from this Dream wallet (its signer is on
/// the wallet), and the switch in Settings that turns it on or off.
class AutomaticTradingState {
  /// Null until read from the device.
  final bool? enabled;
  final bool busy;

  /// False for wallets signed in from outside Dream: they cannot delegate.
  final bool available;

  const AutomaticTradingState({
    this.enabled,
    this.busy = false,
    this.available = true,
  });

  AutomaticTradingState copyWith({bool? enabled, bool? busy}) =>
      AutomaticTradingState(
        enabled: enabled ?? this.enabled,
        busy: busy ?? this.busy,
        available: available,
      );
}

/// Read fresh each time Settings opens (copying or hiring may have turned it
/// on since).
final automaticTradingProvider =
    NotifierProvider.autoDispose<
      AutomaticTradingNotifier,
      AutomaticTradingState
    >(AutomaticTradingNotifier.new);

class AutomaticTradingNotifier extends Notifier<AutomaticTradingState> {
  @override
  AutomaticTradingState build() {
    final wallet = ref.watch(
      clientAuthProvider.select((a) => a.walletAddress ?? ''),
    );
    final external =
        ref.read(phoenixAuthServiceProvider).persistedWalletType == 'mwa';
    if (wallet.isEmpty || external) {
      return const AutomaticTradingState(enabled: false, available: false);
    }
    Future.microtask(() => _read(wallet));
    return const AutomaticTradingState();
  }

  Future<void> _read(String wallet) async {
    final grants = await ServerSignerGrants.load();
    if (!ref.mounted) return;
    state = state.copyWith(enabled: grants.hasAnyGrant(wallet));
  }

  String get _wallet => ref.read(clientAuthProvider).walletAddress ?? '';

  /// Asks once (the consent sheet), then attaches the signer. Returns null
  /// when on, or a short reason it is not.
  Future<String?> turnOn() async {
    if (state.busy) return null;
    state = state.copyWith(busy: true);
    try {
      final copy = ref.read(copyTradingProvider.notifier);
      final ok = await copy.ensureDelegation();
      if (!ref.mounted) return null;
      state = state.copyWith(enabled: ok, busy: false);
      if (ok) return null;
      return ref.read(copyTradingProvider).error;
    } catch (_) {
      if (ref.mounted) state = state.copyWith(busy: false);
      return 'Could not turn it on. Try again.';
    }
  }

  /// Pauses every live agent and every copy, then removes the server's
  /// signer and forgets the consent. Open trades stay open. Returns null
  /// when off, or what went wrong (the switch then stays on).
  Future<String?> turnOff() async {
    if (state.busy) return null;
    final wallet = _wallet;
    if (wallet.isEmpty) return 'Sign in first.';
    state = state.copyWith(busy: true);
    final logger = ref.read(loggerServiceProvider);
    try {
      final agentsFailed = await _pauseLiveAgents();
      final result = await ref
          .read(copyTradingProvider.notifier)
          .revokeServerSigner();
      if (!ref.mounted) return null;
      if (!result.removed) {
        state = state.copyWith(busy: false);
        return 'Could not turn it off. Try again.';
      }
      state = state.copyWith(enabled: false, busy: false);
      if (agentsFailed > 0 || !result.pausedAll) {
        // The signer is gone, so the server cannot trade either way.
        return 'Turned off. Some copies or agents still show as on.';
      }
      return null;
    } catch (e) {
      logger.error('Turning off automatic trading failed: $e', tag: '[Auto]');
      if (ref.mounted) state = state.copyWith(busy: false);
      return 'Could not turn it off. Try again.';
    }
  }

  /// Returns how many live agents could not be paused.
  Future<int> _pauseLiveAgents() async {
    final agents = ref.read(myAgentsProvider.notifier);
    // Read the current list from the server, not what is on screen.
    await agents.load(silent: true);
    final current = ref.read(myAgentsProvider);
    if (current.isSample) return 0;
    final live = [
      for (final a in current.agents ?? const <Agent>[])
        if (a.mode == AgentMode.live && a.isRunning) a.id,
    ];
    var failed = 0;
    for (final id in live) {
      if (await agents.pause(id) != null) failed++;
    }
    return failed;
  }
}
