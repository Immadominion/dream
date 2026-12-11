import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solana/dto.dart'
    show
        BinaryAccountData,
        Encoding,
        SimulateTransactionAccounts,
        TransactionStatus;
import 'package:solana/encoder.dart';
import 'package:solana/solana.dart' as solana;

import '../../constants/app_constants.dart';
import '../logger_service.dart';
import '../solana/destination_check.dart';
import '../solana/solana_rpc.dart';
import '../solana/solana_transaction_service.dart';
import '../wallet/mwa_wallet_service.dart';
import '../wallet/privy_wallet_manager.dart';
import 'phoenix_rate_limit_retry.dart';

final phoenixCollateralServiceProvider = Provider<PhoenixCollateralService>((
  ref,
) {
  return PhoenixCollateralService(
    logger: ref.watch(loggerServiceProvider),
    privyWallet: ref.watch(privyWalletManagerProvider),
    mwaService: ref.watch(mwaWalletServiceProvider),
    solanaTransactionService: ref.watch(solanaTransactionServiceProvider),
  );
});

class PhoenixCollateralService {
  static const usdcDecimals = 6;
  static const _phoenixLogAuthority =
      'GdxfTLSsdSY37G6fZoYtdGDSfgFnbT2EmRpuePZxWShS';
  static const _emberProgram = 'EMBERpYNE6ehWmXymZZS2skiFmCa9V5dp14e1iduM5qy';
  static const _tokenProgram = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
  static const _associatedTokenProgram =
      'ATokenGPvbdGVxr1b2hvZbsiqW5xWH25efTNsLJA8knL';
  static const _systemProgram = '11111111111111111111111111111111';
  static const _rentSysvar = 'SysvarRent111111111111111111111111111111111';

  final LoggerService _logger;
  final PrivyWalletManager _privyWallet;
  final MwaWalletService _mwaService;
  final SolanaTransactionService _solanaTransactionService;
  final solana.RpcClient _rpc;
  late final Dio _dio;

