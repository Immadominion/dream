import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:privy_flutter/privy_flutter.dart' as privy;

import '../../../shared/models/user.dart';
import '../../../shared/services/storage_service.dart';
import '../../services/auth/session_manager.dart';
import '../../services/logger_service.dart';
import '../../services/privy_sdk_service.dart';
import '../../services/phoenix/phoenix_auth_service.dart';
import '../../services/wallet/mwa_wallet_service.dart';
import '../../services/wallet/privy_wallet_manager.dart';
import 'auth_state_data.dart';

// Re-export so existing consumers keep working without import changes.
export 'auth_state_data.dart';

/// Client-only auth state notifier using Riverpod 3.x Notifier pattern
/// NO backend calls - only Privy SDK + local storage
class ClientAuthNotifier extends Notifier<AuthStateData> {
  late final PrivySdkService _privySdk;
  late final PrivyWalletManager _walletManager;
  late final AuthSessionManager _sessionManager;
  late final MwaWalletService _mwaService;
  late final PhoenixAuthService _phoenixAuth;
  int _operation = 0;
  late final LoggerService _logger;

  @override
  AuthStateData build() {
    _privySdk = ref.watch(privySdkServiceProvider);
    _walletManager = ref.watch(privyWalletManagerProvider);
    _logger = ref.watch(loggerServiceProvider);
    _sessionManager = ref.watch(authSessionManagerProvider);
    _mwaService = ref.watch(mwaWalletServiceProvider);
    _phoenixAuth = ref.watch(phoenixAuthServiceProvider);

    // Initialize immediately without blocking
    Future.microtask(_initialize);

    return const AuthStateData(state: AuthState.initial);
  }

  /// Fast initialization - just checks if Privy SDK has active session
  Future<void> _initialize() async {
    final operation = _operation;
    try {
      _logger.info('Initializing auth state', tag: 'ClientAuth');

      // External sessions must be restored before consulting Privy. An MWA
      // wallet must never become an embedded wallet on restart.
      final session = await _sessionManager.loadSession(includeExpired: true);
      if (!ref.mounted || operation != _operation) return;
      if (session?.isExternalWallet == true) {
        if (!session!.isValid) {
          await signOut();
          if (ref.mounted) {
            state = state.copyWith(isInitialized: true);
          }
          return;
        }
        final restored = await _mwaService.restoreConnection(
          expectedAddress: session.user.walletAddress!,
        );
        if (!ref.mounted || operation != _operation) return;
        if (restored) {
          state = state.copyWith(
            state: AuthState.authenticated,
            session: session,
            isInitialized: true,
          );
        } else {
          await _sessionManager.clearSession();
          await _phoenixAuth.clearStoredSession();
          if (!ref.mounted || operation != _operation) return;
          state = state.copyWith(
            state: AuthState.unauthenticated,
            isInitialized: true,
            clearSession: true,
          );
        }
        return;
      }

      // Quick check: is user authenticated with Privy?
      final isAuth = await _privySdk.isAuthenticated();
      if (!ref.mounted || operation != _operation) return;

      if (!isAuth) {
        _logger.info('No Privy session found', tag: 'ClientAuth');
        state = state.copyWith(
          state: AuthState.unauthenticated,
          isInitialized: true,
          clearSession: true,
        );
        return;
      }

      if (session == null || !session.isValid) {
        _logger.warning(
          'Local session missing or expired; attempting Privy restore',
          tag: 'ClientAuth',
        );

        final restoredSession = await _rebuildSessionFromPrivy(operation);
        if (!ref.mounted || operation != _operation) return;
        if (restoredSession == null) {
          state = state.copyWith(
            state: AuthState.unauthenticated,
            isInitialized: true,
            clearSession: true,
          );
          return;
        }

        // NOTE: do NOT mark first-launch complete here. Restoring a session
        // (e.g. from a persisted Privy/Keychain token) must not suppress the
        // onboarding screen — onboarding owns that flag and sets it only when
        // the user actually finishes/skips it.
        state = state.copyWith(
          state: AuthState.authenticated,
          session: restoredSession,
          isInitialized: true,
        );
        return;
      }

      // Valid session found
      _logger.info('Valid session restored', tag: 'ClientAuth');
      // NOTE: do NOT mark first-launch complete here (see restore path above).
      state = state.copyWith(
        state: AuthState.authenticated,
        session: session,
        isInitialized: true,
      );
    } catch (error) {
      if (!ref.mounted || operation != _operation) return;
      _logger.error('Auth initialization failed', error: error);
      state = state.copyWith(
        state: AuthState.error,
        error: error.toString(),
        isInitialized: true,
      );
    }
  }

