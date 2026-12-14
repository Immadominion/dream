import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solana/base58.dart';
import 'package:solana/solana.dart' as solana;

import '../../constants/app_constants.dart';
import '../../models/phoenix/phoenix_models.dart';
import '../logger_service.dart';
import '../phoenix/phoenix_auth_service.dart';
import '../solana/solana_rpc.dart';
import '../wallet/mwa_wallet_service.dart';
import '../wallet/privy_wallet_manager.dart';
import '../wallet/session_wallet_signer.dart';
import 'phoenix_rate_limit_retry.dart';

final phoenixOrderServiceProvider = Provider<PhoenixOrderService>((ref) {
  final logger = ref.watch(loggerServiceProvider);
  final authService = ref.watch(phoenixAuthServiceProvider);
  final privyWallet = ref.watch(privyWalletManagerProvider);
  final mwaService = ref.watch(mwaWalletServiceProvider);
  return PhoenixOrderService(
    logger: logger,
    authService: authService,
    privyWallet: privyWallet,
    mwaService: mwaService,
    walletSessionReader: ref.watch(walletSigningSessionReaderProvider),
  );
});

/// Result of an order submission
class OrderResult {
  final bool success;
  final String? txSignature;
  final String? error;
  final double? estimatedLiquidationPrice;

  const OrderResult._({
    required this.success,
    this.txSignature,
    this.error,
    this.estimatedLiquidationPrice,
  });

  factory OrderResult.success(
    String txSignature, {
    double? estimatedLiquidationPrice,
  }) => OrderResult._(
    success: true,
    txSignature: txSignature,
    estimatedLiquidationPrice: estimatedLiquidationPrice,
  );

  factory OrderResult.failure(String error) =>
      OrderResult._(success: false, error: error);
}

/// Builds and submits Phoenix perpetuals orders.
///
/// Flow:
///   1. Call Phoenix API to build instruction bytes (no blockchain state needed)
///   2. Assemble a Solana legacy transaction from those instructions
///   3. Sign with Privy embedded wallet or MWA
///   4. Broadcast via Solana RPC (dream-server proxy)
class PhoenixOrderService {
  final LoggerService _logger;
  final PhoenixAuthService _authService;
  final PrivyWalletManager _privyWallet;
  final MwaWalletService _mwaService;
  final WalletSigningSessionReader? _walletSessionReader;
  late final Dio _dio;
  final solana.RpcClient _rpc = createSolanaRpcClient();