  PhoenixCollateralService({
    required LoggerService logger,
    required PrivyWalletManager privyWallet,
    required MwaWalletService mwaService,
    required SolanaTransactionService solanaTransactionService,
    solana.RpcClient? rpc,
  }) : _logger = logger,
       _privyWallet = privyWallet,
       _mwaService = mwaService,
       _solanaTransactionService = solanaTransactionService,
       _rpc = rpc ?? createSolanaRpcClient() {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.phoenixApiBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Content-Type': 'application/json'},
      ),
    );
    PhoenixRateLimitRetry.attach(_dio);
  }

  Future<TransactionResult> depositUsdc({
    required String authority,
    required double amountUsdc,
  }) async {
    try {
      if (amountUsdc <= 0) {
        return TransactionResult.failure('Amount must be greater than 0');
      }

      final walletBalance = await _solanaTransactionService.getUsdcBalance(
        authority,
      );
      if (walletBalance + 0.000001 < amountUsdc) {
        return TransactionResult.failure(
          'Insufficient wallet USDC (have ${walletBalance.toStringAsFixed(2)}, '
          'need ${amountUsdc.toStringAsFixed(2)})',
        );
      }

      final exchange = await _fetchExchangeAccounts();
      final authorityPk = _pk(authority);
      final usdcMint = _pk(exchange.usdcMint);
      final canonicalMint = _pk(exchange.canonicalMint);
      final programId = _pk(exchange.programId);
      final emberProgram = _pk(_emberProgram);

      final traderAccount = await _findProgramAddress(
        programId: programId,
        seeds: [
          utf8.encode('trader'),
          authorityPk.bytes,
          [0],
          [0],
        ],
      );
      final usdcAta = await solana.findAssociatedTokenAddress(
        owner: authorityPk,
        mint: usdcMint,
      );
      final phoenixAta = await solana.findAssociatedTokenAddress(
        owner: authorityPk,
        mint: canonicalMint,
      );
      final emberState = await _findProgramAddress(
        programId: emberProgram,
        seeds: [programId.bytes, utf8.encode('state')],
      );
      final emberVault = await _findProgramAddress(
        programId: emberProgram,
        seeds: [programId.bytes, utf8.encode('vault')],
      );
      final amountBase = (amountUsdc * 1000000).round();

      final instructions = <Instruction>[
        _createAssociatedTokenAccountIdempotent(
          funder: authorityPk,
          address: phoenixAta,
          owner: authorityPk,
          mint: canonicalMint,
        ),
        _emberDepositInstruction(
          owner: authorityPk,
          emberState: emberState,
          inputMint: usdcMint,
          outputMint: canonicalMint,
          inputTokenAccount: usdcAta,
          outputTokenAccount: phoenixAta,
          emberVault: emberVault,
          amountBase: amountBase,
        ),
        _depositFundsInstruction(
          exchange: exchange,
          trader: authorityPk,
          traderAccount: traderAccount,
          traderTokenAccount: phoenixAta,
          amountBase: amountBase,
        ),
      ];

      _logger.info(
        'Depositing $amountUsdc wallet USDC to Phoenix collateral',
        tag: 'PhoenixCollateral',
      );

      final blockhashResp = await _rpc.getLatestBlockhash(
        commitment: solana.Commitment.confirmed,
      );
      final message = solana.Message(instructions: instructions);
      final compiled = message.compile(
        recentBlockhash: blockhashResp.value.blockhash,
        feePayer: authorityPk,
      );
      final messageBytes = Uint8List.fromList(compiled.toByteArray().toList());
      final signatureBytes = await _signMessage(messageBytes, authority);

      final builder = BytesBuilder();
      builder.add(_compactU16(1));
      builder.add(signatureBytes);
      builder.add(messageBytes);

      final signature = await _rpc.sendTransaction(
        base64Encode(builder.toBytes()),
        preflightCommitment: solana.Commitment.confirmed,
      );

      await _waitForConfirmation(signature);

      _logger.info(
        'Phoenix collateral deposit submitted: $signature',
        tag: 'PhoenixCollateral',
      );
      return TransactionResult.success(signature);
    } catch (error, stackTrace) {
      _logger.error(
        'Phoenix collateral deposit failed',
        error: error,
        stackTrace: stackTrace,
        tag: 'PhoenixCollateral',
      );
      return TransactionResult.failure(_humanError(error));
    }
  }

  // ---------------------------------------------------------------------------
  // Withdraw: Phoenix collateral -> wallet USDC (optionally on to an address)
  // ---------------------------------------------------------------------------

  /// Phoenix's configured withdrawal fee. Mainnet simulations (11 Dec 2026)
  /// show an immediate WithdrawFunds takes no fee, so Max is the full
  /// withdrawable balance; if Phoenix ever rejects that, the amount is
  /// lowered by this once and simulated again.
  static const double withdrawFeeUsdc = 0.5;

  /// Idle isolated accounts swept back in the same transaction as the
  /// withdrawal. More than this are swept in earlier transactions so the
  /// withdrawal itself stays under the transaction size limit.
  static const int _maxSweepsPerTx = 6;

  /// Where this wallet's Phoenix money is, and how much can come out now.
  Future<PhoenixWithdrawable> fetchWithdrawable(String authority) async {
    final Map<String, dynamic>? data;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/trader/$authority/state',
      );
      data = response.data;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return PhoenixWithdrawable.empty;
      rethrow;
    }
    final traders = (data?['traders'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((t) => _toInt(t['traderPdaIndex']) == 0)
        .toList();
    if (traders.isEmpty) return PhoenixWithdrawable.empty;

    var crossWithdrawable = 0.0;
    var crossCollateral = 0.0;
    var inOpenTrades = 0.0;
    var hasCross = false;
    final idle = <PhoenixIdleAccount>[];

    for (final t in traders) {
      final sub = _toInt(t['traderSubaccountIndex']);
      final collateral = _uiAmount(t['collateralBalance']);
      final effective = _uiAmount(t['effectiveCollateral']);
      final withdrawable = _uiAmount(t['withdrawableQuoteCollateral']);
      final busy = _hasPositionsOrOrders(t);
      if (sub == 0) {
        hasCross = true;
        crossCollateral = collateral;
        crossWithdrawable = withdrawable < 0 ? 0 : withdrawable;
        if (busy && effective > crossWithdrawable) {
          inOpenTrades += effective - crossWithdrawable;
        }
      } else if (busy) {
        if (effective > 0) inOpenTrades += effective;
      } else if (collateral > 0) {
        final key = t['traderKey'];
        if (key is String && key.isNotEmpty) {
          idle.add(
            PhoenixIdleAccount(
              traderKey: key,
              subaccountIndex: sub,
              collateral: collateral,
            ),
          );
        }
      }
    }

    return PhoenixWithdrawable(
      registered: hasCross,
      crossWithdrawable: crossWithdrawable,
      crossCollateral: crossCollateral,
      idleAccounts: idle,
      inOpenTrades: inOpenTrades,
    );
  }

  /// Withdraw [amountUsdc] of Phoenix collateral to the wallet as USDC.
  ///
  /// One transaction: sweep idle isolated accounts back to the cross account,
  /// withdraw from Phoenix, convert PhUSD back to USDC through Ember (also
  /// recovering any PhUSD already sitting in the wallet) and, when
  /// [toAddress] is given, send the USDC on to that address. Every
  /// transaction is simulated before the wallet is asked to sign. If the
  /// amount plus Phoenix's fee is more than the account allows, the amount is
  /// lowered by the fee once and simulated again.
  ///
  /// With [dryRun] nothing is signed or sent: the result says what would be
  /// withdrawn and received, for the confirm step.
  Future<PhoenixWithdrawResult> withdrawUsdc({
    required String authority,
    required double amountUsdc,
    String? toAddress,
    bool dryRun = false,
  }) async {
    try {
      if (amountUsdc <= 0) {
        return PhoenixWithdrawResult.failure('Enter an amount above 0');
      }
      final to = toAddress?.trim() ?? '';
      if (to.isNotEmpty && to != authority) {
        try {
          _pk(to);
        } catch (_) {
          return PhoenixWithdrawResult.failure(DestinationMessages.invalid);
        }
      }

      final exchange = await _fetchExchangeAccounts();
      final perpAssetMap = exchange.perpAssetMap;
      final withdrawQueue = exchange.withdrawQueue;
      if (perpAssetMap == null || withdrawQueue == null) {
        return PhoenixWithdrawResult.failure(
          'Phoenix withdrawals are unavailable right now',
        );
      }
      final plan = await fetchWithdrawable(authority);
      if (!plan.registered) {
        return PhoenixWithdrawResult.failure(
          'This wallet has no Phoenix account',
        );
      }

      final authorityPk = _pk(authority);
      final programId = _pk(exchange.programId);
      final usdcMint = _pk(exchange.usdcMint);
      final canonicalMint = _pk(exchange.canonicalMint);
      final emberProgram = _pk(_emberProgram);
      final traderAccount = await _findProgramAddress(
        programId: programId,
        seeds: [
          utf8.encode('trader'),
          authorityPk.bytes,
          [0],
          [0],
        ],
      );
      final usdcAta = await solana.findAssociatedTokenAddress(
        owner: authorityPk,
        mint: usdcMint,
      );
      final phoenixAta = await solana.findAssociatedTokenAddress(
        owner: authorityPk,
        mint: canonicalMint,
      );
      final emberState = await _findProgramAddress(
        programId: emberProgram,
        seeds: [programId.bytes, utf8.encode('state')],
      );
      final emberVault = await _findProgramAddress(
        programId: emberProgram,
        seeds: [programId.bytes, utf8.encode('vault')],
      );

      // Where the USDC lands when it goes on to an address: a wallet's USDC
      // account (made if missing), or a USDC token account as it is. Any
      // other kind of address is refused before anything is built.
      String? sentTo;
      solana.Ed25519HDPublicKey? destinationOwner;
      solana.Ed25519HDPublicKey? destinationAccount;
      if (to.isNotEmpty && to != authority && to != usdcAta.toBase58()) {
        final DestinationCheck check;
        try {
          check = await checkUsdcDestination(
            _rpc,
            to,
            usdcMint: exchange.usdcMint,
          );
        } catch (e) {
          _logger.warning(
            'Destination lookup failed: $e',
            tag: 'PhoenixCollateral',
          );
          return PhoenixWithdrawResult.failure(
            'Could not check that address. Try again',
          );
        }
        switch (check.kind) {
          case DestinationKind.refused:
            return PhoenixWithdrawResult.failure(
              check.reason ?? DestinationMessages.program,
            );
          case DestinationKind.wallet:
            destinationOwner = _pk(check.address);
            destinationAccount = await solana.findAssociatedTokenAddress(
              owner: destinationOwner,
              mint: usdcMint,
            );
          case DestinationKind.usdcTokenAccount:
            destinationAccount = _pk(check.address);
        }
        sentTo = check.address;
      }

      Instruction sweep(PhoenixIdleAccount acct) =>
          _transferChildToParentInstruction(
            exchange: exchange,
            perpAssetMap: _pk(perpAssetMap),
            trader: authorityPk,
            child: _pk(acct.traderKey),
            parent: traderAccount,
          );

      // Idle isolated accounts beyond what fits go back in earlier
      // transactions, so the withdrawal itself stays under the size limit.
      final sweepNow = plan.idleAccounts.take(_maxSweepsPerTx).toList();
      final sweepEarlier = plan.idleAccounts.skip(_maxSweepsPerTx).toList();
      for (
        var i = 0;
        !dryRun && i < sweepEarlier.length;
        i += _maxSweepsPerTx
      ) {
        final ixs = sweepEarlier
            .skip(i)
            .take(_maxSweepsPerTx)
            .map(sweep)
            .toList();
        final sim = await _simulate(ixs, authorityPk);
        if (sim.err != null) {
          return PhoenixWithdrawResult.failure(_withdrawError(sim));
        }
        await _signAndSend(ixs, authorityPk, authority);
      }

      final strayPhusd = await _tokenBalanceBase(phoenixAta);
      final usdcBefore = await _tokenBalanceBase(usdcAta);
      final feeBase = (withdrawFeeUsdc * 1000000).round();
      final requestedBase = (amountUsdc * 1000000).floor();

      List<Instruction> build(int withdrawBase, {int sendBase = 0}) => [
        ...sweepNow.map(sweep),
        _createAssociatedTokenAccountIdempotent(
          funder: authorityPk,
          address: phoenixAta,
          owner: authorityPk,
          mint: canonicalMint,
        ),
        _splApproveInstruction(
          source: phoenixAta,
          delegate: emberState,
          owner: authorityPk,
          amountBase: withdrawBase + strayPhusd,
        ),
        _createAssociatedTokenAccountIdempotent(
          funder: authorityPk,
          address: usdcAta,
          owner: authorityPk,
          mint: usdcMint,
        ),
        _withdrawFundsInstruction(
          exchange: exchange,
          perpAssetMap: _pk(perpAssetMap),
          withdrawQueue: _pk(withdrawQueue),
          trader: authorityPk,
          traderAccount: traderAccount,
          traderTokenAccount: phoenixAta,
          amountBase: withdrawBase,
        ),
        _emberWithdrawAllInstruction(
          owner: authorityPk,
          emberState: emberState,
          usdcMint: usdcMint,
          canonicalMint: canonicalMint,
          usdcAccount: usdcAta,
          phoenixAccount: phoenixAta,
          emberVault: emberVault,
        ),
        if (destinationAccount != null && sendBase > 0) ...[
          if (destinationOwner != null)
            _createAssociatedTokenAccountIdempotent(
              funder: authorityPk,
              address: destinationAccount,
              owner: destinationOwner,
              mint: usdcMint,
            ),
          solana.TokenInstruction.transferChecked(
            amount: sendBase,
            decimals: usdcDecimals,
            source: usdcAta,
            mint: usdcMint,
            destination: destinationAccount,
            owner: authorityPk,
          ),
        ],
      ];

      // Dry run: find an amount Phoenix accepts and what actually arrives.
      var withdrawBase = 0;
      var receivedBase = 0;
      TransactionStatus? lastSim;
      for (final attempt in [requestedBase, requestedBase - feeBase]) {
        if (attempt <= 0) break;
        final sim = await _simulate(
          build(attempt),
          authorityPk,
          watch: [usdcAta.toBase58()],
        );
        lastSim = sim;
        if (sim.err == null) {
          withdrawBase = attempt;
          final after = _simulatedTokenAmount(sim);
          receivedBase = after != null
              ? after - usdcBefore
              : attempt + strayPhusd;
          break;
        }
      }
      if (withdrawBase > 0 && receivedBase <= 0) {
        return PhoenixWithdrawResult.failure(
          'Phoenix is queueing withdrawals right now. Try again in a few '
          'minutes',
        );
      }
      if (withdrawBase == 0) {
        return PhoenixWithdrawResult.failure(
          lastSim == null ? 'Enter a larger amount' : _withdrawError(lastSim),
        );
      }

      var instructions = build(withdrawBase);
      if (destinationAccount != null) {
        instructions = build(withdrawBase, sendBase: receivedBase);
        final sim = await _simulate(instructions, authorityPk);
        if (sim.err != null) {
          return PhoenixWithdrawResult.failure(_withdrawError(sim));
        }
      }

      if (dryRun) {
        return PhoenixWithdrawResult.preview(
          withdrawnUsdc: withdrawBase / 1e6,
          receivedUsdc: receivedBase / 1e6,
          sentTo: sentTo,
        );
      }

      _logger.info(
        'Withdrawing ${withdrawBase / 1e6} USDC from Phoenix '
        '(swept ${plan.idleAccounts.length} idle accounts)',
        tag: 'PhoenixCollateral',
      );
      final signature = await _signAndSend(
        instructions,
        authorityPk,
        authority,
      );
      return PhoenixWithdrawResult.success(
        signature: signature,
        withdrawnUsdc: withdrawBase / 1e6,
        receivedUsdc: receivedBase / 1e6,
        sentTo: sentTo,
      );
    } catch (error, stackTrace) {
      _logger.error(
        'Phoenix withdrawal failed',
        error: error,
        stackTrace: stackTrace,
        tag: 'PhoenixCollateral',
      );
      return PhoenixWithdrawResult.failure(_humanWithdrawError(error));
    }
  }

  Future<String> _signAndSend(
    List<Instruction> instructions,
    solana.Ed25519HDPublicKey feePayer,
    String authority,
  ) async {
    final blockhashResp = await _rpc.getLatestBlockhash(
      commitment: solana.Commitment.confirmed,
    );
    final compiled = solana.Message(instructions: instructions).compile(
      recentBlockhash: blockhashResp.value.blockhash,
      feePayer: feePayer,
    );
    final messageBytes = Uint8List.fromList(compiled.toByteArray().toList());
    final signatureBytes = await _signMessage(messageBytes, authority);
    final builder = BytesBuilder()
      ..add(_compactU16(1))
      ..add(signatureBytes)
      ..add(messageBytes);
    final signature = await _rpc.sendTransaction(
      base64Encode(builder.toBytes()),
      preflightCommitment: solana.Commitment.confirmed,
    );
    await _waitForConfirmation(signature);
    return signature;
  }

  Future<TransactionStatus> _simulate(
    List<Instruction> instructions,
    solana.Ed25519HDPublicKey feePayer, {
    List<String> watch = const [],
  }) async {
    final blockhashResp = await _rpc.getLatestBlockhash(
      commitment: solana.Commitment.confirmed,
    );
    final compiled = solana.Message(instructions: instructions).compile(
      recentBlockhash: blockhashResp.value.blockhash,
      feePayer: feePayer,
    );
    final builder = BytesBuilder()
      ..add(_compactU16(1))
      ..add(Uint8List(64))
      ..add(compiled.toByteArray().toList());
    final result = await _rpc.simulateTransaction(
      base64Encode(builder.toBytes()),
      sigVerify: false,
      replaceRecentBlockhash: true,
      commitment: solana.Commitment.confirmed,
      accounts: watch.isEmpty
          ? null
          : SimulateTransactionAccounts(
              encoding: Encoding.base64,
              addresses: watch,
            ),
    );
    return result.value;
  }

  /// SPL token amount (base units) of the first watched account after a
  /// simulation, or null if it could not be read.
  int? _simulatedTokenAmount(TransactionStatus sim) {
    try {
      final account = sim.accounts?.first;
      final data = account?.data;
      if (data is BinaryAccountData && data.data.length >= 72) {
        return ByteData.sublistView(
          Uint8List.fromList(data.data.sublist(64, 72)),
        ).getUint64(0, Endian.little);
      }
    } catch (_) {}
    return null;
  }

  Future<int> _tokenBalanceBase(solana.Ed25519HDPublicKey account) async {
    try {
      final balance = await _rpc.getTokenAccountBalance(
        account.toBase58(),
        commitment: solana.Commitment.confirmed,
      );
      return int.tryParse(balance.value.amount) ?? 0;
    } catch (_) {
      return 0; // account does not exist yet
    }
  }

  Instruction _splApproveInstruction({
    required solana.Ed25519HDPublicKey source,
    required solana.Ed25519HDPublicKey delegate,
    required solana.Ed25519HDPublicKey owner,
    required int amountBase,
  }) {
    return Instruction(
      programId: _pk(_tokenProgram),
      accounts: [
        AccountMeta.writeable(pubKey: source, isSigner: false),
        AccountMeta.readonly(pubKey: delegate, isSigner: false),
        AccountMeta.readonly(pubKey: owner, isSigner: true),
      ],
      data: ByteArray.merge([
        ByteArray([4]),
        ByteArray.u64(amountBase),
      ]),
    );
  }

  Instruction _withdrawFundsInstruction({
    required _PhoenixExchangeAccounts exchange,
    required solana.Ed25519HDPublicKey perpAssetMap,
    required solana.Ed25519HDPublicKey withdrawQueue,
    required solana.Ed25519HDPublicKey trader,
    required solana.Ed25519HDPublicKey traderAccount,
    required solana.Ed25519HDPublicKey traderTokenAccount,
    required int amountBase,
  }) {
    return Instruction(
      programId: _pk(exchange.programId),
      accounts: [
        AccountMeta.readonly(pubKey: _pk(exchange.programId), isSigner: false),
        AccountMeta.readonly(
          pubKey: _pk(_phoenixLogAuthority),
          isSigner: false,
        ),
        AccountMeta.writeable(
          pubKey: _pk(exchange.globalConfig),
          isSigner: false,
        ),
        AccountMeta.readonly(pubKey: trader, isSigner: true),
        AccountMeta.writeable(pubKey: traderAccount, isSigner: false),
        AccountMeta.writeable(pubKey: perpAssetMap, isSigner: false),
        AccountMeta.writeable(
          pubKey: _pk(exchange.globalVault),
          isSigner: false,
        ),
        AccountMeta.writeable(pubKey: traderTokenAccount, isSigner: false),
        AccountMeta.readonly(pubKey: _pk(_tokenProgram), isSigner: false),
        ...exchange.globalTraderIndex.map(
          (address) =>
              AccountMeta.writeable(pubKey: _pk(address), isSigner: false),
        ),
        ...exchange.activeTraderBuffer.map(
          (address) =>
              AccountMeta.writeable(pubKey: _pk(address), isSigner: false),
        ),
        AccountMeta.writeable(pubKey: withdrawQueue, isSigner: false),
      ],
      data: _anchorU64Data('global:withdraw_funds', amountBase),
    );
  }

  /// Ember withdraw with no amount: converts the wallet's whole PhUSD balance
  /// back to USDC 1:1.
  Instruction _emberWithdrawAllInstruction({
    required solana.Ed25519HDPublicKey owner,
    required solana.Ed25519HDPublicKey emberState,
    required solana.Ed25519HDPublicKey usdcMint,
    required solana.Ed25519HDPublicKey canonicalMint,
    required solana.Ed25519HDPublicKey usdcAccount,
    required solana.Ed25519HDPublicKey phoenixAccount,
    required solana.Ed25519HDPublicKey emberVault,
  }) {
    final discriminator = sha256
        .convert(utf8.encode('global:withdraw'))
        .bytes
        .take(8);
    return Instruction(
      programId: _pk(_emberProgram),
      accounts: [
        AccountMeta.readonly(pubKey: owner, isSigner: true),
        AccountMeta.readonly(pubKey: emberState, isSigner: false),
        AccountMeta.readonly(pubKey: usdcMint, isSigner: false),
        AccountMeta.writeable(pubKey: canonicalMint, isSigner: false),
        AccountMeta.writeable(pubKey: usdcAccount, isSigner: false),
        AccountMeta.writeable(pubKey: phoenixAccount, isSigner: false),
        AccountMeta.writeable(pubKey: emberVault, isSigner: false),
        AccountMeta.readonly(pubKey: _pk(_tokenProgram), isSigner: false),
      ],
      data: ByteArray.merge([
        ByteArray(discriminator),
        ByteArray([0]),
      ]),
    );
  }

  /// Moves all collateral of an idle isolated account (no positions, no
  /// orders) back to the cross account. No-ops on-chain when it is empty.
  Instruction _transferChildToParentInstruction({
    required _PhoenixExchangeAccounts exchange,
    required solana.Ed25519HDPublicKey perpAssetMap,
    required solana.Ed25519HDPublicKey trader,
    required solana.Ed25519HDPublicKey child,
    required solana.Ed25519HDPublicKey parent,
  }) {
    final discriminator = sha256
        .convert(utf8.encode('global:transfer_collateral_child_to_parent'))
        .bytes
        .take(8);
    return Instruction(
      programId: _pk(exchange.programId),
      accounts: [
        AccountMeta.readonly(pubKey: _pk(exchange.programId), isSigner: false),
        AccountMeta.readonly(
          pubKey: _pk(_phoenixLogAuthority),
          isSigner: false,
        ),
        AccountMeta.readonly(
          pubKey: _pk(exchange.globalConfig),
          isSigner: false,
        ),
        AccountMeta.readonly(pubKey: trader, isSigner: true),
        AccountMeta.writeable(pubKey: child, isSigner: false),
        AccountMeta.writeable(pubKey: parent, isSigner: false),
        AccountMeta.readonly(pubKey: perpAssetMap, isSigner: false),
        ...exchange.globalTraderIndex.map(
          (address) =>
              AccountMeta.writeable(pubKey: _pk(address), isSigner: false),
        ),
        ...exchange.activeTraderBuffer.map(
          (address) =>
              AccountMeta.writeable(pubKey: _pk(address), isSigner: false),
        ),
      ],
      data: ByteArray(discriminator),
    );
  }

  String _withdrawError(TransactionStatus sim) {
    final logs = (sim.logs ?? const <String>[]).join('\n').toLowerCase();
    final err = sim.err.toString().toLowerCase();
    if (logs.contains('insufficient lamports') ||
        err.contains('insufficientfundsforfee') ||
        err.contains('insufficientfundsforrent')) {
      return 'Add a little SOL to this wallet for the network fee';
    }
    if (logs.contains('queue')) {
      return 'Phoenix withdrawals are busy. Try again in a minute';
    }
    if (logs.contains('insufficient') ||
        logs.contains('margin') ||
        logs.contains('withdraw')) {
      return 'That is more than Phoenix lets you withdraw right now. '
          'Try a smaller amount';
    }
    return 'Phoenix rejected the withdrawal. Try a smaller amount';
  }

  String _humanWithdrawError(Object error) {
    final value = error.toString();
    if (value.contains('insufficient funds') ||
        value.contains('insufficient lamports')) {
      return 'Add a little SOL to this wallet for the network fee';
    }
    if (value.contains('blockhash')) return 'Network busy. Please try again';
    if (value.contains('DioException')) {
      return 'Could not reach Phoenix. Check your connection';
    }
    return value.replaceFirst('Exception: ', '');
  }

  static bool _hasPositionsOrOrders(Map<String, dynamic> trader) {
    final positions = trader['positions'];
    if (positions is List && positions.isNotEmpty) return true;
    final orders = trader['limitOrders'];
    if (orders is Map) {
      for (final list in orders.values) {
        if (list is List && list.isNotEmpty) return true;
      }
    }
    return false;
  }

  static double _uiAmount(Object? value) {
    if (value is Map) {
      final raw = value['value'];
      final decimals = value['decimals'];
      if (raw is num && decimals is num) {
        return raw / _pow10(decimals.toInt());
      }
      final ui = value['ui'];
      if (ui is String) return double.tryParse(ui) ?? 0;
    }
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0;
    return 0;
  }

  static double _pow10(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }

  static int _toInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  Future<_PhoenixExchangeAccounts> _fetchExchangeAccounts() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/exchange/snapshot',
    );
    final exchange = response.data?['exchange'] as Map<String, dynamic>?;
    if (exchange == null) {
      throw StateError('Phoenix exchange snapshot missing exchange keys');
    }

    final globalTraderIndex = _stringList(exchange['globalTraderIndex']);
    final activeTraderBuffer = _stringList(exchange['activeTraderBuffer']);
    if (globalTraderIndex.isEmpty || activeTraderBuffer.isEmpty) {
      throw StateError('Phoenix exchange index accounts are unavailable');
    }

    return _PhoenixExchangeAccounts(
      programId: _requiredString(exchange, 'programId'),
      globalConfig: _requiredString(exchange, 'globalConfig'),
      canonicalMint: _requiredString(exchange, 'canonicalMint'),
      usdcMint: _requiredString(exchange, 'usdcMint'),
      globalVault: _requiredString(exchange, 'globalVault'),
      perpAssetMap: exchange['perpAssetMap'] as String?,
      withdrawQueue: exchange['withdrawQueue'] as String?,
      globalTraderIndex: globalTraderIndex,
      activeTraderBuffer: activeTraderBuffer,
    );
  }

  Instruction _createAssociatedTokenAccountIdempotent({
    required solana.Ed25519HDPublicKey funder,
    required solana.Ed25519HDPublicKey address,
    required solana.Ed25519HDPublicKey owner,
    required solana.Ed25519HDPublicKey mint,
  }) {
    return Instruction(
      programId: _pk(_associatedTokenProgram),
      accounts: [
        AccountMeta.writeable(pubKey: funder, isSigner: true),
        AccountMeta.writeable(pubKey: address, isSigner: false),
        AccountMeta.readonly(pubKey: owner, isSigner: false),
        AccountMeta.readonly(pubKey: mint, isSigner: false),
        AccountMeta.readonly(pubKey: _pk(_systemProgram), isSigner: false),
        AccountMeta.readonly(pubKey: _pk(_tokenProgram), isSigner: false),
        AccountMeta.readonly(pubKey: _pk(_rentSysvar), isSigner: false),
      ],
      data: ByteArray([1]),
    );
  }

  Instruction _emberDepositInstruction({
    required solana.Ed25519HDPublicKey owner,
    required solana.Ed25519HDPublicKey emberState,
    required solana.Ed25519HDPublicKey inputMint,
    required solana.Ed25519HDPublicKey outputMint,
    required solana.Ed25519HDPublicKey inputTokenAccount,
    required solana.Ed25519HDPublicKey outputTokenAccount,
    required solana.Ed25519HDPublicKey emberVault,
    required int amountBase,
  }) {
    return Instruction(
      programId: _pk(_emberProgram),
      accounts: [
        AccountMeta.readonly(pubKey: owner, isSigner: true),
        AccountMeta.readonly(pubKey: emberState, isSigner: false),
        AccountMeta.readonly(pubKey: inputMint, isSigner: false),
        AccountMeta.writeable(pubKey: outputMint, isSigner: false),
        AccountMeta.writeable(pubKey: inputTokenAccount, isSigner: false),
        AccountMeta.writeable(pubKey: outputTokenAccount, isSigner: false),
        AccountMeta.writeable(pubKey: emberVault, isSigner: false),
        AccountMeta.readonly(pubKey: _pk(_tokenProgram), isSigner: false),
      ],
      data: _anchorU64Data('global:deposit', amountBase),
    );
  }

  Instruction _depositFundsInstruction({
    required _PhoenixExchangeAccounts exchange,
    required solana.Ed25519HDPublicKey trader,
    required solana.Ed25519HDPublicKey traderAccount,
    required solana.Ed25519HDPublicKey traderTokenAccount,
    required int amountBase,
  }) {
    return Instruction(
      programId: _pk(exchange.programId),
      accounts: [
        AccountMeta.readonly(pubKey: _pk(exchange.programId), isSigner: false),
        AccountMeta.readonly(
          pubKey: _pk(_phoenixLogAuthority),
          isSigner: false,
        ),
        AccountMeta.writeable(
          pubKey: _pk(exchange.globalConfig),
          isSigner: false,
        ),
        AccountMeta.readonly(pubKey: trader, isSigner: true),
        AccountMeta.writeable(pubKey: traderTokenAccount, isSigner: false),
        AccountMeta.writeable(pubKey: traderAccount, isSigner: false),
        AccountMeta.writeable(
          pubKey: _pk(exchange.globalVault),
          isSigner: false,
        ),
        AccountMeta.readonly(pubKey: _pk(_tokenProgram), isSigner: false),
        ...exchange.globalTraderIndex.map(
          (address) =>
              AccountMeta.writeable(pubKey: _pk(address), isSigner: false),
        ),
        ...exchange.activeTraderBuffer.map(
          (address) =>
              AccountMeta.writeable(pubKey: _pk(address), isSigner: false),
        ),
      ],
      data: _anchorU64Data('global:deposit_funds', amountBase),
    );
  }

  ByteArray _anchorU64Data(String discriminatorSource, int amount) {
    final discriminator = sha256
        .convert(utf8.encode(discriminatorSource))
        .bytes
        .take(8);
    return ByteArray.merge([ByteArray(discriminator), ByteArray.u64(amount)]);
  }

  Future<List<int>> _signMessage(
    Uint8List messageBytes,
    String authority,
  ) async {
    if (_mwaService.connectedPublicKey == authority) {
      final result = await _mwaService.signTransactionMessage(
        Uint8List.fromList(messageBytes),
      );
      if (!result.success || result.signature == null) {
        throw Exception('MWA signing failed: ${result.error ?? 'unknown'}');
      }
      return result.signature!.toList();
    }

    final wallet = await _privyWallet.getOrCreateWallet();
    if (wallet == null) {
      throw Exception('Privy wallet unavailable');
    }
    final sigBase64 = await _privyWallet.signTransaction(wallet, messageBytes);
    if (sigBase64 == null) {
      throw Exception('Privy signing failed');
    }
    return base64Decode(sigBase64).toList();
  }

  Future<solana.Ed25519HDPublicKey> _findProgramAddress({
    required solana.Ed25519HDPublicKey programId,
    required Iterable<Iterable<int>> seeds,
  }) {
    return solana.Ed25519HDPublicKey.findProgramAddress(
      seeds: seeds,
      programId: programId,
    );
  }

  solana.Ed25519HDPublicKey _pk(String address) {
    return solana.Ed25519HDPublicKey.fromBase58(address);
  }

  static List<int> _compactU16(int value) {
    if (value < 0x80) return [value];
    if (value < 0x4000) return [(value & 0x7f) | 0x80, value >> 7];
    return [(value & 0x7f) | 0x80, ((value >> 7) & 0x7f) | 0x80, value >> 14];
  }

  Future<void> _waitForConfirmation(String txSignature) async {
    try {
      await waitForSignature(_rpc, txSignature);
    } on TransactionNotConfirmedException {
      throw Exception('Transaction not confirmed within 30 seconds');
    }
  }

  String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.isNotEmpty) return value;
    throw StateError('Phoenix exchange snapshot missing $key');
  }

  List<String> _stringList(Object? value) {
    if (value is! List) return const [];
    return value.whereType<String>().where((e) => e.isNotEmpty).toList();
  }

  String _humanError(Object error) {
    final value = error.toString();
    if (value.contains('insufficient funds') ||
        value.contains('insufficient lamports')) {
      return 'Insufficient SOL for the network fee';
    }
    if (value.contains('insufficient') || value.contains('Insufficient')) {
      return 'Insufficient wallet USDC for this deposit';
    }
    if (value.contains('blockhash')) {
      return 'Network busy. Please try again';
    }
    return value.replaceFirst('Exception: ', '');
  }
}

