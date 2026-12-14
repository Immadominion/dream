import 'dart:async';

import 'package:dream/core/models/phoenix/phoenix_models.dart';
import 'package:dream/core/providers/auth/client_auth_provider.dart';
import 'package:dream/core/services/auth/session_manager.dart';
import 'package:dream/core/services/logger_service.dart';
import 'package:dream/core/services/phoenix/phoenix_auth_service.dart';
import 'package:dream/core/services/privy_sdk_service.dart';
import 'package:dream/core/services/wallet/mwa_wallet_service.dart';
import 'package:dream/core/services/wallet/privy_wallet_manager.dart';
import 'package:dream/shared/models/user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privy_flutter/privy_flutter.dart' as privy_sdk;

const embeddedAddress = '11111111111111111111111111111111';

const address = '7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU';

AuthSession externalSession() => AuthSession(
  user: User(
    id: 'solana:$address',
    email: address,
    walletAddress: address,
    createdAt: DateTime.now(),
  ),
  authSource: AuthSource.mwa,
  walletState: WalletState.connected,
  accessToken: '',
  expiresAt: DateTime.now().add(const Duration(days: 30)),
);

class FakePrivy implements PrivySdkService {
  int authChecks = 0;
  int logouts = 0;
  bool logoutFails = false;
  bool authenticated = false;
  int userReads = 0;
  Completer<privy_sdk.PrivyUser?>? pendingUser;
  @override
  Future<bool> isAuthenticated() async {
    authChecks++;
    return authenticated;
  }

  @override
  Future<void> logout() async {
    logouts++;
    if (logoutFails) throw StateError('SDK unavailable');
    authenticated = false;
  }

  @override
  Future<privy_sdk.PrivyUser?> getCurrentUser() async {
    userReads++;
    return pendingUser?.future ?? Future.value(OldPrivyUser());
  }

  @override
  Future<String?> getAccessToken({privy_sdk.PrivyUser? cachedUser}) async =>
      'test-privy-access-token';
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Privy call: ${invocation.memberName}');
}

class OldPrivyUser implements privy_sdk.PrivyUser {
  @override
  String get id => 'old-privy-user';
  @override
  List<privy_sdk.EmbeddedSolanaWallet> get embeddedSolanaWallets => [];
  @override
  List<privy_sdk.LinkedAccounts> get linkedAccounts => [];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected old-user call');
}

class NoEmbeddedWallet implements PrivyWalletManager {
  int calls = 0;
  @override
  Future<WalletInfo?> getOrCreateWallet() async {
    calls++;
    throw StateError('An outside wallet must not create an embedded wallet');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected embedded call');
}

class MemorySessions implements AuthSessionManager {
  AuthSession? saved;
  int cleared = 0;
  final saves = <AuthSession>[];
  @override
  Future<AuthSession?> loadSession({bool includeExpired = false}) async {
    final session = saved;
    if (!includeExpired && session != null && !session.isValid) {
      await clearSession();
      return null;
    }
    return session;
  }

  @override
  Future<String?> getWalletAddress() async => embeddedAddress;
  @override
  Future<void> saveSession(AuthSession session) async {
    saves.add(session);
    saved = session;
  }

  @override
  Future<void> clearSession() async {
    cleared++;
    saved = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected session call');
}

class FakeMwa extends MwaWalletService {
  FakeMwa() : super(LoggerService());
  String? current;
  String? savedAddress;
  bool cancelled = false;
  bool restoreAllowed = true;
  @override
  bool get isAvailable => true;
  @override
  String? get connectedPublicKey => current;
  @override
  Future<MwaConnectionResult> connectWallet() async {
    if (cancelled) {
      return MwaConnectionResult.failure('Wallet connection cancelled.');
    }
    current = savedAddress = address;
    return MwaConnectionResult.success(
      publicKey: address,
      authToken: 'wallet-authorization',
      accountLabel: 'Seeker wallet',
    );
  }

  @override
  Future<bool> restoreConnection({required String expectedAddress}) async {
    if (!restoreAllowed || savedAddress != expectedAddress) return false;
    current = savedAddress;
    return true;
  }

