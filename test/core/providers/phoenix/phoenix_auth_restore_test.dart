import 'dart:async';

import 'package:dream/core/models/phoenix/phoenix_models.dart';
import 'package:dream/core/providers/auth/client_auth_provider.dart';
import 'package:dream/core/providers/phoenix/phoenix_auth_provider.dart';
import 'package:dream/core/services/logger_service.dart';
import 'package:dream/core/services/phoenix/phoenix_auth_service.dart';
import 'package:dream/core/services/wallet/mwa_wallet_service.dart';
import 'package:dream/shared/models/user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _oldWallet = '11111111111111111111111111111111';
const _newWallet = '7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU';

AuthStateData _signedIn(String wallet) => AuthStateData(
  state: AuthState.authenticated,
  isInitialized: true,
  session: AuthSession(
    accessToken: 'test-app-session',
    user: User(
      id: wallet,
      email: '$wallet@example.test',
      walletAddress: wallet,
      createdAt: DateTime.now(),
    ),
    expiresAt: DateTime.now().add(const Duration(days: 1)),
  ),
);

PhoenixSession _jwt(String token) => PhoenixSession(
  accessToken: token,
  expiresAt: DateTime.now().add(const Duration(hours: 1)),
);

class _ControlledAppAuth extends ClientAuthNotifier {
  @override
  AuthStateData build() => _signedIn(_oldWallet);

  void becomeSignedOut() {
    state = const AuthStateData(
      state: AuthState.unauthenticated,
      isInitialized: true,
    );
  }

  void switchWallet() {
    state = _signedIn(_newWallet);
  }
}

class _StoredPhoenixAuth implements PhoenixAuthService {
  Completer<PhoenixSession?>? pendingRestore;
  bool holdNextRestore = false;
  final requestedWallets = <String?>[];
  int clears = 0;

  @override
  Future<PhoenixSession?> getStoredSession({String? walletAddress}) async {
    requestedWallets.add(walletAddress);
    if (holdNextRestore) {
      holdNextRestore = false;
      return pendingRestore!.future;
    }
    return _jwt(
      walletAddress == _newWallet
          ? 'test-new-wallet-jwt'
          : 'test-old-wallet-jwt',
    );
  }

  @override
  Future<void> clearStoredSession() async {
    clears++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Phoenix call ${invocation.memberName}');
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late _StoredPhoenixAuth service;
  late PhoenixAuthNotifier phoenix;
  late _ControlledAppAuth app;

  setUp(() async {
    service = _StoredPhoenixAuth();
    container = ProviderContainer(
      overrides: [
        clientAuthProvider.overrideWith(_ControlledAppAuth.new),
        phoenixAuthServiceProvider.overrideWithValue(service),
        mwaWalletServiceProvider.overrideWithValue(
          MwaWalletService(LoggerService()),
        ),
      ],
    );
    addTearDown(container.dispose);
    phoenix = container.read(phoenixAuthProvider.notifier);
    app = container.read(clientAuthProvider.notifier) as _ControlledAppAuth;
    await _flush();
    expect(
      container.read(phoenixAuthProvider).accessToken,
      'test-old-wallet-jwt',
    );
    service.pendingRestore = Completer<PhoenixSession?>();
    service.holdNextRestore = true;
  });

  test(
    'pending ensureAuthenticated restore cannot revive Phoenix after logout',
    () async {
      final ensuring = phoenix.ensureAuthenticated();
      expect(service.requestedWallets.last, _oldWallet);
      app.becomeSignedOut();
      await _flush();
      expect(
        container.read(phoenixAuthProvider).status,
        PhoenixAuthStatus.unauthenticated,
      );
      expect(service.clears, 1);

      service.pendingRestore!.complete(_jwt('test-stale-restored-jwt'));
      expect(await ensuring, isFalse);
      final state = container.read(phoenixAuthProvider);
      expect(state.status, PhoenixAuthStatus.unauthenticated);
      expect(state.accessToken, isNull);
    },
  );

  test(
    'pending ensureAuthenticated restore cannot replace the next wallet JWT',
    () async {
      final ensuring = phoenix.ensureAuthenticated();
      expect(service.requestedWallets.last, _oldWallet);
      app.switchWallet();
      await _flush();
      expect(
        container.read(phoenixAuthProvider).accessToken,
        'test-new-wallet-jwt',
      );
      expect(service.requestedWallets.last, _newWallet);

      service.pendingRestore!.complete(_jwt('test-stale-restored-jwt'));
      expect(await ensuring, isFalse);
      expect(container.read(clientAuthProvider).walletAddress, _newWallet);
      expect(
        container.read(phoenixAuthProvider).accessToken,
        'test-new-wallet-jwt',
      );
      expect(
        container.read(phoenixAuthProvider).status,
        PhoenixAuthStatus.authenticated,
      );
    },
  );
}