  /// Sign in with OAuth (Google, Apple, Twitter, Discord)
  Future<void> signInWithOAuth(LoginMethod method) async {
    final operation = ++_operation;
    state = state.copyWith(state: AuthState.loading);

    try {
      _logger.info('OAuth sign-in: \$method', tag: 'ClientAuth');

      // Step 1: Authenticate with Privy
      final privyResult = await _privySdk.authenticate(method);
      if (!privyResult.success) {
        throw Exception(privyResult.error ?? 'OAuth failed');
      }

      // Step 2: Get user details
      final privyUser = await _privySdk.getCurrentUser();
      if (privyUser == null) {
        throw Exception('No user after OAuth');
      }

      // Step 3: Ensure wallet exists
      final wallet = await _walletManager.getOrCreateWallet();
      if (wallet == null) {
        throw Exception('Failed to create wallet');
      }

      // Step 4: Create session (NO backend call)
      final session = await _createLocalSession(privyUser, wallet.address);

      // Step 5: Save session
      if (!ref.mounted || operation != _operation) return;
      await _sessionManager.saveSession(session);
      if (!ref.mounted || operation != _operation) return;

      _logger.info('OAuth sign-in complete', tag: 'ClientAuth');
      unawaited(StorageService.setFirstLaunchComplete());
      state = state.copyWith(state: AuthState.authenticated, session: session);
    } catch (error) {
      if (!ref.mounted || operation != _operation) return;
      _logger.error('OAuth sign-in failed', error: error);
      state = state.copyWith(state: AuthState.error, error: error.toString());
    }
  }

  /// Connect the external wallet and prove ownership with Phoenix's nonce.
  /// This creates a typed local MWA session, never a fake Privy bearer token.
  Future<void> signInWithWallet() async {
    if (state.state == AuthState.loading) return;
    if (!_mwaService.isAvailable) {
      state = state.copyWith(
        state: AuthState.error,
        error: 'Connect wallet is available on Android.',
      );
      return;
    }
    final operation = ++_operation;
    state = state.copyWith(state: AuthState.loading, clearSession: true);
    try {
      // Switching modes must not leave an older embedded identity available
      // for a later Privy restore after this external session expires.
      await _privySdk.logout();
      if (!ref.mounted || operation != _operation) return;
      await _sessionManager.clearSession();
      await _phoenixAuth.clearStoredSession();
      await _mwaService.disconnect();
      final connection = await _mwaService.connectWallet();
      if (!ref.mounted || operation != _operation) return;
      if (!connection.success || connection.publicKey == null) {
        throw Exception(connection.error ?? 'Wallet connection cancelled.');
      }
      // Phoenix verifies this wallet's signature before the app signs in.
      await _phoenixAuth.authenticate(
        walletAddress: connection.publicKey!,
        usesMwa: true,
      );
      if (!ref.mounted || operation != _operation) return;
      final now = DateTime.now();
      final address = connection.publicKey!;
      final session = AuthSession(
        authSource: AuthSource.mwa,
        accessToken: '',
        walletState: WalletState.connected,
        expiresAt: now.add(const Duration(days: 30)),
        user: User(
          id: 'solana:$address',
          email: address,
          displayName:
              connection.accountLabel ??
              '${address.substring(0, 4)}…${address.substring(address.length - 4)}',
          walletAddress: address,
          createdAt: now,
          lastLoginAt: now,
        ),
      );
      await _sessionManager.saveSession(session);
      if (!ref.mounted || operation != _operation) return;
      unawaited(StorageService.setFirstLaunchComplete());
      state = state.copyWith(
        state: AuthState.authenticated,
        session: session,
        isInitialized: true,
      );
    } catch (error) {
      // A stale failed login must not erase a newer successful login.
      if (!ref.mounted || operation != _operation) return;
      await _mwaService.disconnect();
      await _phoenixAuth.clearStoredSession();
      await _sessionManager.clearSession();
      if (!ref.mounted || operation != _operation) return;
      state = state.copyWith(
        state: AuthState.error,
        error: error.toString().replaceFirst('Exception: ', ''),
        clearSession: true,
        isInitialized: true,
      );
    }
  }

