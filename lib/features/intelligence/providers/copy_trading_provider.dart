import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/auth/client_auth_provider.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/services/phoenix/phoenix_auth_service.dart';
import '../../../core/services/phoenix/phoenix_websocket_service.dart';
import '../../../core/services/solana/solana_rpc.dart';
import '../../../core/services/wallet/privy_wallet_manager.dart';
import '../models/intelligence_models.dart';
import '../presentation/widgets/server_signer_consent_sheet.dart';
import '../services/ai_proxy_service.dart';
import '../services/copy_engine_service.dart';
import '../services/intelligence_payment_service.dart';
import '../services/leader_discovery_service.dart';
import '../services/server_signer_grants.dart';

final copyTradingProvider =
    NotifierProvider<CopyTradingNotifier, CopyTradingState>(
      CopyTradingNotifier.new,
    );

/// Drives the always-on copy engine entirely server-side. The Flutter client
/// only:
///  1. captures on-device consent (a one-time sheet, then Privy `addSigner`
///     with the Phoenix-only policy) so dream-server can sign mirrors while
///     the app is closed,
///  2. registers/enables/disables leader subscriptions on the server, and
///  3. reflects server state (subscriptions + points) for the UI.
///
/// There is NO on-device trade mirroring — the backend polls leaders and
/// executes mirrors continuously regardless of whether the app is running.
class CopyTradingNotifier extends Notifier<CopyTradingState> {
  static const _followedKey = 'intelligence_followed_leaders';
  static const _pendingCreditPrefix = 'pending_credit_payment_v1';
  static const _refreshFallbackInterval = Duration(seconds: 8);
  static const _signerUnavailableMessage =
      'Automatic trading is not available right now. Try again later.';
  static const _embeddedWalletOnlyMessage =
      'Copy trading automation is only available with Dream embedded wallets. '
      'Sign in with email or social to use it.';

  StreamSubscription<TraderStateMessage>? _wsSub;
  Timer? _wsRefreshDebounce;
  Timer? _pollTimer;
  Set<String> _watchedAuthorities = <String>{};

  @override
  CopyTradingState build() {
    ref.onDispose(_dispose);

    // Fast first paint from the local cache, then reconcile with the server.
    Future.microtask(_loadFollowed);
    Future.microtask(_syncFromServer);
    return const CopyTradingState();
  }

  bool _isExternalWalletSignIn() {
    return ref.read(phoenixAuthServiceProvider).persistedWalletType == 'mwa';
  }

  bool _requireEmbeddedWallet() {
    if (!_isExternalWalletSignIn()) return true;

    ref
        .read(loggerServiceProvider)
        .warning(
          'Blocked copy-trading action for external wallet sign-in',
          tag: '[CopyTrade]',
        );
    state = state.copyWith(error: _embeddedWalletOnlyMessage);
    return false;
  }

  // ── Points (Postgres source of truth) ──────────────────────────────────────

  /// Pulls the authoritative global points balance from dream-server.
  Future<void> _loadPointsFromServer() async {
    final wallet = ref.read(clientAuthProvider).walletAddress;
    if (wallet == null || wallet.isEmpty) {
      state = state.copyWith(pointsLoaded: true);
      return;
    }
    try {
      final points = await ref
          .read(copyEngineServiceProvider)
          .fetchPoints(wallet);
      state = state.copyWith(points: points, pointsLoaded: true);
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error('Failed to load copy points: $e', tag: '[CopyTrade]');
      state = state.copyWith(pointsLoaded: true);
    }
  }

