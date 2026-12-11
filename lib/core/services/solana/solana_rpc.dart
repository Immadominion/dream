import 'package:solana/dto.dart' show SignatureStatus;
import 'package:solana/solana.dart' show RpcClient;

import '../../constants/app_constants.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Solana JSON-RPC.
//
// Every call goes through dream-server's proxy (`POST /v1/rpc`), which holds
// the RPC provider key. No key and no websocket ever ship in the app:
// confirmations are polled over HTTP with getSignatureStatuses.
// ─────────────────────────────────────────────────────────────────────────────

/// The methods the proxy forwards. A call outside this list is refused by
/// the server, so the app only uses these (checked in tests).
const Set<String> kRpcProxyAllowedMethods = {
  'getAccountInfo',
  'getBalance',
  'getBlockHeight',
  'getEpochInfo',
  'getFeeForMessage',
  'getHealth',
  'getLatestBlockhash',
  'getMinimumBalanceForRentExemption',
  'getMultipleAccounts',
  'getRecentPrioritizationFees',
  'getSignatureStatuses',
  'getSignaturesForAddress',
  'getSlot',
  'getTokenAccountBalance',
  'getTokenAccountsByOwner',
  'getTokenSupply',
  'getTransaction',
  'getVersion',
  'isBlockhashValid',
  'sendTransaction',
  'simulateTransaction',
  'getPriorityFeeEstimate',
  'getAsset',
  'getAssetsByOwner',
};

/// The methods the app itself calls, directly or through a package helper.
/// Kept next to the allowlist so a new call has to be listed here too.
const Set<String> kRpcMethodsUsedByApp = {
  'getAccountInfo', // destination check, ATA check, wallet names
  'getBalance', // SOL balance
  'getLatestBlockhash', // every transaction
  'getSignatureStatuses', // confirmation polling
  'getTokenAccountBalance', // Phoenix withdraw plan
  'getTokenAccountsByOwner', // USDC balance
  'sendTransaction', // every transaction
  'simulateTransaction', // Phoenix withdraw dry run
};

/// A new RPC client that talks to the proxy.
RpcClient createSolanaRpcClient({
  Duration timeout = const Duration(seconds: 30),
}) => RpcClient(AppConstants.solanaRpcProxyUrl, timeout: timeout);

/// The transaction landed but failed on-chain.
class TransactionFailedException implements Exception {
  final String signature;
  final Object? error;

  const TransactionFailedException(this.signature, this.error);

  @override
  String toString() => 'Transaction failed on-chain: $error';
}

/// No status within the time allowed. The transaction may still land.
class TransactionNotConfirmedException implements Exception {
  final String signature;

  const TransactionNotConfirmedException(this.signature);

  @override
  String toString() => 'Transaction not confirmed in time';
}

/// Polls getSignatureStatuses until [signature] has a status.
///
/// Throws [TransactionFailedException] if it failed on-chain and
/// [TransactionNotConfirmedException] after [maxAttempts] polls. A failed
/// poll (network) counts as an attempt and is tried again.
Future<void> waitForSignature(
  RpcClient rpc,
  String signature, {
  int maxAttempts = 30,
  Duration interval = const Duration(seconds: 1),
  bool waitFirst = false,
}) async {
  for (var attempt = 0; attempt < maxAttempts; attempt++) {
    if (waitFirst || attempt > 0) await Future<void>.delayed(interval);
    final SignatureStatus? status;
    try {
      final statuses = await rpc.getSignatureStatuses([signature]);
      status = statuses.value.isNotEmpty ? statuses.value.first : null;
    } catch (_) {
      continue;
    }
    if (status == null) continue;
    if (status.err != null) {
      throw TransactionFailedException(signature, status.err);
    }
    return; // it has a confirmation status (processed or later)
  }
  throw TransactionNotConfirmedException(signature);
}
