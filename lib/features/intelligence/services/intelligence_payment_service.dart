import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solana/base58.dart';
import 'package:solana/solana.dart' as solana;

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth/client_auth_provider.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/services/phoenix/phoenix_auth_service.dart';
import '../../../core/services/solana/solana_rpc.dart';
import '../../../core/services/wallet/privy_wallet_manager.dart';
import '../../../core/services/wallet/mwa_wallet_service.dart';
import '../models/intelligence_models.dart';

final intelligencePaymentServiceProvider = Provider<IntelligencePaymentService>(
  (ref) {
    final logger = ref.watch(loggerServiceProvider);
    final privyWallet = ref.watch(privyWalletManagerProvider);
    final mwaService = ref.watch(mwaWalletServiceProvider);
    final phoenixAuth = ref.watch(phoenixAuthServiceProvider);
    final auth = ref.watch(clientAuthProvider);
    return IntelligencePaymentService(
      logger: logger,
      privyWallet: privyWallet,
      mwaService: mwaService,
      phoenixAuthService: phoenixAuth,
      walletAddress: auth.walletAddress ?? '',
    );
  },
);

/// Handles on-chain SOL micropayments to the Dream treasury wallet.
///
/// The payment model:
///   1. User picks a credit pack and confirms the SOL amount and recipient.
///   2. This service builds a SOL transfer tx and signs it via Privy or MWA.
///   3. The tx is broadcast through the RPC proxy and polled to confirmation.
///   4. The tx signature is passed to dream-server (`/v1/copy/points/credit`),
///      which verifies it on-chain and adds the credits.
class IntelligencePaymentService {
  final LoggerService _logger;
  final PrivyWalletManager _privyWallet;
  final MwaWalletService _mwaService;
  final PhoenixAuthService _phoenixAuthService;
  final String _walletAddress;
  final solana.RpcClient _rpc;

  IntelligencePaymentService({
    required LoggerService logger,
    required PrivyWalletManager privyWallet,
    required MwaWalletService mwaService,
    required PhoenixAuthService phoenixAuthService,
    required String walletAddress,
    solana.RpcClient? rpc,
  }) : _logger = logger,
       _privyWallet = privyWallet,
       _mwaService = mwaService,
       _phoenixAuthService = phoenixAuthService,
       _walletAddress = walletAddress,
       _rpc = rpc ?? createSolanaRpcClient();

  /// Where credit payments go. Empty when the build has no treasury set.
  String get treasuryAddress => AppConstants.dreamTreasuryAddress;

  static int lamportsFor(CreditTier tier) =>
      (tier.solPrice * solana.lamportsPerSol).round();

  /// Builds, signs and broadcasts the SOL transfer for [tier]. Returns the
  /// signature as soon as it is sent: from here on SOL may have moved, so
  /// the caller keeps it until the credits are added. Throws before
  /// anything is sent if the wallet or treasury is missing or signing fails.
  Future<String> sendPayment(CreditTier tier) async {
    if (_walletAddress.isEmpty) {
      throw Exception('No wallet connected');
    }
    final treasury = treasuryAddress;
    if (treasury.isEmpty) {
      throw Exception('Payments are unavailable right now');
    }

    final lamports = lamportsFor(tier);
    _logger.info(
      'Purchasing ${tier.credits} credits: ${tier.solPrice} SOL to treasury',
      tag: '[Payment]',
    );

    final bh = await _rpc.getLatestBlockhash(
      commitment: solana.Commitment.confirmed,
    );
    final messageBytes = _buildTransferMessage(
      from: _walletAddress,
      to: treasury,
      lamports: lamports,
      recentBlockhash: bh.value.blockhash,
    );

    final signatureBytes = await _sign(messageBytes);

    // Assemble: compact-u16(1) + sig(64) + message
    final builder = BytesBuilder()
      ..add(_compactU16(1))
      ..add(signatureBytes)
      ..add(messageBytes);

    final txSig = await _rpc.sendTransaction(
      base64Encode(builder.toBytes()),
      preflightCommitment: solana.Commitment.confirmed,
    );
    _logger.info('Payment tx sent: $txSig', tag: '[Payment]');
    return txSig;
  }

  /// Waits for [txSignature] over HTTP polling. Throws
  /// [TransactionFailedException] if it failed on-chain (no SOL moved
  /// beyond the fee) and [TransactionNotConfirmedException] if it has no
  /// status yet (it may still land).
  Future<void> confirmPayment(String txSignature) =>
      waitForSignature(_rpc, txSignature, waitFirst: true);

  Future<List<int>> _sign(List<int> messageBytes) async {
    final isMwa =
        _phoenixAuthService.persistedWalletType == 'mwa' &&
        _mwaService.connectedPublicKey == _walletAddress;

    if (isMwa) {
      final result = await _mwaService.signTransactionMessage(
        Uint8List.fromList(messageBytes),
      );
      if (!result.success || result.signature == null) {
        throw Exception('MWA signing failed: ${result.error}');
      }
      return result.signature!.toList();
    }

    final wallet = await _privyWallet.getOrCreateWallet();
    if (wallet == null) throw Exception('No wallet available');
    final sigBase64 = await _privyWallet.signTransaction(
      wallet,
      Uint8List.fromList(messageBytes),
    );
    if (sigBase64 == null) throw Exception('Privy signing failed');
    return base64Decode(sigBase64).toList();
  }

  /// Build a minimal Solana legacy message for a SOL transfer.
  List<int> _buildTransferMessage({
    required String from,
    required String to,
    required int lamports,
    required String recentBlockhash,
  }) {
    // SystemProgram ID
    const systemProgram = '11111111111111111111111111111111';

    final accounts = [from, to, systemProgram];
    final accountsEncoded = accounts
        .map((a) => base58decode(a).toList())
        .toList();

    // Header: numRequired=1, numReadonlyRequired=0, numReadonlyUnrequired=1
    final header = [1, 0, 1];

    // Blockhash (32 bytes)
    final blockhashBytes = base58decode(recentBlockhash);

    // SystemProgram transfer instruction data: [2, 0, 0, 0] + lamports (8 bytes LE)
    final lamportBytes = Uint8List(8);
    final bd = ByteData.view(lamportBytes.buffer);
    bd.setUint64(0, lamports, Endian.little);

    final instrData = Uint8List.fromList([2, 0, 0, 0, ...lamportBytes]);

    // Instruction: program index (2) + account indices [0,1] + data
    final instrAccountIndices = [0, 1];

    final out = BytesBuilder();
    // Header
    out.add(header);
    // Account addresses
    out.add(_compactU16(accounts.length));
    for (final a in accountsEncoded) {
      out.add(a);
    }
    // Blockhash
    out.add(blockhashBytes);
    // Instruction count
    out.add(_compactU16(1));
    // Instruction
    out.addByte(2); // program id index (SystemProgram)
    out.add(_compactU16(instrAccountIndices.length));
    for (final idx in instrAccountIndices) {
      out.addByte(idx);
    }
    out.add(_compactU16(instrData.length));
    out.add(instrData);

    return out.toBytes().toList();
  }

  List<int> _compactU16(int value) {
    if (value <= 0x7f) return [value];
    if (value <= 0x3fff) {
      return [(value & 0x7f) | 0x80, (value >> 7) & 0xff];
    }
    return [
      (value & 0x7f) | 0x80,
      ((value >> 7) & 0x7f) | 0x80,
      (value >> 14) & 0xff,
    ];
  }
}