  /// Buys [tier] with an on-chain SOL payment, then asks dream-server to
  /// verify it and add the credits (Postgres is the source of truth).
  ///
  /// Once the payment is sent its signature is saved, so if the credit call
  /// fails (or the app closes) it is retried with the same signature and
  /// the user never pays twice. Returns true when the credits were added.
  Future<bool> purchaseCredits(CreditTier tier) async {
    if (!_requireEmbeddedWallet()) return false;
    if (state.isBuying) return false;
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    if (wallet.isEmpty) {
      state = state.copyWith(error: 'Connect a wallet first.');
      return false;
    }
    if (state.pendingCreditTx != null) {
      // A paid purchase is still waiting for its credits: finish that first.
      return retryPendingCredit();
    }
    state = state.copyWith(isBuying: true, clearError: true);
    final logger = ref.read(loggerServiceProvider);
    final paymentService = ref.read(intelligencePaymentServiceProvider);

    final String txSig;
    try {
      txSig = await paymentService.sendPayment(tier);
    } catch (e) {
      logger.error('Credit payment not sent: $e', tag: '[Credits]');
      state = state.copyWith(
        isBuying: false,
        error: 'Payment not sent. No SOL was taken.',
      );
      return false;
    }

    await _savePendingCredit(wallet, txSig);
    state = state.copyWith(pendingCreditTx: txSig);

    try {
      await paymentService.confirmPayment(txSig);
    } on TransactionFailedException catch (e) {
      logger.error('Credit payment failed on-chain: $e', tag: '[Credits]');
      await _clearPendingCredit(wallet);
      state = state.copyWith(
        isBuying: false,
        clearPendingCreditTx: true,
        error: 'Payment failed. Only the network fee was taken.',
      );
      return false;
    } catch (e) {
      // Not confirmed yet. The server checks the chain itself, so ask anyway;
      // the saved signature covers a retry.
      logger.warning('Credit payment not confirmed yet: $e', tag: '[Credits]');
    }

    return _creditPending(wallet, txSig);
  }

  /// Retries adding credits for a payment that was already sent.
  Future<bool> retryPendingCredit() async {
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    final txSig = state.pendingCreditTx;
    if (wallet.isEmpty || txSig == null) return false;
    state = state.copyWith(isBuying: true, clearError: true);
    return _creditPending(wallet, txSig);
  }

  Future<bool> _creditPending(String wallet, String txSig) async {
    try {
      final newBalance = await ref
          .read(copyEngineServiceProvider)
          .creditPurchase(walletAddress: wallet, txSignature: txSig);
      await _clearPendingCredit(wallet);
      state = state.copyWith(
        points: newBalance,
        pointsLoaded: true,
        isBuying: false,
        clearPendingCreditTx: true,
      );
      ref
          .read(loggerServiceProvider)
          .info('Credits added (tx: $txSig): $newBalance', tag: '[Credits]');
      return true;
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error('Credit call failed for $txSig: $e', tag: '[Credits]');
      state = state.copyWith(
        isBuying: false,
        pendingCreditTx: txSig,
        error: 'Paid. Credits not added yet.',
      );
      return false;
    }
  }

  String _pendingCreditKey(String wallet) => '$_pendingCreditPrefix:$wallet';