  /// Request email OTP
  Future<void> requestEmailOtp(String email) async {
    try {
      _logger.info('Requesting OTP for email', tag: 'ClientAuth');
      final result = await _privySdk.sendEmailCode(email);

      if (!result.success) {
        throw Exception(result.error ?? 'Failed to send OTP');
      }

      _logger.info('OTP sent successfully', tag: 'ClientAuth');
    } catch (error) {
      _logger.error('OTP request failed', error: error);
      rethrow;
    }
  }

  /// Verify email OTP and sign in
  Future<void> verifyEmailOtp(String email, String code) async {
    final operation = ++_operation;
    state = state.copyWith(state: AuthState.loading);

    try {
      _logger.info('Verifying OTP', tag: 'ClientAuth');

      // Step 1: Verify with Privy
      final privyResult = await _privySdk.loginWithEmailCode(
        email: email,
        code: code,
      );

      if (!privyResult.success) {
        throw Exception(privyResult.error ?? 'OTP verification failed');
      }

      // Step 2: Get user details
      final privyUser = await _privySdk.getCurrentUser();
      if (privyUser == null) {
        throw Exception('No user after OTP verification');
      }

      // Step 3: Ensure wallet exists
      final wallet = await _walletManager.getOrCreateWallet();
      if (wallet == null) {
        throw Exception('Failed to create wallet');
      }

      // Step 4: Create session (NO backend call)
      final session = await _createLocalSession(privyUser, wallet.address);

      // Step 5: Save session
      if (!ref.mounted || operation != _operation) return;
      await _sessionManager.saveSession(session);
      if (!ref.mounted || operation != _operation) return;

      _logger.info('Email OTP sign-in complete', tag: 'ClientAuth');
      unawaited(StorageService.setFirstLaunchComplete());
      state = state.copyWith(state: AuthState.authenticated, session: session);
    } catch (error) {
      if (!ref.mounted || operation != _operation) return;
      _logger.error('OTP verification failed', error: error);
      state = state.copyWith(state: AuthState.error, error: error.toString());
    }
  }

  /// Clear both wallet modes and Phoenix credentials, even if Privy fails.
  Future<void> signOut() async {
    final operation = ++_operation;
    state = state.copyWith(state: AuthState.loading);
    try {
      await Future.wait([
        _privySdk.logout(),
        _mwaService.disconnect(),
        _phoenixAuth.clearStoredSession(),
        _sessionManager.clearSession(),
      ]);
    } catch (error) {
      _logger.error('Sign out cleanup failed', error: error);
    } finally {
      if (_isCurrentOperation(operation)) {
        state = state.copyWith(
          state: AuthState.unauthenticated,
          clearSession: true,
        );
      }
    }
  }

  /// Refresh session (updates expiration)
  Future<void> refreshSession() async {
    if (!state.isAuthenticated) return;
    final operation = _operation;
    try {
      if (state.isExternalWallet) {
        // Never rebuild an outside wallet through Privy. A new sign-in is
        // required after expiry or loss of its saved authorization.
        final session = state.session!;
        final restored =
            !session.isExpired &&
            await _mwaService.restoreConnection(
              expectedAddress: session.user.walletAddress!,
            );
        if (!_isCurrentOperation(operation)) return;
        if (!restored) {
          await signOut();
        }
        return;
      }
      final isAuth = await _privySdk.isAuthenticated();
      if (!_isCurrentOperation(operation)) return;
      if (!isAuth) {
        await signOut();
        return;
      }

      final session = await _rebuildSessionFromPrivy(operation);
      if (!_isCurrentOperation(operation)) return;
      if (session != null) {
        state = state.copyWith(session: session);
        _logger.info('Session refreshed', tag: 'ClientAuth');
      } else {
        await signOut();
      }
    } catch (error) {
      if (!_isCurrentOperation(operation)) return;
      _logger.error('Session refresh failed', error: error);
    }
  }

  bool _isCurrentOperation(int operation) =>
      ref.mounted && operation == _operation;