  PhoenixOrderService({
    required LoggerService logger,
    required PhoenixAuthService authService,
    required PrivyWalletManager privyWallet,
    required MwaWalletService mwaService,
    WalletSigningSessionReader? walletSessionReader,
  }) : _logger = logger,
       _authService = authService,
       _privyWallet = privyWallet,
       _mwaService = mwaService,
       _walletSessionReader = walletSessionReader {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.phoenixApiBaseUrl,
        connectTimeout: AppConstants.apiTimeout,
        receiveTimeout: AppConstants.apiTimeout,
        headers: {'Content-Type': 'application/json'},
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final account = _walletSessionReader?.call();
            final requestedAuthority = options.data is Map
                ? (options.data as Map)['authority']
                : null;
            if (account == null ||
                (requestedAuthority != null &&
                    requestedAuthority != account.address)) {
              throw StateError('Wallet session changed. Sign in again.');
            }
            final session = await _authService.getStoredSession(
              walletAddress: account.address,
            );
            final current = _walletSessionReader?.call();
            if (session == null ||
                current?.address != account.address ||
                current?.external != account.external) {
              throw StateError('Reconnect your wallet to Phoenix.');
            }
            options.headers['Authorization'] = 'Bearer ${session.accessToken}';
            handler.next(options);
          } catch (error) {
            handler.reject(
              DioException(
                requestOptions: options,
                error: error,
                message: 'Reconnect your wallet to Phoenix.',
                type: DioExceptionType.cancel,
              ),
            );
          }
        },
        onError: (err, handler) {
          final apiError = _apiErrorFromData(err.response?.data);
          _logger.error(
            'Order HTTP ${err.response?.statusCode}: ${err.requestOptions.path}'
            '${apiError != null ? ' — $apiError' : ''}',
            error: err.response?.data ?? err,
            tag: 'Order',
          );
          handler.next(err);
        },
      ),
    );

    PhoenixRateLimitRetry.attach(_dio);
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Place a market order. [quantity] is the contract size in base asset units.
  /// [transferAmountUsdc] moves already-deposited Phoenix collateral into the
  /// isolated order account (micro-USDC, 10^6 per USDC).
  Future<OrderResult> placeMarketOrder({
    required String authority,
    required String symbol,
    required String side, // 'buy' | 'sell'
    required double quantity,
    int transferAmountUsdc = 0,
    bool isReduceOnly = false,
    double? stopLossPrice,
    double? takeProfitPrice,
    int slippageBps = 50,
  }) async {
    try {
      _logger.info(
        'Building market order: $side $quantity $symbol (slippage ${slippageBps}bps)',
        tag: 'Order',
      );

      final tpSl = _buildTpSl(stopLossPrice, takeProfitPrice);
      final apiSymbol = _toApiSymbol(symbol);
      final body = <String, dynamic>{
        'authority': authority,
        'symbol': apiSymbol,
        'side': side,
        'quantity': quantity,
        if (isReduceOnly) 'isReduceOnly': true,
        if (transferAmountUsdc > 0) 'transferAmount': transferAmountUsdc,
        if (AppConstants.phoenixBuilderAuthority.isNotEmpty)
          'flightBuilderAuthority': AppConstants.phoenixBuilderAuthority,
        if (slippageBps != 50) 'slippageBps': slippageBps,
        'tpSl': ?tpSl,
      };

      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/ix/place-isolated-market-order-enhanced',
        data: body,
      );

      final orderResp = PhoenixEnhancedOrderResponse.fromJson(response.data!);
      _logger.info(
        'Built ${orderResp.instructions.length} instruction(s)',
        tag: 'Order',
      );

      final txSig = await _signAndSubmit(orderResp.instructions, authority);
      return OrderResult.success(
        txSig,
        estimatedLiquidationPrice: orderResp.estimatedLiquidationPrice,
      );
    } catch (e) {
      _logger.error('placeMarketOrder failed', error: e, tag: 'Order');
      return OrderResult.failure(_orderErrorMessage(e));
    }
  }

  /// Close an open position entirely by placing a reverse market order.
  /// [side] is the current position side ('long' or 'short') — we flip it.
  Future<OrderResult> closePosition({
    required String authority,
    required String symbol,
    required String positionSide, // 'long' | 'short'
    required double sizeBase, // position size in base units
  }) async {
    // Closing a long = place a sell; closing a short = place a buy
    final closeSide = positionSide == 'long' ? 'sell' : 'buy';
    _logger.info(
      'Closing $positionSide position: $sizeBase $symbol → $closeSide',
      tag: 'Order',
    );
    return placeMarketOrder(
      authority: authority,
      symbol: symbol,
      side: closeSide,
      quantity: sizeBase,
      isReduceOnly: true,
    );
  }

  /// Cancel a conditional (stop/take-profit) order by its index.
  Future<OrderResult> cancelConditionalOrder({
    required String authority,
    required String symbol,
    required int conditionalOrderIndex,
    required String executionDirection, // 'above' | 'below'
  }) async {
    try {
      _logger.info(
        'Cancelling conditional order #$conditionalOrderIndex for $symbol',
        tag: 'Order',
      );

      final body = <String, dynamic>{
        'authority': authority,
        'conditionalOrderIndex': conditionalOrderIndex,
        'executionDirection': executionDirection,
        'symbol': _toApiSymbol(symbol),
        'traderPdaIndex': 0,
      };

      // Returns a plain list of instruction objects (not wrapped in enhanced response)
      final response = await _dio.post<List<dynamic>>(
        '/v1/ix/cancel-conditional-order',
        data: body,
      );

      final instructions = (response.data ?? [])
          .cast<Map<String, dynamic>>()
          .map(PhoenixInstructionResponse.fromJson)
          .toList();

      if (instructions.isEmpty) {
        return OrderResult.failure('No cancel instructions returned');
      }

      final txSig = await _signAndSubmit(instructions, authority);
      return OrderResult.success(txSig);
    } catch (e) {
      _logger.error('cancelConditionalOrder failed', error: e, tag: 'Order');
      return OrderResult.failure(_orderErrorMessage(e));
    }
  }

  /// Attach (or replace) TP/SL on an existing open position.
  ///
  /// Cancels any existing conditional orders for [symbol] (derived from
  /// [currentOrders]) and then places a reduce-only market order of zero size
  /// that carries the new TP/SL config.
  Future<OrderResult> setPositionTpSl({
    required String authority,
    required String symbol,
    required String positionSide, // 'long' | 'short'
    required List<PhoenixOpenOrder> currentOrders,
    double? stopLossPrice,
    double? takeProfitPrice,
  }) async {
    if (stopLossPrice == null && takeProfitPrice == null) {
      return OrderResult.failure('At least one of TP or SL must be provided');
    }

    try {
      _logger.info('Setting TP/SL for $symbol', tag: 'Order');

      // 1. Cancel all existing conditional orders for this symbol
      final conditionals = currentOrders
          .where((o) => o.isConditional && o.symbol == symbol)
          .toList();

      for (final order in conditionals) {
        if (order.conditionalOrderIndex == null ||
            order.executionDirection == null) {
          continue;
        }
        await cancelConditionalOrder(
          authority: authority,
          symbol: symbol,
          conditionalOrderIndex: order.conditionalOrderIndex!,
          executionDirection: order.executionDirection!,
        );
      }

      // 2. Place a reduce-only zero-size market order to attach new TP/SL.
      // Using the close side so it's reduce-only by nature.
      final closeSide = positionSide == 'long' ? 'sell' : 'buy';
      final tpSl = _buildTpSl(stopLossPrice, takeProfitPrice);
      final apiSymbol = _toApiSymbol(symbol);

      final body = <String, dynamic>{
        'authority': authority,
        'symbol': apiSymbol,
        'side': closeSide,
        'isReduceOnly': true,
        if (AppConstants.phoenixBuilderAuthority.isNotEmpty)
          'flightBuilderAuthority': AppConstants.phoenixBuilderAuthority,
        'tpSl': ?tpSl,
      };

      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/ix/place-isolated-market-order-enhanced',
        data: body,
      );

      final orderResp = PhoenixEnhancedOrderResponse.fromJson(response.data!);
      final txSig = await _signAndSubmit(orderResp.instructions, authority);
      _logger.info('TP/SL set: $txSig', tag: 'Order');
      return OrderResult.success(txSig);
    } catch (e) {
      _logger.error('setPositionTpSl failed', error: e, tag: 'Order');
      return OrderResult.failure(_orderErrorMessage(e));
    }
  }

  /// Add USDC collateral to an existing isolated-margin position.
  ///
  /// [amountUsdc] is the amount in whole USDC (e.g. 50.0 = $50 USDC).
  Future<OrderResult> addCollateral({
    required String authority,
    required String symbol,
    required String positionSide,
    required double amountUsdc,
  }) async {
    if (amountUsdc <= 0) {
      return OrderResult.failure('Amount must be greater than zero');
    }
    try {
      _logger.info(
        'Adding \$${amountUsdc.toStringAsFixed(2)} collateral to $symbol',
        tag: 'Order',
      );

      // transferAmount is in USDC micro-units (10^6 per USDC)
      final transferMicro = (amountUsdc * 1e6).toInt();
      final closeSide = positionSide == 'long' ? 'sell' : 'buy';
      final apiSymbol = _toApiSymbol(symbol);

      final body = <String, dynamic>{
        'authority': authority,
        'symbol': apiSymbol,
        'side': closeSide,
        'isReduceOnly': true,
        'transferAmount': transferMicro,
        if (AppConstants.phoenixBuilderAuthority.isNotEmpty)
          'flightBuilderAuthority': AppConstants.phoenixBuilderAuthority,
      };

      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/ix/place-isolated-market-order-enhanced',
        data: body,
      );

      final orderResp = PhoenixEnhancedOrderResponse.fromJson(response.data!);
      final txSig = await _signAndSubmit(orderResp.instructions, authority);
      _logger.info('Collateral added: $txSig', tag: 'Order');
      return OrderResult.success(txSig);
    } catch (e) {
      _logger.error('addCollateral failed', error: e, tag: 'Order');
      return OrderResult.failure(_orderErrorMessage(e));
    }
  }

  /// Place a limit order. [price] and [quantity] are in native units.
  Future<OrderResult> placeLimitOrder({
    required String authority,
    required String symbol,
    required String side,
    required double price,
    required double quantity,
    bool postOnly = false,
    int transferAmountUsdc = 0,
    double? stopLossPrice,
    double? takeProfitPrice,
  }) async {
    try {
      _logger.info(
        'Building limit order: $side $quantity $symbol @ $price',
        tag: 'Order',
      );

      final tpSl = _buildTpSl(stopLossPrice, takeProfitPrice);
      final apiSymbol = _toApiSymbol(symbol);
      final body = <String, dynamic>{
        'authority': authority,
        'symbol': apiSymbol,
        'side': side,
        'price': price,
        'quantity': quantity,
        'isPostOnly': postOnly,
        if (transferAmountUsdc > 0) 'transferAmount': transferAmountUsdc,
        if (AppConstants.phoenixBuilderAuthority.isNotEmpty)
          'flightBuilderAuthority': AppConstants.phoenixBuilderAuthority,
        'tpSl': ?tpSl,
      };

      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/ix/place-isolated-limit-order-enhanced',
        data: body,
      );

      final orderResp = PhoenixEnhancedOrderResponse.fromJson(response.data!);
      final txSig = await _signAndSubmit(orderResp.instructions, authority);
      return OrderResult.success(txSig);
    } catch (e) {
      _logger.error('placeLimitOrder failed', error: e, tag: 'Order');
      return OrderResult.failure(_orderErrorMessage(e));
    }
  }

  // ---------------------------------------------------------------------------
  // Transaction building + signing
  // ---------------------------------------------------------------------------

  /// Build optional TP/SL map for order requests. Returns null when neither
  /// stop-loss nor take-profit price is provided.
  Map<String, dynamic>? _buildTpSl(double? stopLoss, double? takeProfit) {
    if (stopLoss == null && takeProfit == null) return null;
    return <String, dynamic>{
      'stopLossTriggerPrice': ?stopLoss,
      'stopLossExecutionPrice': ?stopLoss,
      'takeProfitTriggerPrice': ?takeProfit,
      'takeProfitExecutionPrice': ?takeProfit,
    };
  }

  String _toApiSymbol(String symbol) => symbol.endsWith('-PERP')
      ? symbol.substring(0, symbol.length - 5)
      : symbol;

  String _orderErrorMessage(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '').trim();

    // ── Specific, user-friendly patterns ────────────────────────────────────

    // Wallet needs SOL to open a Phoenix trader account for the first time
    if (message.contains('RegisterTrader') &&
        message.contains('insufficient lamports')) {
      return 'Your wallet needs a small amount of SOL (~0.003 SOL) to open a Phoenix account for the first time. Add SOL and try again.';
    }

    // Zero base lots — order size too small for this market
    if ((message.toLowerCase().contains('zero') &&
            message.toLowerCase().contains('lot')) ||
        message.toLowerCase().contains('zerobaselots') ||
        message.toLowerCase().contains('zero base lots')) {
      return 'Order size is below the minimum for this market. Try a larger amount.';
    }

    // Phoenix collateral shortfall
    if (message.contains('TransferCollateralRegular') &&
        message.contains('insufficient collateral for withdrawal')) {
      return 'Not enough collateral for this order after fees and margin. Reduce size or leverage.';
    }

    // Phoenix simulation size/collateral mismatch
    if (message.contains('InstructionError') &&
        message.contains('InsufficientFunds')) {
      return 'Order size exceeds available collateral. Reduce size or leverage.';
    }

    // Generic insufficient lamports / SOL
    if (message.contains('insufficient lamports')) {
      return 'Insufficient SOL in your wallet to cover transaction fees. Add SOL and try again.';
    }

    // Slippage exceeded
    if (message.contains('slippage') || message.contains('SlippageExceeded')) {
      return 'Price moved too fast. Increase your slippage tolerance or try again.';
    }

    // Already registered (shouldn't reach user but just in case)
    if (message.contains('already in use')) {
      return 'Account already registered. Please try your order again.';
    }

    // ── Network / Dio errors ─────────────────────────────────────────────────

    if (error is DioException) {
      final apiMessage = _apiErrorFromData(error.response?.data);
      if (apiMessage != null) return apiMessage;

      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return 'Request timed out. Please try again.';
        case DioExceptionType.connectionError:
          return 'Could not reach Phoenix. Check your connection.';
        case DioExceptionType.badResponse:
          return 'Phoenix rejected the order. Please check the order details.';
        case DioExceptionType.cancel:
          return 'Order was cancelled.';
        case DioExceptionType.badCertificate:
        case DioExceptionType.unknown:
          return 'Order failed. Please try again.';
      }
    }

    // ── Fallback: never show raw JSON to the user ────────────────────────────

    // If the message looks like a raw RPC/JSON blob, replace it entirely.
    if (message.contains('jsonrpc') ||
        message.contains('InstructionError') ||
        message.contains('loadedAccountsDataSize') ||
        message.contains('Program log:')) {
      _logger.error('Raw RPC error swallowed: $message', tag: 'Order');
      return 'Transaction failed. Please try again.';
    }

    return message.isEmpty ? 'Order failed. Please try again.' : message;
  }

  String? _apiErrorFromData(Object? data) {
    final apiMessage = data is Map<String, dynamic>
        ? data['error'] ?? data['message']
        : data;
    if (apiMessage is String && apiMessage.trim().isNotEmpty) {
      return apiMessage.trim();
    }
    return null;
  }

  Future<String> _signAndSubmit(
    List<PhoenixInstructionResponse> instructions,
    String feePayer,
  ) async {
    // 1. Get recent blockhash
    final bh = await _rpc.getLatestBlockhash(
      commitment: solana.Commitment.confirmed,
    );
    final recentBlockhash = bh.value.blockhash;
    _logger.info('Blockhash: $recentBlockhash', tag: 'Order');

    // 2. Build serialized message
    final messageBytes = _buildMessage(
      instructions: instructions,
      feePayer: feePayer,
      recentBlockhash: recentBlockhash,
    );

    // 3. Sign
    final signatureBytes = await _sign(messageBytes, feePayer);

    // 4. Assemble signed tx: compact-u16(1) + sig + message
    final builder = BytesBuilder();
    builder.add(_compactU16(1));
    builder.add(signatureBytes);
    builder.add(messageBytes);
    final signedTx = builder.toBytes();

    // 5. Broadcast
    final txBase64 = base64Encode(signedTx);
    final txSig = await _rpc.sendTransaction(
      txBase64,
      preflightCommitment: solana.Commitment.confirmed,
    );

    _logger.info('Order submitted: $txSig', tag: 'Order');
    return txSig;
  }

  Future<List<int>> _sign(List<int> messageBytes, String authority) async {
    return SessionWalletSigner(
      privy: _privyWallet,
      mwa: _mwaService,
      sessionReader: _walletSessionReader,
    ).signTransactionMessage(authority, Uint8List.fromList(messageBytes));
  }

  // ---------------------------------------------------------------------------
  // Solana message serialization
  // ---------------------------------------------------------------------------

  /// Build a Solana legacy transaction message from Phoenix instruction bytes.
  ///
  /// Message format:
  ///   [header 3 bytes] [accounts] [blockhash 32 bytes] [instructions]
  List<int> _buildMessage({
    required List<PhoenixInstructionResponse> instructions,
    required String feePayer,
    required String recentBlockhash,
  }) {
    // --- Collect all accounts, deduplicating by pubkey ---
    // Properties: signer/writable flags are OR'd across all instructions
    final accounts = <String, _AccountFlags>{
      feePayer: const _AccountFlags(isSigner: true, isWritable: true),
    };

    for (final ix in instructions) {
      for (final key in ix.keys) {
        final pk = key['pubkey'] as String;
        final isSigner = key['isSigner'] as bool? ?? false;
        final isWritable = key['isWritable'] as bool? ?? false;
        if (accounts.containsKey(pk)) {
          final existing = accounts[pk]!;
          accounts[pk] = _AccountFlags(
            isSigner: existing.isSigner || isSigner,
            isWritable: existing.isWritable || isWritable,
          );
        } else {
          accounts[pk] = _AccountFlags(
            isSigner: isSigner,
            isWritable: isWritable,
          );
        }
      }
      // Program IDs are non-signer, non-writable
      if (!accounts.containsKey(ix.programId)) {
        accounts[ix.programId] = const _AccountFlags(
          isSigner: false,
          isWritable: false,
        );
      }
    }

    // --- Sort accounts: (signer+writable) > (signer+readonly) > (writable) > (readonly) ---
    final sorted = accounts.entries.toList()
      ..sort((a, b) {
        if (a.key == feePayer) return -1;
        if (b.key == feePayer) return 1;
        final aScore =
            (a.value.isSigner ? 2 : 0) + (a.value.isWritable ? 1 : 0);
        final bScore =
            (b.value.isSigner ? 2 : 0) + (b.value.isWritable ? 1 : 0);
        return bScore.compareTo(aScore);
      });

    final keys = sorted.map((e) => e.key).toList();
    final idx = {for (var i = 0; i < keys.length; i++) keys[i]: i};

    // --- Count header values ---
    final numSigners = sorted.where((e) => e.value.isSigner).length;
    final numReadonlySigned = sorted
        .where((e) => e.value.isSigner && !e.value.isWritable)
        .length;
    final numReadonlyUnsigned = sorted
        .where((e) => !e.value.isSigner && !e.value.isWritable)
        .length;

    // --- Serialize ---
    final buf = BytesBuilder();

    // Header
    buf.addByte(numSigners);
    buf.addByte(numReadonlySigned);
    buf.addByte(numReadonlyUnsigned);

    // Account keys
    buf.add(_compactU16(keys.length));
    for (final pk in keys) {
      buf.add(base58decode(pk));
    }

    // Recent blockhash
    buf.add(base58decode(recentBlockhash));

    // Instructions
    buf.add(_compactU16(instructions.length));
    for (final ix in instructions) {
      buf.addByte(idx[ix.programId]!);
      buf.add(_compactU16(ix.keys.length));
      for (final key in ix.keys) {
        buf.addByte(idx[key['pubkey'] as String]!);
      }
      buf.add(_compactU16(ix.data.length));
      buf.add(ix.data.map((b) => b & 0xFF).toList());
    }

    return buf.toBytes().toList();
  }

  /// Encode a number as compact-u16 (Solana short-vector format)
  List<int> _compactU16(int value) {
    if (value < 0x80) return [value];
    if (value < 0x4000) return [(value & 0x7F) | 0x80, value >> 7];
    return [(value & 0x7F) | 0x80, ((value >> 7) & 0x7F) | 0x80, value >> 14];
  }
}

class _AccountFlags {
  final bool isSigner;
  final bool isWritable;
  const _AccountFlags({required this.isSigner, required this.isWritable});
}