class _PhoenixExchangeAccounts {
  final String programId;
  final String globalConfig;
  final String canonicalMint;
  final String usdcMint;
  final String globalVault;
  final String? perpAssetMap;
  final String? withdrawQueue;
  final List<String> globalTraderIndex;
  final List<String> activeTraderBuffer;

  const _PhoenixExchangeAccounts({
    required this.programId,
    required this.globalConfig,
    required this.canonicalMint,
    required this.usdcMint,
    required this.globalVault,
    this.perpAssetMap,
    this.withdrawQueue,
    required this.globalTraderIndex,
    required this.activeTraderBuffer,
  });
}

class PhoenixIdleAccount {
  final String traderKey;
  final int subaccountIndex;
  final double collateral;

  const PhoenixIdleAccount({
    required this.traderKey,
    required this.subaccountIndex,
    required this.collateral,
  });
}

/// Where a wallet's Phoenix money sits.
class PhoenixWithdrawable {
  /// Whether the wallet has a Phoenix cross account at all.
  final bool registered;

  /// What Phoenix lets the cross account withdraw right now.
  final double crossWithdrawable;
  final double crossCollateral;

  /// Isolated accounts with collateral but no position or order. They are
  /// swept back to the cross account as part of a withdrawal.
  final List<PhoenixIdleAccount> idleAccounts;

