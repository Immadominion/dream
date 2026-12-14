import 'package:dream/core/models/phoenix/phoenix_models.dart';
import 'package:dream/core/theme/app_theme.dart';
import 'package:dream/features/navigation/providers/bottom_nav_providers.dart';
import 'package:dream/features/positions/presentation/pages/positions_page.dart';
import 'package:dream/features/positions/providers/positions_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

final _newTrader = PhoenixTraderState(
  authority: 'new-wallet',
  collateral: 0,
  availableMargin: 0,
  unrealizedPnl: 0,
  equity: 0,
  riskTier: 0,
  positions: const [],
  openOrders: const [],
  updatedAt: DateTime.utc(2026, 12, 14),
  isRegistered: false,
);

class _NewWalletPositions extends PositionsNotifier {
  @override
  PositionsState build() => PositionsState(traderState: _newTrader);
}

void main() {
  test(
    'missing trader is a new account, not an error or fabricated account',
    () {
      final state = PositionsState(traderState: _newTrader);
      expect(state.isNewAccount, isTrue);
      expect(state.traderState!.isRegistered, isFalse);
      expect(state.positions, isEmpty);
      expect(state.error, isNull);
      expect(state.copyWith(isLoading: true).isNewAccount, isFalse);
      expect(state.copyWith(error: 'offline').isNewAccount, isFalse);
    },
  );

  testWidgets(
    'new wallet can browse markets without an invite or setup action',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [positionsProvider.overrideWith(_NewWalletPositions.new)],
      );
      addTearDown(container.dispose);
      container.read(bottomNavIndexProvider.notifier).setIndex(2);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: ScreenUtilInit(
            designSize: const Size(375, 812),
            builder: (context, _) => MaterialApp(
              theme: AppTheme.darkTheme,
              home: const PositionsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No trading account yet'), findsOneWidget);
      expect(find.textContaining('try agents in practice'), findsOneWidget);
      expect(find.textContaining('invite'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Browse markets'));
      expect(container.read(bottomNavIndexProvider), 0);
    },
  );
}
