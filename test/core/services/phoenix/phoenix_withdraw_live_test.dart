// Live dry run of the Phoenix withdrawal against mainnet. Nothing is signed or
// sent: it plans and simulates a withdrawal for a public wallet.
//
//   PHOENIX_DRY_RUN_WALLET=<address> flutter test \
//     test/core/services/phoenix/phoenix_withdraw_live_test.dart
@Tags(['live'])
library;

import 'dart:io';

import 'package:dream/core/services/logger_service.dart';
import 'package:dream/core/services/phoenix/phoenix_collateral_service.dart';
import 'package:dream/core/services/solana/solana_transaction_service.dart';
import 'package:dream/core/services/wallet/mwa_wallet_service.dart';
import 'package:dream/core/services/wallet/privy_wallet_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

class _Unused implements PrivyWalletManager, SolanaTransactionService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('not used in a dry run');
}

void main() {
  final wallet = Platform.environment['PHOENIX_DRY_RUN_WALLET'] ?? '';
  final to = Platform.environment['PHOENIX_DRY_RUN_TO'];
  final amount =
      double.tryParse(Platform.environment['PHOENIX_DRY_RUN_AMOUNT'] ?? '');

  test('plans and simulates a withdrawal', () async {
    dotenv.loadFromString(envString: File('.env').readAsStringSync());
    final logger = LoggerService();
    final service = PhoenixCollateralService(
      logger: logger,
      privyWallet: _Unused(),
      mwaService: MwaWalletService(logger),
      solanaTransactionService: _Unused(),
    );

    final plan = await service.fetchWithdrawable(wallet);
    // ignore: avoid_print
    print(
      'registered=${plan.registered} cross=${plan.crossWithdrawable} '
      'idle=${plan.idleAccounts.length}/${plan.idleTotal} '
      'inTrades=${plan.inOpenTrades} max=${plan.maxWithdraw}',
    );
    if (plan.maxWithdraw <= 0) return;

    final result = await service.withdrawUsdc(
      authority: wallet,
      amountUsdc: amount ?? plan.maxWithdraw,
      toAddress: to,
      dryRun: true,
    );
    // ignore: avoid_print
    print(
      'success=${result.success} withdrawn=${result.withdrawnUsdc} '
      'received=${result.receivedUsdc} to=${result.sentTo} '
      'error=${result.error}',
    );
    expect(result.success, isTrue, reason: result.error);
  }, skip: wallet.isEmpty ? 'set PHOENIX_DRY_RUN_WALLET' : false);
}