  /// Margin held by open positions and orders; it comes out when they close.
  final double inOpenTrades;

  const PhoenixWithdrawable({
    required this.registered,
    required this.crossWithdrawable,
    required this.crossCollateral,
    required this.idleAccounts,
    required this.inOpenTrades,
  });

  static const empty = PhoenixWithdrawable(
    registered: false,
    crossWithdrawable: 0,
    crossCollateral: 0,
    idleAccounts: [],
    inOpenTrades: 0,
  );

  double get idleTotal =>
      idleAccounts.fold(0.0, (sum, a) => sum + a.collateral);

  /// Everything that can come out now.
  double get available => crossWithdrawable + idleTotal;

  /// The most a withdrawal can ask for, in whole base units.
  double get maxWithdraw =>
      available > 0 ? (available * 1000000).floorToDouble() / 1000000 : 0;
}

class PhoenixWithdrawResult {
  final bool success;

  /// Null for a dry run.
  final String? signature;

  /// Taken out of Phoenix collateral (Phoenix's fee is charged on top).
  final double withdrawnUsdc;

  /// USDC that lands in the wallet, or at [sentTo].
  final double receivedUsdc;
  final String? sentTo;
  final String? error;

  const PhoenixWithdrawResult._({
    required this.success,
    this.signature,
    this.withdrawnUsdc = 0,
    this.receivedUsdc = 0,
    this.sentTo,
    this.error,
  });

  bool get isPreview => success && signature == null;

  factory PhoenixWithdrawResult.success({
    required String signature,
    required double withdrawnUsdc,
    required double receivedUsdc,
    String? sentTo,
  }) => PhoenixWithdrawResult._(
    success: true,
    signature: signature,
    withdrawnUsdc: withdrawnUsdc,
    receivedUsdc: receivedUsdc,
    sentTo: sentTo,
  );

  factory PhoenixWithdrawResult.preview({
    required double withdrawnUsdc,
    required double receivedUsdc,
    String? sentTo,
  }) => PhoenixWithdrawResult._(
    success: true,
    withdrawnUsdc: withdrawnUsdc,
    receivedUsdc: receivedUsdc,
    sentTo: sentTo,
  );

  factory PhoenixWithdrawResult.failure(String error) =>
      PhoenixWithdrawResult._(success: false, error: error);
}