  @override
  Future<void> disconnect() async {
    current = savedAddress = null;
  }
}

class FakePhoenix implements PhoenixAuthService {
  int authentications = 0;
  int clears = 0;
  bool rejectSignature = false;
  String? authenticatedAddress;
  bool? usedMwa;
  Completer<PhoenixSession>? pending;
  @override
  Future<PhoenixSession> authenticate({
    required String walletAddress,
    required bool usesMwa,
  }) async {
    authentications++;
    authenticatedAddress = walletAddress;
    usedMwa = usesMwa;
    if (rejectSignature) {
      throw const PhoenixAuthException('Signature declined.');
    }
    return pending?.future ??
        Future.value(
          PhoenixSession(
            accessToken: 'real-phoenix-session',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
  }

  @override
  Future<void> clearStoredSession() async {
    clears++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Phoenix call: ${invocation.memberName}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePrivy privy;
  late NoEmbeddedWallet embedded;
  late MemorySessions sessions;
  late FakeMwa mwa;
  late FakePhoenix phoenix;
  late ProviderContainer container;

  setUp(() {
    privy = FakePrivy();
    embedded = NoEmbeddedWallet();
    sessions = MemorySessions();
    mwa = FakeMwa();
    phoenix = FakePhoenix();
    container = ProviderContainer(
      overrides: [
        privySdkServiceProvider.overrideWithValue(privy),
        privyWalletManagerProvider.overrideWithValue(embedded),
        authSessionManagerProvider.overrideWithValue(sessions),
        mwaWalletServiceProvider.overrideWithValue(mwa),
        phoenixAuthServiceProvider.overrideWithValue(phoenix),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<ClientAuthNotifier> initialize() async {
    final notifier = container.read(clientAuthProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    return notifier;
  }

  test(
    'wallet login verifies Phoenix nonce and never manufactures a Privy token',
    () async {
      final notifier = await initialize();
      await notifier.signInWithWallet();
      final auth = container.read(clientAuthProvider);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.walletAddress, address);
      expect(auth.isExternalWallet, isTrue);
      expect(auth.session!.accessToken, isEmpty);
      expect(auth.session!.isValid, isTrue);
      expect(phoenix.authentications, 1);
      expect(phoenix.authenticatedAddress, address);
      expect(phoenix.usedMwa, isTrue);
      expect(embedded.calls, 0);
      expect(privy.authChecks, 1); // Initial signed-out check only.
      expect(
        AuthSession.fromJson(auth.session!.toJson()).isExternalWallet,
        isTrue,
      );
    },
  );

  test(
    'external session restores before Privy and preserves its account',
    () async {
      sessions.saved = externalSession();
      mwa.savedAddress = address;
      await initialize();
      expect(container.read(clientAuthProvider).walletAddress, address);
      expect(container.read(clientAuthProvider).isExternalWallet, isTrue);
      expect(privy.authChecks, 0);
      expect(embedded.calls, 0);
      expect(mwa.connectedPublicKey, address);
    },
  );

  test(
    'missing external authorization signs out without converting to Privy',
    () async {
      sessions.saved = externalSession();
      mwa.restoreAllowed = false;
      await initialize();
      expect(container.read(clientAuthProvider).isAuthenticated, isFalse);
      expect(sessions.saved, isNull);
      expect(privy.authChecks, 0);
      expect(embedded.calls, 0);
      expect(phoenix.clears, 1);
    },
  );

  test(
    'expired MWA cannot restore an older authenticated Privy identity',
    () async {
      sessions.saved = externalSession().copyWith(
        expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );
      mwa.savedAddress = address;
      privy.authenticated = true;
      await initialize();
      final auth = container.read(clientAuthProvider);
      expect(auth.state, AuthState.unauthenticated);
      expect(auth.session, isNull);
      expect(sessions.saved, isNull);
      expect(embedded.calls, 0);
      expect(privy.authChecks, 0);
      expect(privy.userReads, 0);
      expect(mwa.current, isNull);
    },
  );

  Future<ClientAuthNotifier> embeddedWithPendingRefresh() async {
    sessions.saved = AuthSession(
      accessToken: 'test-old-privy-session',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
      user: User(
        id: 'old-privy-user',
        email: 'old@example.test',
        walletAddress: embeddedAddress,
        createdAt: DateTime.now(),
      ),
    );
    privy.authenticated = true;
    return initialize();
  }

  test(
    'deferred embedded refresh cannot persist or authenticate after logout',
    () async {
      final notifier = await embeddedWithPendingRefresh();
      final pending = Completer<privy_sdk.PrivyUser?>();
      privy.pendingUser = pending;
      final refresh = notifier.refreshSession();
      while (privy.userReads == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await notifier.signOut();
      pending.complete(OldPrivyUser());
      await refresh;
      expect(
        container.read(clientAuthProvider).state,
        AuthState.unauthenticated,
      );
      expect(container.read(clientAuthProvider).session, isNull);
      expect(sessions.saved, isNull);
      expect(sessions.saves, isEmpty);
      expect(embedded.calls, 0);
    },
  );

  test(
    'deferred embedded refresh cannot overwrite a new MWA session',
    () async {
      final notifier = await embeddedWithPendingRefresh();
      final pending = Completer<privy_sdk.PrivyUser?>();
      privy.pendingUser = pending;
      final refresh = notifier.refreshSession();
      while (privy.userReads == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await notifier.signOut();
      await notifier.signInWithWallet();
      final saveCount = sessions.saves.length;
      pending.complete(OldPrivyUser());
      await refresh;
      final auth = container.read(clientAuthProvider);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.isExternalWallet, isTrue);
      expect(auth.walletAddress, address);
      expect(sessions.saved!.isExternalWallet, isTrue);
      expect(sessions.saves.length, saveCount);
      expect(mwa.current, address);
      expect(embedded.calls, 0);
    },
  );

  test(
    'a stale embedded refresh error cannot clear a new MWA session',
    () async {
      final notifier = await embeddedWithPendingRefresh();
      final pending = Completer<privy_sdk.PrivyUser?>();
      privy.pendingUser = pending;
      final refresh = notifier.refreshSession();
      while (privy.userReads == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await notifier.signOut();
      await notifier.signInWithWallet();
      pending.completeError(StateError('Old SDK request failed'));
      await refresh;
      expect(container.read(clientAuthProvider).isExternalWallet, isTrue);
      expect(sessions.saved!.isExternalWallet, isTrue);
      expect(mwa.current, address);
    },
  );

  test(
    'cancelling wallet connection never authenticates or saves a session',
    () async {
      final notifier = await initialize();
      mwa.cancelled = true;
      await notifier.signInWithWallet();
      expect(container.read(clientAuthProvider).isAuthenticated, isFalse);
      expect(sessions.saved, isNull);
      expect(phoenix.authentications, 0);
      expect(mwa.current, isNull);
    },
  );

  test(
    'declining the signed nonce clears connection and leaves app signed out',
    () async {
      final notifier = await initialize();
      phoenix.rejectSignature = true;
      await notifier.signInWithWallet();
      expect(container.read(clientAuthProvider).state, AuthState.error);
      expect(container.read(clientAuthProvider).session, isNull);
      expect(sessions.saved, isNull);
      expect(mwa.current, isNull);
      expect(embedded.calls, 0);
    },
  );

  test('refreshing external session cannot recreate a Privy wallet', () async {
    sessions.saved = externalSession();
    mwa.savedAddress = address;
    final notifier = await initialize();
    await notifier.refreshSession();
    expect(container.read(clientAuthProvider).walletAddress, address);
    expect(privy.authChecks, 0);
    expect(embedded.calls, 0);
  });

  test(
    'logout clears MWA, Phoenix and local session even if Privy fails',
    () async {
      sessions.saved = externalSession();
      mwa.savedAddress = address;
      final notifier = await initialize();
      privy.logoutFails = true;
      await notifier.signOut();
      expect(
        container.read(clientAuthProvider).state,
        AuthState.unauthenticated,
      );
      expect(container.read(clientAuthProvider).session, isNull);
      expect(sessions.saved, isNull);
      expect(mwa.current, isNull);
      expect(phoenix.clears, 1);
    },
  );

  test(
    'switching to MWA logs out old Privy identity before persisting external session',
    () async {
      final notifier = await initialize();
      privy.authenticated = true;
      await notifier.signInWithWallet();
      expect(privy.logouts, 1);
      expect(privy.authenticated, isFalse);
      expect(container.read(clientAuthProvider).isExternalWallet, isTrue);
    },
  );

  test('a stale failed login cannot clear a newer wallet session', () async {
    final notifier = await initialize();
    final old = Completer<PhoenixSession>();
    phoenix.pending = old;
    final oldLogin = notifier.signInWithWallet();
    while (phoenix.authentications == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await notifier.signOut();
    phoenix.pending = null;
    await notifier.signInWithWallet();
    old.completeError(const PhoenixAuthException('Old approval cancelled'));
    await oldLogin;
    expect(container.read(clientAuthProvider).isAuthenticated, isTrue);
    expect(container.read(clientAuthProvider).walletAddress, address);
    expect(sessions.saved, isNotNull);
    expect(mwa.current, address);
  });

  test('a delayed login cannot resurrect an account after logout', () async {
    final notifier = await initialize();
    phoenix.pending = Completer<PhoenixSession>();
    final login = notifier.signInWithWallet();
    while (phoenix.authentications == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await notifier.signOut();
    phoenix.pending!.complete(
      PhoenixSession(
        accessToken: 'signed-session',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    await login;
    expect(container.read(clientAuthProvider).state, AuthState.unauthenticated);
    expect(sessions.saved, isNull);
    expect(mwa.current, isNull);
  });
}
