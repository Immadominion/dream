import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dream/features/intelligence/data/smart_copy_fixtures.dart';
import 'package:dream/features/intelligence/models/copy_signal.dart';
import 'package:dream/features/intelligence/models/intelligence_models.dart';
import 'package:dream/features/intelligence/models/smart_copy_models.dart';
import 'package:dream/features/intelligence/presentation/pages/smart_discover_page.dart';
import 'package:dream/features/intelligence/presentation/pages/trader_report_page.dart';
import 'package:dream/features/intelligence/presentation/widgets/before_you_copy_panel.dart';
import 'package:dream/features/intelligence/presentation/widgets/copy_settings_sheet.dart';
import 'package:dream/features/intelligence/utils/smart_copy_format.dart';

import 'smart_copy_harness.dart';

void main() {
  group('Find traders', () {
    testWidgets('lists people first, hides bots until asked', (tester) async {
      await pumpSmartCopy(tester, const SmartDiscoverPage());

      expect(find.text('Find traders'), findsOneWidget);
      expect(find.text('Kofi'), findsOneWidget);
      expect(find.text('Show 3 bots'), findsOneWidget);
      // The top bot by 7d PnL would be first if it were shown.
      expect(find.text(scShortAddress(FixtureWallets.makerBot)), findsNothing);

      await tester.tap(find.text('Show 3 bots'));
      await settle(tester);
      expect(find.text('Hide 3 bots'), findsOneWidget);
      expect(
        find.text(scShortAddress(FixtureWallets.makerBot)),
        findsOneWidget,
      );
      expect(find.text('Bot'), findsWidgets);
    });

    testWidgets('broadcasters keep their badge; sort changes order', (
      tester,
    ) async {
      await pumpSmartCopy(tester, const SmartDiscoverPage());
      expect(find.text('Broadcaster'), findsWidgets);

      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('Kofi'), lessThan(top('Ada Swings')));

      await tester.tap(find.text('Win rate'));
      await settle(tester);
      expect(find.text('Kofi'), findsOneWidget);
    });

    testWidgets('Seeker owners carry a badge and can be filtered on', (
      tester,
    ) async {
      await pumpSmartCopy(tester, const SmartDiscoverPage());
      expect(find.text('Seeker'), findsWidgets);
      expect(find.text('Ada Swings'), findsOneWidget);

      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Only Seeker owners',
        ),
      );
      await settle(tester);
      expect(find.text('Kofi'), findsOneWidget);
      expect(find.text('Ada Swings'), findsNothing);
    });

    testWidgets('search narrows the list and says when nothing matches', (
      tester,
    ) async {
      await pumpSmartCopy(tester, const SmartDiscoverPage());
      await tester.enterText(find.byType(TextField), 'zzzz');
      await settle(tester);
      expect(find.text('No matches'), findsOneWidget);
    });
  });

  group('Report card', () {
    testWidgets('a person: record, spot, the read, attribution', (
      tester,
    ) async {
      await pumpSmartCopy(
        tester,
        const TraderReportPage(
          address: FixtureWallets.kofi,
          seed: IntelTrader(
            address: FixtureWallets.kofi,
            label: 'Kofi',
            source: TraderSource.broadcaster,
          ),
        ),
      );

      expect(find.text('Trades like a person'), findsOneWidget);
      expect(find.text('Broadcaster'), findsOneWidget);
      expect(find.text('Copy Kofi'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Best'.toUpperCase()), 300);
      expect(find.text('JUP'), findsWidgets);
      // The read sits under the record now, not above it.
      await tester.scrollUntilVisible(find.text('THE READ'), 300);
      expect(find.text('THE READ'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(kCoinGeckoAttribution), 300);
      expect(find.text(kCoinGeckoAttribution), findsOneWidget);
    });

    testWidgets('a bot: says so, with reasons, and no spot record', (
      tester,
    ) async {
      await pumpSmartCopy(
        tester,
        const TraderReportPage(address: FixtureWallets.makerBot),
      );
      expect(find.text('Trades like a bot'), findsOneWidget);
      expect(find.text('Hidden in Find traders'), findsOneWidget);
      expect(
        find.text('Holds both sides of SOL and BTC at once'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('No spot trades'), 300);
      expect(find.text('No spot trades'), findsOneWidget);
    });

    testWidgets('an open position expands into the market check', (
      tester,
    ) async {
      await pumpSmartCopy(
        tester,
        const TraderReportPage(address: FixtureWallets.kofi),
      );
      final opener = find.text('Before you copy').first;
      await tester.ensureVisible(opener);
      await tester.pumpAndSettle();
      await tester.tap(opener);
      await settle(tester);
      expect(find.text('Crowded side'), findsOneWidget);
    });
  });

  group('Before you copy', () {
    testWidgets('crowded side is said in words, with the cost per day', (
      tester,
    ) async {
      await pumpSmartCopy(
        tester,
        const Scaffold(
          body: SingleChildScrollView(
            child: BeforeYouCopyPanel(
              targets: [
                CopyCheckTarget(symbol: 'SOL', side: 'long', leaderLeverage: 5),
              ],
              sizeUsd: 50,
            ),
          ),
        ),
      );
      expect(find.text('Crowded side'), findsOneWidget);
      // The cost per day is a stat: who pays, the amount, at what size.
      expect(find.text('YOU PAY A DAY'), findsOneWidget);
      expect(find.text('\$0.15'), findsOneWidget);
      expect(find.text('On your \$50.00'), findsOneWidget);
    });

    testWidgets('not crowded, and the stop fills the slider in one tap', (
      tester,
    ) async {
      await pumpSmartCopy(
        tester,
        Scaffold(
          body: CopySettingsSheet(
            leader: const LeaderProfile(
              address: FixtureWallets.tunde,
              label: 'Tunde',
            ),
            initial: const CopySettings(),
            checkTargets: const [
              CopyCheckTarget(symbol: 'BTC', side: 'short', leaderLeverage: 2),
            ],
            onConfirm: (_) {},
          ),
        ),
      );
      expect(find.text('Not crowded'), findsOneWidget);

      final use = find.textContaining(RegExp(r'^Use \d'));
      await tester.ensureVisible(use);
      await tester.tap(use);
      await settle(tester);
      expect(find.text('Set'), findsOneWidget);
      expect(find.text('4%'), findsOneWidget);
    });

    testWidgets('an alert opens the sheet filled in for that trade', (
      tester,
    ) async {
      const signal = CopySignal(
        leader: FixtureWallets.kofi,
        symbol: 'SOL',
        side: 'long',
        leverage: 5,
        label: 'Kofi',
      );
      await pumpSmartCopy(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => CopySettingsSheet.show(
                  context,
                  leader: const LeaderProfile(
                    address: FixtureWallets.kofi,
                    label: 'Kofi',
                  ),
                  signal: signal,
                  onConfirm: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(
        find.textContaining('New trade: ', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Crowded side'), findsOneWidget);
      expect(find.text('Copy Kofi'), findsOneWidget);
    });
  });
  group('Shapes seen on live data', () {
    testWidgets('a seven-figure position, no spot record, no drawdown', (
      tester,
    ) async {
      await pumpSmartCopy(
        tester,
        const TraderReportPage(address: _BigWallet.address),
        source: _BigWallet(),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('EURUSD'), findsOneWidget);
      expect(find.text('+\$137,114'), findsWidgets);
      await tester.scrollUntilVisible(find.text(kCoinGeckoAttribution), 300);
      expect(tester.takeException(), isNull);
    });
  });
}

/// A wallet shaped like the largest live records: one huge FX position,
/// no drawdown field and an empty spot record.
class _BigWallet extends FixtureSmartCopySource {
  _BigWallet() : super(latency: Duration.zero);

  static const address = 'BigWa11etBigWa11etBigWa11etBigWa11etBigWa11';

  @override
  Future<WalletReport> fetchWallet(String address) async =>
      WalletReport.fromJson({
        'address': address,
        'kind': 'person',
        'kindReasons': ['Trades about 49 times a day'],
        'phoenix': {
          'found': true,
          'collateralUsd': 128934.54,
          'uPnlUsd': 137113.71,
          'pnl7dUsd': 116994.4,
          'pnl30dUsd': 219226.66,
          'winRatePct': 97.8,
          'trades30d': 824,
          'openPositions': [
            {
              'symbol': 'EURUSD',
              'side': 'short',
              'sizeUsd': 12969577.57,
              'leverage': 48.6,
              'entryPrice': 1.08893,
              'uPnlUsd': 137113.71,
            },
          ],
        },
        'spot': {
          'found': false,
          'realizedPnlUsd': 0,
          'unrealizedPnlUsd': 0,
          'tokens': 0,
          'best': <Object>[],
          'worst': <Object>[],
          'trades30d': 0,
          'lastTradeAt': null,
        },
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
        'attribution': kCoinGeckoAttribution,
        'read': ['No spot trading record found for this wallet.'],
      });
}
