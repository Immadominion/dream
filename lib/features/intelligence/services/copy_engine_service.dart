import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/services/wallet/wallet_auth.dart';
import '../models/intelligence_models.dart';

final copyEngineServiceProvider = Provider<CopyEngineService>((ref) {
  return CopyEngineService(
    logger: ref.watch(loggerServiceProvider),
    signer: ref.watch(walletAuthSignerProvider),
  );
});

/// A single server-side copy subscription as reported by dream-server.
class CopySubscriptionRecord {
  final String leaderWallet;
  final String status; // 'active' | 'paused'
  final CopySettings settings;

  const CopySubscriptionRecord({
    required this.leaderWallet,
    required this.status,
    required this.settings,
  });

  bool get isActive => status == 'active';

  factory CopySubscriptionRecord.fromJson(Map<String, dynamic> j) {
    final rawSettings = j['settings'];
    return CopySubscriptionRecord(
      leaderWallet: (j['leaderWallet'] as String?) ?? '',
      status: (j['status'] as String?) ?? 'paused',
      settings: rawSettings is Map<String, dynamic>
          ? CopySettings.fromJson(rawSettings)
          : const CopySettings(),
    );
  }
}

/// Describes the signer the client must attach on-device (via Privy
/// `addSigner`) so the server can mirror trades while the app is closed.
class SignerConfig {
  final String signerId;
  final List<String> policyIds;

  const SignerConfig({required this.signerId, required this.policyIds});

  bool get isConfigured => signerId.isNotEmpty;

  factory SignerConfig.fromJson(Map<String, dynamic> j) {
    return SignerConfig(
      signerId: (j['signerId'] as String?) ?? '',
      policyIds:
          (j['policyIds'] as List?)?.whereType<String>().toList() ?? const [],
    );
  }
}

/// Client for the always-on copy engine backend (dream-server).
///
/// Reads (GET) use the legacy wallet signature. Every other `/v1/copy/*`
/// call moves money or changes what the server may do with it, so it is
/// signed with bound auth v1: a fresh signature over the method and path,
/// per request (see core/services/wallet/wallet_auth.dart).
class CopyEngineService {
  final LoggerService _logger;
  final WalletAuthSigner _signer;
  final Dio _dio;

  CopyEngineService({
    required LoggerService logger,
    required WalletAuthSigner signer,
    Dio? dio,
  }) : _logger = logger,
       _signer = signer,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: AppConstants.dreamServerUrl,
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 30),
               headers: {'Content-Type': 'application/json'},
             ),
           );

  Future<Response<dynamic>> _get(String walletAddress, String path) =>
      sendWithWalletAuth<dynamic>(
        _dio,
        _signer,
        walletAddress: walletAddress,
        method: 'GET',
        path: path,
        bound: false,
      );

  Future<Response<dynamic>> _post(
    String walletAddress,
    String path, {
    Object? data,
  }) => sendWithWalletAuth<dynamic>(
    _dio,
    _signer,
    walletAddress: walletAddress,
    method: 'POST',
    path: path,
    bound: true,
    data: data,
  );

  /// Lists the server-side subscriptions for [walletAddress].
  Future<List<CopySubscriptionRecord>> fetchSubscriptions(
    String walletAddress,
  ) async {
    final resp = await _get(walletAddress, '/v1/copy/subscriptions');
    final list = (resp.data?['subscriptions'] as List?) ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(CopySubscriptionRecord.fromJson)
        .toList();
  }

  /// Fetches the signer the client must attach on-device before enabling
  /// always-on mirroring.
  Future<SignerConfig> fetchSignerConfig(String walletAddress) async {
    final resp = await _get(walletAddress, '/v1/copy/signer-config');
    final data = resp.data;
    if (data is Map<String, dynamic>) return SignerConfig.fromJson(data);
    return const SignerConfig(signerId: '', policyIds: []);
  }

  /// Fetches the follower's GLOBAL copy-points balance (Postgres source of
  /// truth). Opens consume one point across all leaders; closes are free.
  Future<int> fetchPoints(String walletAddress) async {
    final resp = await _get(walletAddress, '/v1/copy/points');
    return (resp.data?['points'] as num?)?.toInt() ?? 0;
  }

  /// Credits copy-points from a confirmed on-chain SOL payment. The server
  /// re-verifies the payment and decides how many points to grant — we only
  /// pass the [txSignature]. Returns the new global balance. Idempotent on the
  /// server, so retrying the same signature is safe.
  Future<int> creditPurchase({
    required String walletAddress,
    required String txSignature,
  }) async {
    final resp = await _post(
      walletAddress,
      '/v1/copy/points/credit',
      data: {'txSignature': txSignature},
    );
    _logger.info('Credited copy points from $txSignature', tag: '[CopyEngine]');
    return (resp.data?['points'] as num?)?.toInt() ?? 0;
  }

  /// Registers the embedded wallet as a server signer. [privyWalletId] is the
  /// Privy wallet ID (`EmbeddedWallet.id`) the server uses to sign mirrors.
  /// Returns the follower's current global points balance (the server grants a
  /// one-time free allotment on first registration).
  Future<int> registerSigner({
    required String walletAddress,
    required String privyWalletId,
  }) async {
    final resp = await _post(
      walletAddress,
      '/v1/copy/register-signer',
      data: {'privyWalletId': privyWalletId},
    );
    _logger.info('Registered server signer', tag: '[CopyEngine]');
    return (resp.data?['points'] as num?)?.toInt() ?? 0;
  }

  /// Enables (or updates) always-on mirroring of [leaderWallet].
  Future<void> enable({
    required String walletAddress,
    required String leaderWallet,
    required CopySettings settings,
    String? privyWalletId,
  }) async {
    await _post(
      walletAddress,
      '/v1/copy/enable',
      data: {
        'leaderWallet': leaderWallet,
        'privyWalletId': ?privyWalletId,
        'settings': settings.toJson(),
      },
    );
    _logger.info('Enabled server copy of $leaderWallet', tag: '[CopyEngine]');
  }

  /// Pauses server-side mirroring of [leaderWallet].
  Future<void> disable({
    required String walletAddress,
    required String leaderWallet,
  }) async {
    await _post(
      walletAddress,
      '/v1/copy/disable',
      data: {'leaderWallet': leaderWallet},
    );
    _logger.info('Disabled server copy of $leaderWallet', tag: '[CopyEngine]');
  }
}
