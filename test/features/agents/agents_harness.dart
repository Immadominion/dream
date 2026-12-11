import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:dream/core/providers/auth/client_auth_provider.dart';
import 'package:dream/core/providers/phoenix/phoenix_auth_provider.dart';
import 'package:dream/core/providers/solana/wallet_name_provider.dart';
import 'package:dream/core/theme/app_theme.dart';
import 'package:dream/features/agents/data/agent_fixtures.dart';
import 'package:dream/features/agents/models/agent_models.dart';
import 'package:dream/features/agents/presentation/pages/agent_page.dart';
import 'package:dream/features/agents/presentation/pages/shadow_page.dart';
import 'package:dream/features/agents/providers/agents_providers.dart';
import 'package:dream/features/agents/services/agents_service.dart';
import 'package:dream/features/intelligence/models/intelligence_models.dart';
import 'package:dream/features/intelligence/providers/copy_trading_provider.dart';
import 'package:dream/features/intelligence/data/smart_copy_fixtures.dart';
import 'package:dream/features/intelligence/services/smart_copy_service.dart';

import '../intelligence/smart_copy_harness.dart' show SignedOut, settle;

export '../intelligence/smart_copy_harness.dart' show settle;

/// The clock every agents test runs at.
final kAgentsTestNow = DateTime.utc(2026, 12, 11, 12);

/// Copy trading with set leaders and credits, and no network.
class FakeCopying extends CopyTradingNotifier {
  FakeCopying({this.following = const [], this.points = 0, this.known = true});

  final List<FollowedLeader> following;
  final int points;
  final bool known;

  @override
  CopyTradingState build() => CopyTradingState(
    following: following,
    points: points,
    pointsLoaded: known,
  );

  @override
  Future<void> refreshFollowed() async {}
}

/// Phoenix auth that never talks to anything.
class FakePhoenix extends PhoenixAuthNotifier {
  FakePhoenix({this.external = false});

  final bool external;

  @override
  PhoenixAuthState build() => PhoenixAuthState(
    status: PhoenixAuthStatus.unauthenticated,
    walletMode: external
        ? PhoenixWalletMode.external
        : PhoenixWalletMode.embedded,
  );
}

/// A source that only says no: for the server side of a backend in tests
/// that must not reach it, and for error paths.
class FailingAgentsSource implements AgentsSource {
  FailingAgentsSource([this.code = AgentErrorCode.network]);

  AgentErrorCode code;
  int calls = 0;

  Never _fail() {
    calls++;
    throw AgentsApiException.of(code);
  }

  @override
  bool get isSample => false;
  @override
  Future<List<RosterAgent>> fetchRoster() async => _fail();
  @override
  Future<List<Agent>> fetchAgents() async => _fail();
  @override
  Future<Agent> hire(HireRequest request) async => _fail();
  @override
  Future<Agent> update(String id, AgentUpdate update) async => _fail();
  @override
  Future<Agent> pause(String id) async => _fail();
  @override
  Future<Agent> resume(String id) async => _fail();
  @override
  Future<Agent> stop(String id) async => _fail();
  @override
  Future<List<AgentEvent>> fetchEvents(
    String agentId, {
    DateTime? before,
    int limit = 50,
  }) async => _fail();
  @override
  Future<AgentEvent> answerProposal(
    String agentId,
    String eventId, {
    required bool approve,
  }) async => _fail();
}

SampleAgentsSource sampleAgents({bool seeded = true}) => SampleAgentsSource(
  latency: Duration.zero,
  seeded: seeded,
  now: kAgentsTestNow,
);

/// A leader copied through Shadow.
FollowedLeader followedLeader({bool paused = false}) => FollowedLeader(
  leader: const LeaderProfile(
    address: 'BmQ3ZtUjvA9ZcMh8u9oN7d1HpP9tUo3cJxK1fP7cXyZa',
    label: 'Mango Mike',
  ),
  settings: const CopySettings(copyUSDC: 25),
  isPaused: paused,
  followedAt: kAgentsTestNow.subtract(const Duration(days: 3)),
);

/// Every override the agents screens need, with no network.
List<Override> overridesFor({
  AgentsSource? source,
  AgentsBackend? backend,
  List<FollowedLeader> following = const [],
  int credits = 3,
  bool creditsKnown = true,
  bool externalWallet = false,
  Future<bool> Function()? delegate,
}) => [
  agentsBackendProvider.overrideWithValue(
    backend ??
        AgentsBackend(
          server: FailingAgentsSource(),
          sample: source ?? sampleAgents(),
          forceSample: true,
        ),
  ),
  agentsClockProvider.overrideWithValue(() => kAgentsTestNow),
  agentDelegationProvider.overrideWithValue(delegate ?? () async => true),
  copyTradingProvider.overrideWith(
    () =>
        FakeCopying(following: following, points: credits, known: creditsKnown),
  ),
  phoenixAuthProvider.overrideWith(() => FakePhoenix(external: externalWallet)),
  clientAuthProvider.overrideWith(SignedOut.new),
  walletNameProvider.overrideWith((ref, address) async => null),
  smartCopySourceProvider.overrideWithValue(
    FixtureSmartCopySource(latency: Duration.zero),
  ),
];

/// Phone-sized surface, the app's theme, and a router with the agents
/// routes so pushes land.
Future<void> pumpAgents(
  WidgetTester tester,
  Widget home, {
  List<Override>? overrides,
  ThemeData? theme,

  /// A phone this many screens tall, with the same scale, so a long page
  /// can be checked without scrolling.
  double tall = 1,

  /// A real phone instead (then [tall] is ignored), with its system bars.
  Size? physicalSize,
  double pixelRatio = 3,
  FakeViewPadding? padding,
}) async {
  tester.view.physicalSize = physicalSize ?? Size(1080, 2340 * tall);
  tester.view.devicePixelRatio = pixelRatio;
  if (padding != null) tester.view.padding = padding;
  addTearDown(tester.view.reset);
  if (physicalSize != null) tall = 1;

  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(path: ShadowPage.route, builder: (_, _) => const ShadowPage()),
      GoRoute(
        path: AgentPage.route,
        builder: (_, state) => AgentPage(
          agentId: state.pathParameters['id'] ?? '',
          initial: state.extra is Agent ? state.extra as Agent : null,
        ),
      ),
    ],
  );
  addTearDown(router.dispose);

  // The Icons8 animations loop. With animations off they hold their last
  // frame, so pumpAndSettle can settle (and the reduced-motion path is used).
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides ?? overridesFor(),
      child: ScreenUtilInit(
        designSize: Size(375, 812 * tall),
        // As in main.dart.
        minTextAdapt: true,
        splitScreenMode: true,
        builder: (context, _) => MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: theme ?? AppTheme.darkTheme,
          routerConfig: router,
        ),
      ),
    ),
  );
  await settle(tester);
}