  Future<void> _savePendingCredit(String wallet, String txSig) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingCreditKey(wallet), txSig);
  }

  Future<void> _clearPendingCredit(String wallet) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingCreditKey(wallet));
  }

  /// Picks up a payment saved before the app closed and credits it quietly.
  Future<void> _resumePendingCredit(String wallet) async {
    final prefs = await SharedPreferences.getInstance();
    final txSig = prefs.getString(_pendingCreditKey(wallet));
    if (txSig == null || txSig.isEmpty) return;
    if (!ref.mounted) return;
    state = state.copyWith(pendingCreditTx: txSig);
    if (state.isBuying) return;
    state = state.copyWith(isBuying: true);
    await _creditPending(wallet, txSig);
  }

  // ── Discovery ─────────────────────────────────────────────────────────────

  Future<void> loadDiscover({String sort = 'earnings'}) async {
    if (state.isLoadingDiscover) return;
    state = state.copyWith(isLoadingDiscover: true, clearError: true);
    try {
      final service = ref.read(leaderDiscoveryServiceProvider);
      final leaders = await service.loadLeaders(sort: sort);
      state = state.copyWith(discover: leaders, isLoadingDiscover: false);
    } catch (e) {
      state = state.copyWith(
        isLoadingDiscover: false,
        error: 'Failed to load leaders: $e',
      );
    }
  }

  Future<void> refreshMyBroadcaster() async {
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    if (wallet.isEmpty) {
      state = state.copyWith(clearMyBroadcaster: true);
      return;
    }

    state = state.copyWith(isLoadingBroadcaster: true, clearError: true);
    try {
      final ai = ref.read(aiProxyServiceProvider);
      final me = await ai.fetchMyBroadcaster(wallet);
      if (me == null) {
        state = state.copyWith(
          clearMyBroadcaster: true,
          isLoadingBroadcaster: false,
        );
        return;
      }

      state = state.copyWith(
        myBroadcaster: LeaderProfile(
          address: me.address,
          label: me.displayName,
          strategy: me.strategy,
          twitter: me.twitter,
          isBroadcaster: true,
          copierCount: me.copierCount,
          lifetimeUsd: me.lifetimeUsd,
          isRegistered: true,
        ),
        isLoadingBroadcaster: false,
      );
    } catch (_) {
      state = state.copyWith(isLoadingBroadcaster: false);
    }
  }

  Future<void> registerAsBroadcaster({
    required String displayName,
    String? strategy,
    String? twitter,
  }) async {
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    if (wallet.isEmpty) {
      state = state.copyWith(error: 'Connect wallet before broadcasting.');
      return;
    }

    state = state.copyWith(isRegisteringBroadcaster: true, clearError: true);
    try {
      await ref
          .read(aiProxyServiceProvider)
          .registerBroadcaster(
            walletAddress: wallet,
            displayName: displayName.trim(),
            strategy: strategy?.trim().isEmpty ?? true
                ? null
                : strategy?.trim(),
            twitter: twitter?.trim().isEmpty ?? true ? null : twitter?.trim(),
          );

      await refreshMyBroadcaster();
      state = state.copyWith(isRegisteringBroadcaster: false);
    } catch (e) {
      state = state.copyWith(
        isRegisteringBroadcaster: false,
        error: 'Failed to register broadcaster: $e',
      );
    }
  }

  /// Fetches the broadcaster's USD earnings history + aggregate stats.
  Future<BroadcasterEarnings?> fetchBroadcasterEarnings() async {
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    if (wallet.isEmpty) return null;
    return ref.read(aiProxyServiceProvider).fetchBroadcasterEarnings(wallet);
  }

  /// Fetches the broadcaster's own Phoenix trading stats (PnL, win rate).
  Future<LeaderProfile?> fetchMyTradingStats() async {
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    if (wallet.isEmpty) return null;
    try {
      return await ref
          .read(leaderDiscoveryServiceProvider)
          .fetchLeaderProfile(wallet, label: 'You');
    } catch (_) {
      return null;
    }
  }

  /// Requests a USDC payout of the full claimable balance. Returns the
  /// requested amount; throws [PayoutException] when below the minimum.
  Future<double> requestPayout() async {
    final wallet = ref.read(clientAuthProvider).walletAddress ?? '';
    if (wallet.isEmpty) {
      throw Exception('Connect wallet before requesting a payout.');
    }
    final amount = await ref.read(aiProxyServiceProvider).requestPayout(wallet);
    await refreshMyBroadcaster();
    return amount;
  }

  // ── Following (server-driven) ──────────────────────────────────────────────

  /// The same server-signer setup copying uses, for other features that trade
  /// from the Dream wallet while the app is closed (live agents). Returns
  /// true once the server can sign for this wallet. Wallets signed in from
  /// outside Dream cannot delegate and get false; so does a user who says
  /// "Not now" to the consent sheet.
  Future<bool> ensureDelegation() async {
    if (!_requireEmbeddedWallet()) return false;
    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    if (walletAddress.isEmpty) return false;
    try {
      return await _ensureServerSigner(walletAddress) != null;
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error('Failed to set up server signer: $e', tag: '[CopyTrade]');
      return false;
    }
  }

  /// Ensures the embedded wallet carries dream-server's signer, with its
  /// Phoenix-only policy, and is registered on the backend.
  ///
  /// The first time on a wallet the user is asked (the consent sheet); with
  /// [interactive] false (background sync) nothing is asked and nothing new
  /// is attached. A grant from 2.0.x, made before the policy check, is
  /// replaced with the policy without asking again: it only narrows what the
  /// user already allowed. With no policy from the server nothing is
  /// attached at all. Returns the Privy wallet id used for server signing,
  /// or null.
  Future<String?> _ensureServerSigner(
    String walletAddress, {
    bool interactive = true,
  }) async {
    final logger = ref.read(loggerServiceProvider);
    final engine = ref.read(copyEngineServiceProvider);
    final privyWallet = ref.read(privyWalletManagerProvider);

    final privyWalletId = await privyWallet.getWalletId();
    if (privyWalletId == null || privyWalletId.isEmpty) {
      if (interactive) {
        state = state.copyWith(
          error: 'No embedded wallet available to delegate.',
        );
      }
      return null;
    }

    final signerConfig = await engine.fetchSignerConfig(walletAddress);
    if (!signerConfig.isConfigured || signerConfig.policyIds.isEmpty) {
      // Fail closed: a signer without a policy could do anything.
      logger.error(
        'Signer config has no ${signerConfig.isConfigured ? 'policy' : 'signer'}',
        tag: '[CopyTrade]',
      );
      if (interactive) state = state.copyWith(error: _signerUnavailableMessage);
      return null;
    }

    final grants = await ServerSignerGrants.load();
    final granted = grants.hasGrant(
      wallet: walletAddress,
      signerId: signerConfig.signerId,
      policyIds: signerConfig.policyIds,
    );

    if (!granted) {
      final allowedBefore =
          grants.hasConsent(walletAddress) ||
          grants.hasLegacyGrant(walletAddress);
      if (!allowedBefore) {
        if (!interactive) return null;
        final allowed = await ref.read(serverSignerConsentProvider)();
        if (!allowed) return null;
        await grants.saveConsent(walletAddress);
      }

      final attached = await privyWallet.attachServerSigner(
        signerId: signerConfig.signerId,
        policyIds: signerConfig.policyIds,
      );
      if (!attached) {
        if (interactive) {
          state = state.copyWith(
            error: 'Could not turn on automatic trading. Try again.',
          );
        }
        return null;
      }
      await grants.saveGrant(
        wallet: walletAddress,
        signerId: signerConfig.signerId,
        policyIds: signerConfig.policyIds,
      );
      logger.info('Server signer attached on-device', tag: '[CopyTrade]');
    }

    // Register (idempotent server-side) and sync the granted points balance.
    final points = await engine.registerSigner(
      walletAddress: walletAddress,
      privyWalletId: privyWalletId,
    );
    state = state.copyWith(points: points, pointsLoaded: true);
    return privyWalletId;
  }

  /// Turns automatic trading off for this wallet: pauses every copy on the
  /// server, then removes dream-server's signer from the wallet and forgets
  /// the grant and the consent. Live agents are paused by the caller first
  /// (see automatic_trading_provider.dart). The signer is removed even if a
  /// pause call fails, since that is what actually stops server trading.
  /// [removed] is false when the signer could not be removed; [pausedAll]
  /// is false when some copy could not be paused on the server.
  Future<({bool removed, bool pausedAll})> revokeServerSigner() async {
    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    if (walletAddress.isEmpty) return (removed: false, pausedAll: false);
    final logger = ref.read(loggerServiceProvider);
    final engine = ref.read(copyEngineServiceProvider);

    var pauseFailed = false;
    for (final followed in [...state.following]) {
      if (followed.isPaused) continue;
      try {
        await engine.disable(
          walletAddress: walletAddress,
          leaderWallet: followed.leader.address,
        );
      } catch (e) {
        pauseFailed = true;
        logger.error(
          'Failed to pause ${followed.leader.address}: $e',
          tag: '[CopyTrade]',
        );
      }
    }
    if (!ref.mounted) return (removed: false, pausedAll: !pauseFailed);
    state = state.copyWith(
      following: [for (final f in state.following) f.copyWith(isPaused: true)],
    );
    _syncLeaderRealtime();
    await _persistFollowed();

    final grants = await ServerSignerGrants.load();
    var signerId = grants.signerId(walletAddress);
    try {
      final config = await engine.fetchSignerConfig(walletAddress);
      if (config.isConfigured) signerId = config.signerId;
    } catch (e) {
      logger.warning('Signer config unavailable: $e', tag: '[CopyTrade]');
    }
    if (signerId == null || signerId.isEmpty) {
      return (removed: false, pausedAll: !pauseFailed);
    }

    final detached = await ref
        .read(privyWalletManagerProvider)
        .detachServerSigner(signerId);
    if (!detached) return (removed: false, pausedAll: !pauseFailed);
    await grants.clear(walletAddress);
    logger.info('Server signer removed', tag: '[CopyTrade]');
    return (removed: true, pausedAll: !pauseFailed);
  }

  /// Starts copying [leader]. Returns true only once the server is copying.
  Future<bool> followLeader(LeaderProfile leader, CopySettings settings) async {
    if (!_requireEmbeddedWallet()) return false;

    final alreadyFollowing = state.following.any(
      (f) => f.leader.address == leader.address,
    );
    if (alreadyFollowing) return true;

    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    if (walletAddress.isEmpty) {
      state = state.copyWith(error: 'Connect a wallet first.');
      return false;
    }

    state = state.copyWith(isAddingLeader: true, clearError: true);
    try {
      final privyWalletId = await _ensureServerSigner(walletAddress);
      if (privyWalletId == null) {
        state = state.copyWith(isAddingLeader: false);
        return false;
      }

      await ref
          .read(copyEngineServiceProvider)
          .enable(
            walletAddress: walletAddress,
            leaderWallet: leader.address,
            settings: settings,
            privyWalletId: privyWalletId,
          );

      final followed = FollowedLeader(
        leader: leader,
        settings: settings,
        followedAt: DateTime.now(),
        lastKnownPositions: leader.openPositions,
      );
      state = state.copyWith(
        following: [...state.following, followed],
        isAddingLeader: false,
      );
      _syncLeaderRealtime();
      await _persistFollowed();

      ref
          .read(loggerServiceProvider)
          .info(
            'Server now mirroring ${leader.displayLabel} (${leader.address})',
            tag: '[CopyTrade]',
          );
      return true;
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error(
            'Failed to enable copy of ${leader.address}: $e',
            tag: '[CopyTrade]',
          );
      state = state.copyWith(
        isAddingLeader: false,
        error: 'Could not start copying. Try again.',
      );
      return false;
    }
  }

  Future<LeaderProfile?> findLeader(String authority) async {
    if (state.isAddingLeader) return null;
    if (!_requireEmbeddedWallet()) return null;

    // Guard against self-follow: copy trading mirrors another trader's
    // positions onto your wallet. Following your own wallet is a no-op (there
    // is no separate leader to copy) and was the silent failure mode here.
    final myWallet = ref.read(clientAuthProvider).walletAddress;
    if (myWallet != null && myWallet == authority.trim()) {
      ref
          .read(loggerServiceProvider)
          .warning(
            'Blocked self-follow attempt for $authority',
            tag: '[CopyTrade]',
          );
      state = state.copyWith(
        error: "That's your own wallet. Copy a different trader.",
      );
      return null;
    }

    state = state.copyWith(isAddingLeader: true, clearError: true);
    try {
      final service = ref.read(leaderDiscoveryServiceProvider);
      final leader = await service.fetchLeaderProfile(authority);
      if (!leader.isRegistered) {
        state = state.copyWith(
          isAddingLeader: false,
          error: 'No Phoenix trader account found for that address.',
        );
        return null;
      }
      state = state.copyWith(isAddingLeader: false);
      return leader;
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error('Leader lookup failed for $authority: $e', tag: '[CopyTrade]');
      state = state.copyWith(
        isAddingLeader: false,
        error: 'Could not look up that trader. Try again.',
      );
      return null;
    }
  }

  Future<bool> followAddress(String authority, CopySettings settings) async {
    final leader = await findLeader(authority);
    if (leader == null) return false;
    return followLeader(leader, settings);
  }

  Future<void> unfollowLeader(String leaderAddress) async {
    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    final previous = state.following;
    state = state.copyWith(
      following: previous
          .where((f) => f.leader.address != leaderAddress)
          .toList(),
    );
    _syncLeaderRealtime();
    await _persistFollowed();

    if (walletAddress.isNotEmpty) {
      try {
        await ref
            .read(copyEngineServiceProvider)
            .disable(walletAddress: walletAddress, leaderWallet: leaderAddress);
      } catch (e) {
        ref
            .read(loggerServiceProvider)
            .error(
              'Failed to disable copy of $leaderAddress: $e',
              tag: '[CopyTrade]',
            );
        // Restore the optimistic removal so the UI matches the server.
        state = state.copyWith(following: previous);
        _syncLeaderRealtime();
        await _persistFollowed();
        state = state.copyWith(error: 'Could not stop copying. Try again.');
      }
    }
  }

  /// Pauses or resumes copying [leaderAddress]. Returns true once the
  /// server has it.
  Future<bool> pauseLeader(String leaderAddress, {required bool paused}) async {
    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    final previous = state.following;
    state = state.copyWith(
      following: previous
          .map(
            (f) => f.leader.address == leaderAddress
                ? f.copyWith(isPaused: paused)
                : f,
          )
          .toList(),
    );
    _syncLeaderRealtime();
    await _persistFollowed();
    if (walletAddress.isEmpty) return false;

    try {
      final engine = ref.read(copyEngineServiceProvider);
      if (paused) {
        await engine.disable(
          walletAddress: walletAddress,
          leaderWallet: leaderAddress,
        );
      } else {
        final followed = state.following.firstWhere(
          (f) => f.leader.address == leaderAddress,
        );
        final privyWalletId = await _ensureServerSigner(walletAddress);
        if (privyWalletId == null) {
          // Not allowed (or not available): stay paused.
          state = state.copyWith(following: previous);
          _syncLeaderRealtime();
          await _persistFollowed();
          return false;
        }
        await engine.enable(
          walletAddress: walletAddress,
          leaderWallet: leaderAddress,
          settings: followed.settings,
          privyWalletId: privyWalletId,
        );
      }
      return true;
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error(
            'Failed to ${paused ? 'pause' : 'resume'} $leaderAddress: $e',
            tag: '[CopyTrade]',
          );
      state = state.copyWith(following: previous);
      _syncLeaderRealtime();
      await _persistFollowed();
      state = state.copyWith(error: 'Could not update copying. Try again.');
      return false;
    }
  }

  Future<void> updateSettings(
    String leaderAddress,
    CopySettings newSettings,
  ) async {
    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    final previous = state.following;
    state = state.copyWith(
      following: previous
          .map(
            (f) => f.leader.address == leaderAddress
                ? f.copyWith(settings: newSettings)
                : f,
          )
          .toList(),
    );
    await _persistFollowed();
    if (walletAddress.isEmpty) return;

    // Skip pushing settings for paused leaders — re-enabling is handled by
    // pauseLeader so we don't silently resume a paused subscription.
    final followed = state.following.firstWhere(
      (f) => f.leader.address == leaderAddress,
      orElse: () => previous.first,
    );
    if (followed.isPaused) return;

    try {
      await ref
          .read(copyEngineServiceProvider)
          .enable(
            walletAddress: walletAddress,
            leaderWallet: leaderAddress,
            settings: newSettings,
          );
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error(
            'Failed to update settings for $leaderAddress: $e',
            tag: '[CopyTrade]',
          );
      state = state.copyWith(following: previous);
      await _persistFollowed();
      state = state.copyWith(error: 'Could not update settings. Try again.');
    }
  }

  // ── Server sync ────────────────────────────────────────────────────────────

  /// Reconciles local UI state with the backend: the server's subscriptions are
  /// the source of truth for who is followed, and Postgres owns the points
  /// balance. Local profile cache is reused for display and enriched after.
  Future<void> _syncFromServer() async {
    final walletAddress = ref.read(clientAuthProvider).walletAddress ?? '';
    if (walletAddress.isEmpty) return;

    try {
      final engine = ref.read(copyEngineServiceProvider);
      final subscriptions = await engine.fetchSubscriptions(walletAddress);

      final byAddress = {for (final f in state.following) f.leader.address: f};

      final reconciled = <FollowedLeader>[];
      for (final sub in subscriptions) {
        final cached = byAddress[sub.leaderWallet];
        final profile =
            cached?.leader ?? LeaderProfile(address: sub.leaderWallet);
        reconciled.add(
          (cached ??
                  FollowedLeader(
                    leader: profile,
                    settings: sub.settings,
                    followedAt: DateTime.now(),
                    lastKnownPositions: profile.openPositions,
                  ))
              .copyWith(settings: sub.settings, isPaused: !sub.isActive),
        );
      }

      state = state.copyWith(following: reconciled);
      _syncLeaderRealtime();
      await _persistFollowed();
      await _loadPointsFromServer();
      if (subscriptions.any((sub) => sub.isActive) &&
          !_isExternalWalletSignIn()) {
        Future.microtask(
          () => _ensureServerSigner(walletAddress, interactive: false),
        );
      }
      Future.microtask(() => _resumePendingCredit(walletAddress));
      Future.microtask(_refreshFollowingProfiles);
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error(
            'Failed to sync copy state from server: $e',
            tag: '[CopyTrade]',
          );
      // Fall back to loading points so the UI still shows a balance.
      await _loadPointsFromServer();
      Future.microtask(() => _resumePendingCredit(walletAddress));
    }
  }

  // ── Persistence ───────────────────────────────────────────────────────────

  Future<void> _persistFollowed() async {
    final prefs = await SharedPreferences.getInstance();
    final json = jsonEncode(
      state.following
          .map(
            (f) => {
              'address': f.leader.address,
              'label': f.leader.label,
              'twitter': f.leader.twitter,
              ...f.toJson(),
            },
          )
          .toList(),
    );
    await prefs.setString(_followedKey, json);
  }

  Future<void> _loadFollowed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_followedKey);
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final followed = list.map((j) {
        final profile = LeaderProfile(
          address: j['address'] as String,
          label: j['label'] as String?,
          twitter: j['twitter'] as String?,
        );
        return FollowedLeader.fromJson(j, profile);
      }).toList();

      // Drop any stale self-follow entry that may have been persisted before
      // the self-follow guard existed.
      final myWallet = ref.read(clientAuthProvider).walletAddress;
      final cleaned = myWallet == null
          ? followed
          : followed.where((f) => f.leader.address != myWallet).toList();
      if (cleaned.length != followed.length) {
        ref
            .read(loggerServiceProvider)
            .warning(
              'Removed self-follow entry from persisted leaders',
              tag: '[CopyTrade]',
            );
      }

      state = state.copyWith(following: cleaned);
      _syncLeaderRealtime();
      if (cleaned.length != followed.length) {
        await _persistFollowed();
      }
      Future.microtask(_refreshFollowingProfiles);
    } catch (e) {
      ref
          .read(loggerServiceProvider)
          .error('Failed to load followed leaders: $e', tag: '[CopyTrade]');
    }
  }

  /// Public refresh used by pull-to-refresh on the copy page.
  Future<void> refreshFollowed() => _refreshFollowingProfiles();

  Future<void> _refreshFollowingProfiles() async {
    if (state.following.isEmpty || state.isPolling) return;

    state = state.copyWith(isPolling: true);
    final service = ref.read(leaderDiscoveryServiceProvider);
    final refreshed = <FollowedLeader>[];
    try {
      for (final followed in state.following) {
        try {
          final profile = await service.fetchLeaderProfile(
            followed.leader.address,
            label: followed.leader.label,
          );
          refreshed.add(
            followed.copyWith(
              leader: profile,
              lastKnownPositions: profile.openPositions,
            ),
          );
        } catch (_) {
          refreshed.add(followed);
        }
      }

      state = state.copyWith(following: refreshed, isPolling: false);
      _syncLeaderRealtime();
    } catch (_) {
      state = state.copyWith(isPolling: false);
    }
  }

  void _syncLeaderRealtime() {
    final authorities = state.following
        .map((followed) => followed.leader.address)
        .where((address) => address.isNotEmpty)
        .toSet();

    final ws = ref.read(phoenixWebSocketServiceProvider);
    for (final authority in _watchedAuthorities.difference(authorities)) {
      ws.unsubscribeTraderState(authority);
    }

    if (authorities.isEmpty) {
      _watchedAuthorities = <String>{};
      _pollTimer?.cancel();
      _pollTimer = null;
      _wsSub?.cancel();
      _wsSub = null;
      _wsRefreshDebounce?.cancel();
      _wsRefreshDebounce = null;
      return;
    }

    unawaited(ws.connect());

    for (final authority in authorities.difference(_watchedAuthorities)) {
      ws.subscribeTraderState(authority);
    }
    _watchedAuthorities = authorities;

    _wsSub ??= ws.traderStateStream.listen((message) {
      final authority = message.raw['authority'] as String?;
      if (authority == null || !_watchedAuthorities.contains(authority)) {
        return;
      }
      _scheduleRealtimeRefresh();
    });

    _pollTimer ??= Timer.periodic(_refreshFallbackInterval, (_) {
      unawaited(_refreshFollowingProfiles());
    });
  }

  void _scheduleRealtimeRefresh() {
    _wsRefreshDebounce?.cancel();
    _wsRefreshDebounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_refreshFollowingProfiles());
    });
  }

  void _dispose() {
    final ws = ref.read(phoenixWebSocketServiceProvider);
    for (final authority in _watchedAuthorities) {
      ws.unsubscribeTraderState(authority);
    }
    _watchedAuthorities = <String>{};
    _wsSub?.cancel();
    _wsRefreshDebounce?.cancel();
    _pollTimer?.cancel();
  }
}
