import 'package:dream/features/intelligence/models/intelligence_models.dart';
import 'package:dream/features/intelligence/presentation/widgets/copy_settings_sheet.dart';
import 'package:dream/features/intelligence/data/smart_copy_fixtures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'smart_copy_harness.dart';

void main() {
  group('copy amount', () {
    test('empty or not a number', () {
      expect(copyAmountProblem(''), 'Enter an amount');
      expect(copyAmountProblem('  '), 'Enter an amount');
      expect(copyAmountProblem('.'), 'Enter an amount');
      expect(copyAmountProblem('1.2.3'), 'Enter an amount');
      expect(copyAmountProblem('12.345'), 'Enter an amount');
    });

    test('\$1 to \$1,000', () {
      expect(copyAmountProblem('0'), '\$1 minimum');
      expect(copyAmountProblem('.5'), '\$1 minimum');
      expect(copyAmountProblem('1'), isNull);
      expect(copyAmountProblem('1000'), isNull);
      expect(copyAmountProblem('1000.01'), '\$1,000 maximum');
      expect(parseCopyAmount('49.5'), 49.5);
    });

    test('settings are kept inside the server limits', () {
      final c = const CopySettings(
        copyUSDC: 5000,
        maxSlippage: 0.05,
        stopLossRatio: 0.95,
      ).clamped();
      expect(c.copyUSDC, CopyLimits.maxCopyUsd);
      expect(c.maxSlippage, CopyLimits.maxSlippage);
      expect(c.stopLossRatio, CopyLimits.maxStopLoss);

      final low = const CopySettings(
        copyUSDC: 0.2,
        maxSlippage: 0,
        stopLossRatio: 0,
      ).clamped();
      expect(low.copyUSDC, CopyLimits.minCopyUsd);
      expect(low.maxSlippage, CopyLimits.minSlippage);
      expect(low.stopLossRatio, CopyLimits.minStopLoss);
    });
  });

  group('copy sheet', () {
    Future<List<CopySettings>> pumpSheet(WidgetTester tester) async {
      final confirmed = <CopySettings>[];
      await pumpSmartCopy(
        tester,
        Scaffold(
          body: CopySettingsSheet(
            leader: const LeaderProfile(
              address: FixtureWallets.tunde,
              label: 'Tunde',
            ),
            initial: const CopySettings(),
            onConfirm: confirmed.add,
          ),
        ),
      );
      return confirmed;
    }

    testWidgets('confirm is off while the amount is empty or too big', (
      tester,
    ) async {
      final confirmed = await pumpSheet(tester);
      expect(find.text(CopyLimits.worstCase, findRichText: true), findsNothing);
      expect(find.textContaining(CopyLimits.worstCase), findsOneWidget);

      final field = find.byType(TextField);
      await tester.enterText(field, '');
      await settle(tester);
      final empty = find.text('Enter an amount');
      expect(empty, findsOneWidget);
      await tester.ensureVisible(empty);
      await tester.tap(empty);
      await settle(tester);
      expect(confirmed, isEmpty);

      await tester.enterText(field, '2500');
      await settle(tester);
      expect(find.text('\$1,000 maximum'), findsOneWidget);

      await tester.enterText(field, '75');
      await settle(tester);
      final copy = find.text('Copy Tunde');
      await tester.ensureVisible(copy);
      await tester.tap(copy);
      await settle(tester);
      expect(confirmed.single.copyUSDC, 75);
      expect(confirmed.single.maxSlippage, lessThanOrEqualTo(0.02));
    });
  });
}