  Future<AuthSession?> _rebuildSessionFromPrivy(int operation) async {
    try {
      final privyUser = await _privySdk.getCurrentUser();
      if (!_isCurrentOperation(operation)) return null;
      if (privyUser == null) {
        _logger.warning(
          'Privy user unavailable during restore',
          tag: 'ClientAuth',
        );
        await _sessionManager.clearSession();
        return null;
      }

      final walletAddress = await _resolveWalletAddress(privyUser, operation);
      if (!_isCurrentOperation(operation)) return null;
      if (walletAddress == null || walletAddress.isEmpty) {
        _logger.warning('Wallet unavailable during restore', tag: 'ClientAuth');
        await _sessionManager.clearSession();
        return null;
      }

      final session = await _createLocalSession(privyUser, walletAddress);
      if (!_isCurrentOperation(operation)) return null;
      await _sessionManager.saveSession(session);
      if (!_isCurrentOperation(operation)) return null;
      return session;
    } catch (error) {
      if (!_isCurrentOperation(operation)) return null;
      _logger.error('Failed to rebuild session from Privy', error: error);
      await _sessionManager.clearSession();
      return null;
    }
  }

  Future<String?> _resolveWalletAddress(
    privy.PrivyUser privyUser,
    int operation,
  ) async {
    final embeddedWallets = privyUser.embeddedSolanaWallets;
    if (embeddedWallets.isNotEmpty) {
      return embeddedWallets.first.address;
    }

    for (final account in privyUser.linkedAccounts) {
      final dynamic dynAccount = account;
      try {
        final address = dynAccount.address?.toString().trim();
        if (address != null && address.isNotEmpty) {
          return address;
        }
      } catch (_) {
        // Ignore non-wallet linked accounts.
      }
    }

    final storedWallet = await _sessionManager.getWalletAddress();
    if (!_isCurrentOperation(operation)) return null;
    if (storedWallet != null && storedWallet.isNotEmpty) {
      return storedWallet;
    }

    final wallet = await _walletManager.getOrCreateWallet();
    if (!_isCurrentOperation(operation)) return null;
    return wallet?.address;
  }

  /// Create local session from Privy user (NO backend call)
  Future<AuthSession> _createLocalSession(
    privy.PrivyUser privyUser,
    String walletAddress,
  ) async {
    final email = _extractEmail(privyUser);
    final userId = privyUser.id;

    // Get access token from Privy (for Bags API calls)
    final accessToken = await _privySdk.getAccessToken(cachedUser: privyUser);

    final trimmedToken = accessToken?.trim() ?? '';
    if (trimmedToken.isEmpty) {
      throw Exception('Unable to retrieve Privy access token');
    }

    return AuthSession(
      accessToken: trimmedToken,
      user: User(
        id: userId,
        email: email,
        walletAddress: walletAddress,
        createdAt: DateTime.now(),
        lastLoginAt: DateTime.now(),
      ),
      // Privy is the real auth source; keep the app session generous and
      // rebuild it from Privy when needed instead of forcing a daily re-login.
      expiresAt: DateTime.now().add(const Duration(days: 30)),
    );
  }

  /// Extract email/identifier from Privy user
  String _extractEmail(privy.PrivyUser privyUser) {
    // Privy account model types can vary by SDK version.
    // Prefer tolerant/dynamic extraction over hard type checks.
    for (final account in privyUser.linkedAccounts) {
      final dynamic dynAccount = account;
      try {
        final email = (dynAccount.email ?? dynAccount.emailAddress)
            ?.toString()
            .trim();
        if (email != null && email.isNotEmpty) {
          return email;
        }

        final phone = dynAccount.phoneNumber?.toString().trim();
        if (phone != null && phone.isNotEmpty) {
          return phone;
        }

        final username = dynAccount.username?.toString().trim();
        if (username != null && username.isNotEmpty) {
          return username;
        }
      } catch (e) {
        _logger.warning(
          'Failed to extract identifier from linked account: \$e',
          tag: 'ClientAuth',
        );
      }
    }

    return 'user_\${privyUser.id}';
  }
}

/// Provider for client-only auth notifier (Riverpod 3.x)
final clientAuthProvider = NotifierProvider<ClientAuthNotifier, AuthStateData>(
  ClientAuthNotifier.new,
);
