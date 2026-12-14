import 'dart:io';

import 'package:dream/core/constants/app_constants.dart';
import 'package:dream/core/models/phoenix/phoenix_models.dart';
import 'package:dream/core/navigation/app_router.dart';
import 'package:dream/core/providers/auth/client_auth_provider.dart';
import 'package:dream/core/services/phoenix/phoenix_trader_service.dart';
import 'package:dream/core/services/phoenix/phoenix_websocket_service.dart';
import 'package:dream/core/widgets/session_manager.dart';
import 'package:dream/shared/models/user.dart';
import 'package:dream/shared/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _wallet = '7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU';

class _ControlledAuth extends ClientAuthNotifier {
  _ControlledAuth({this.initiallySignedIn = true});
  final bool initiallySignedIn;

  AuthStateData get signedIn => AuthStateData(
    state: AuthState.authenticated,
    isInitialized: true,
    session: AuthSession(
      authSource: AuthSource.mwa,
      accessToken: '',
      walletState: WalletState.connected,
      expiresAt: DateTime.now().add(const Duration(days: 1)),
      user: User(
        id: _wallet,
        email: _wallet,
        walletAddress: _wallet,
        createdAt: DateTime.now(),
      ),
    ),
  );

  @override
  AuthStateData build() => initiallySignedIn
      ? signedIn
      : const AuthStateData(
          state: AuthState.unauthenticated,
          isInitialized: true,
        );
  void completeLogin() => state = signedIn;
}

/// A fresh wallet has no Phoenix trader account. It must still reach research
/// and practice without an invite API, account creation or a transaction.
class _NoTraderAccount implements PhoenixTraderService {
  int reads = 0;
  int registrations = 0;
  @override
  Future<PhoenixTraderState> fetchTraderState(String authority) async {
    reads++;
    return PhoenixTraderState(
      authority: authority,
      collateral: 0,
      availableMargin: 0,
      unrealizedPnl: 0,
      equity: 0,
      riskTier: 0,
      positions: const [],
      openOrders: const [],
      updatedAt: DateTime.now(),
      isRegistered: false,
    );
  }

  @override
  Future<String?> activateAccount(String authority, String inviteCode) async {
    registrations++;
    throw StateError('No activation should occur');
  }

  @override
  Future<String?> activateWithReferral(
    String authority,
    String referralCode,
  ) async {
    registrations++;
    throw StateError('No activation should occur');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected trader operation ${invocation.memberName}');
}

class _QuietWebSocket implements PhoenixWebSocketService {
  int reconnects = 0;
  @override
  Future<void> forceReconnectIfNeeded() async {
    reconnects++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected websocket operation');
}

Widget _app(
  ProviderContainer container,
  GoRouter router, {
  bool manageSession = false,
}) {
  final material = MaterialApp.router(routerConfig: router);
  return UncontrolledProviderScope(
    container: container,
    child: ScreenUtilInit(
      designSize: const Size(393, 852),
      builder: (context, child) =>
          manageSession ? SessionManager(child: material) : material,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory storage;
  const linksMessages = MethodChannel('com.llfbandit.app_links/messages');
  const linksEvents = MethodChannel('com.llfbandit.app_links/events');

  setUpAll(() async {
    storage = await Directory.systemTemp.createTemp(
      'dream-public-account-test-',
    );
    Hive.init(storage.path);
    SharedPreferences.setMockInitialValues({
      StorageService.isFirstLaunchKey: false,
    });
    await StorageService.initialize();
  });
  tearDownAll(() async {
    await Hive.close();
    await storage.delete(recursive: true);
  });
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(linksMessages, (_) async => null);
    messenger.setMockMethodCallHandler(linksEvents, (_) async => null);
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(linksMessages, null);
    messenger.setMockMethodCallHandler(linksEvents, null);
  });

  testWidgets(
    'authenticated fresh wallet leaves real splash for home without account gate',
    (tester) async {
      final trader = _NoTraderAccount();
      final container = ProviderContainer(
        overrides: [
          clientAuthProvider.overrideWith(_ControlledAuth.new),
          phoenixTraderServiceProvider.overrideWithValue(trader),
        ],
      );
      final actualRouter = container.read(appRouterProvider);
      final actualRoutes = actualRouter.configuration.routes
          .whereType<GoRoute>();
      final splash = actualRoutes.firstWhere((r) => r.path == AppRoutes.splash);
      final legacy = actualRoutes.firstWhere((r) => r.path == '/activate');
      final router = GoRouter(
        initialLocation: AppRoutes.splash,
        routes: [
          splash,
          legacy,
          GoRoute(
            path: AppRoutes.home,
            builder: (_, _) =>
                const Scaffold(body: Text('Markets and practice')),
          ),
          GoRoute(
            path: AppRoutes.onboarding,
            builder: (_, _) => const Scaffold(body: Text('Onboarding')),
          ),
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) => const Scaffold(body: Text('Login')),
          ),
        ],
      );
      await tester.pumpWidget(_app(container, router));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);
      expect(find.text('Markets and practice'), findsOneWidget);
      expect(trader.reads, 0);
      expect(trader.registrations, 0);
      router.go('/activate');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.home);
      expect(find.textContaining('invite'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      actualRouter.dispose();
      container.dispose();
    },
  );

  testWidgets(
    'fresh login and app resume do not redirect research to an invite gate',
    (tester) async {
      final trader = _NoTraderAccount();
      final ws = _QuietWebSocket();
      final router = GoRouter(
        initialLocation: '/research',
        routes: [
          GoRoute(
            path: '/research',
            builder: (_, _) => const Scaffold(body: Text('Wallet research')),
          ),
          GoRoute(
            path: '/activate',
            builder: (_, _) =>
                const Scaffold(body: Text('Obsolete invite gate')),
          ),
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) => const Scaffold(body: Text('Login')),
          ),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          clientAuthProvider.overrideWith(
            () => _ControlledAuth(initiallySignedIn: false),
          ),
          appRouterProvider.overrideWithValue(router),
          phoenixTraderServiceProvider.overrideWithValue(trader),
          phoenixWebSocketServiceProvider.overrideWithValue(ws),
        ],
      );
      await tester.pumpWidget(_app(container, router, manageSession: true));
      await tester.pump();
      (container.read(clientAuthProvider.notifier) as _ControlledAuth)
          .completeLogin();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/research');
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.paused,
      );
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/research');
      expect(find.text('Wallet research'), findsOneWidget);
      expect(find.text('Obsolete invite gate'), findsNothing);
      expect(trader.reads, 0);
      expect(trader.registrations, 0);
      expect(ws.reconnects, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
    },
  );
}
