import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:privy_flutter/privy_flutter.dart' as privy;

import '../logger_service.dart';
import '../privy_sdk_service.dart';

/// Provider for Privy wallet manager
final privyWalletManagerProvider = Provider<PrivyWalletManager>((ref) {
  final privySdk = ref.watch(privySdkServiceProvider);
  final logger = ref.watch(loggerServiceProvider);
  return PrivyWalletManager(privySdk, logger);
});

/// Wallet information from Privy
class WalletInfo {
  final String address;
  final privy.EmbeddedSolanaWallet embeddedWallet;

  const WalletInfo({required this.address, required this.embeddedWallet});
}

/// Manages Privy embedded Solana wallet operations
/// Handles wallet creation, transaction signing, and message signing
/// NO backend dependencies - all client-side operations
class PrivyWalletManager {
  static const int _maxSignAttempts = 3;

  final PrivySdkService _privySdk;
  final LoggerService _logger;
  Future<void> _signQueue = Future.value();

  PrivyWalletManager(this._privySdk, this._logger);

  /// Get or create embedded Solana wallet for current user
  /// Returns null if user not authenticated
  Future<WalletInfo?> getOrCreateWallet() async {
    try {
      final isAuth = await _privySdk.isAuthenticated();
      if (!isAuth) {
        _logger.warning('Cannot get wallet: user not authenticated');
        return null;
      }

      _logger.info('Getting/creating embedded Solana wallet');
      final wallet = await _privySdk.ensureEmbeddedSolanaWallet();

      if (wallet == null) {
        _logger.error('Failed to create embedded wallet');
        return null;
      }

      _logger.info('Wallet ready: ${wallet.address}');
      return WalletInfo(address: wallet.address, embeddedWallet: wallet);
    } catch (error) {
      _logger.error('Failed to get wallet', error: error);
      return null;
    }
  }

  /// Sign a Solana transaction message
  /// Returns base64-encoded signature
  Future<String?> signTransaction(
    WalletInfo wallet,
    Uint8List transactionMessage,
  ) async {
    try {
      return await _serializeSigning(() async {
        _logger.info(
          'Signing transaction (${transactionMessage.length} bytes)',
          tag: 'WalletManager',
        );

        final messageBase64 = base64Encode(transactionMessage);
        final signatureResult = await _signMessageWithRetry(
          wallet,
          messageBase64,
        );

        if (signatureResult is privy.Success<String>) {
          final signatureBase64 = signatureResult.value;
          final signatureBytes = base64Decode(signatureBase64);

          if (signatureBytes.length != 64) {
            throw Exception(
              'Invalid signature length: ${signatureBytes.length}. Expected 64 bytes',
            );
          }

          _logger.info('Transaction signed successfully', tag: 'WalletManager');
          return signatureBase64;
        } else if (signatureResult is privy.Failure<String>) {
          throw Exception(
            'Privy signing failed: ${signatureResult.error.message}',
          );
        } else {
          throw Exception('Unknown Privy response type');
        }
      });
    } catch (error) {
      _logger.error('Transaction signing failed', error: error);
      return null;
    }
  }

  Future<T> _serializeSigning<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _signQueue = _signQueue.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  /// Sign a pre-built Solana transaction message and return the signature
  /// For use with Bags API that returns transaction messages
  Future<String?> signTransactionMessage({
    required WalletInfo wallet,
    required Uint8List transactionMessage,
  }) async {
    return signTransaction(wallet, transactionMessage);
  }

  /// Sign an arbitrary message (for verification/authentication)
  /// Returns base64-encoded signature
  Future<String?> signMessage(WalletInfo wallet, String message) async {
    try {
      _logger.info('Signing message', tag: 'WalletManager');

      final messageBytes = Uint8List.fromList(utf8.encode(message));
      final signatureBase64 = await signTransaction(wallet, messageBytes);

      if (signatureBase64 != null) {
        _logger.info('Message signed successfully', tag: 'WalletManager');
      }

      return signatureBase64;
    } catch (error) {
      _logger.error('Message signing failed', error: error);
      return null;
    }
  }

  /// Export wallet address (safe to share publicly)
  Future<String?> getWalletAddress() async {
    final wallet = await getOrCreateWallet();
    return wallet?.address;
  }

  /// Returns the Privy wallet ID for the embedded wallet, required by the
  /// server-side copy engine to sign on the user's behalf. Null when no
  /// embedded wallet is available or the SDK did not surface an ID.
  Future<String?> getWalletId() async {
    final wallet = await getOrCreateWallet();
    return wallet?.embeddedWallet.id;
  }

  /// Lets dream-server trade from the embedded wallet by attaching its
  /// key-quorum signer, limited to the Phoenix-only [policyIds]. This is the
  /// on-device consent step before server-side trading can run while the
  /// app is closed.
  ///
  /// Fails closed: with no policy, nothing is attached. A signer that is
  /// already on the wallet is replaced (removed, then added with the
  /// policy), because the SDK cannot read which policies it carries.
  ///
  /// Returns true only when the signer is on the wallet with the policy.
  Future<bool> attachServerSigner({
    required String signerId,
    required List<String> policyIds,
  }) async {
    if (signerId.isEmpty || policyIds.isEmpty) {
      _logger.error('Refusing to attach a server signer with no policy');
      return false;
    }
    final wallet = await getOrCreateWallet();
    if (wallet == null) {
      _logger.error('Cannot attach signer: no embedded wallet');
      return false;
    }
    final embedded = wallet.embeddedWallet;

    Future<String?> add(String id, List<String> policies) async {
      try {
        final result = await embedded.addSigner(
          privy.SignerInput(signerId: id, policyIds: policies),
        );
        if (result is privy.Success<void>) return null;
        if (result is privy.Failure<void>) return result.error.message;
        return 'Unknown Privy response';
      } catch (error) {
        return error.toString();
      }
    }

    Future<bool> remove(String id) async {
      try {
        return await embedded.removeSigner(id) is privy.Success<void>;
      } catch (error) {
        _logger.error('Failed to remove server signer', error: error);
        return false;
      }
    }

    return attachSignerWithPolicy(
      signerId: signerId,
      policyIds: policyIds,
      add: add,
      remove: remove,
      logger: _logger,
    );
  }

  /// Revokes the server's signer from the embedded wallet, disabling all
  /// always-on mirroring. Use when the user turns copy automation fully off.
  Future<bool> detachServerSigner(String signerId) async {
    try {
      final wallet = await getOrCreateWallet();
      if (wallet == null) return false;

      final result = await wallet.embeddedWallet.removeSigner(signerId);
      if (result is privy.Success<void>) {
        _logger.info('Server signer detached', tag: 'WalletManager');
        return true;
      }
      if (result is privy.Failure<void>) {
        _logger.error(
          'Failed to detach server signer: ${result.error.message}',
        );
      }
      return false;
    } catch (error) {
      _logger.error('Failed to detach server signer', error: error);
      return false;
    }
  }

  Future<privy.Result<String>> _signMessageWithRetry(
    WalletInfo wallet,
    String messageBase64,
  ) async {
    Object? lastError;
    StackTrace? lastStackTrace;

    for (var attempt = 1; attempt <= _maxSignAttempts; attempt++) {
      try {
        await _privySdk.waitForReady();
        final result = await wallet.embeddedWallet.provider.signMessage(
          messageBase64,
        );

        if (result is privy.Failure<String> &&
            _isRetryableSigningMessage(result.error.message) &&
            attempt < _maxSignAttempts) {
          _logger.warning(
            'Privy signing ready check failed; retrying ($attempt/$_maxSignAttempts)',
            tag: 'WalletManager',
          );
          await Future.delayed(Duration(milliseconds: 350 * attempt));
          continue;
        }

        return result;
      } catch (error, stackTrace) {
        lastError = error;
        lastStackTrace = stackTrace;

        if (!_isRetryableSigningError(error) || attempt == _maxSignAttempts) {
          rethrow;
        }

        _logger.warning(
          'Privy signing bridge not ready; retrying ($attempt/$_maxSignAttempts)',
          tag: 'WalletManager',
        );
        await Future.delayed(Duration(milliseconds: 350 * attempt));
      }
    }

    Error.throwWithStackTrace(lastError!, lastStackTrace!);
  }

  bool _isRetryableSigningError(Object error) {
    if (error is PlatformException) {
      final code = error.code.toLowerCase();
      final message = error.message?.toLowerCase() ?? '';
      return code.contains('sign_message') &&
          _isRetryableSigningMessage(message);
    }
    return _isRetryableSigningMessage(error.toString());
  }

  bool _isRetryableSigningMessage(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('timed out') ||
        normalized.contains('timeout') ||
        normalized.contains('ready request') ||
        normalized.contains('webview ready') ||
        normalized.contains('awaitready') ||
        normalized.contains('notready') ||
        normalized.contains('not ready');
  }
}

/// Privy rejected `addSigner` because the signer is already on the wallet.
bool isDuplicateSignerError(String message) {
  final lower = message.toLowerCase();
  return lower.contains('duplicate signer') ||
      lower.contains('already been added') ||
      lower.contains('already added');
}

/// The attach rules, apart from the SDK so they can be tested.
///
/// [add] returns null on success or the error message; [remove] returns
/// whether the signer was removed.
///  - No policy: nothing is attached, false.
///  - Added: true.
///  - Already on the wallet: its policies cannot be read, so it is removed
///    and added again with [policyIds]. If either step fails the answer is
///    false; a failed re-add leaves no server signer, which is the safe side.
///  - Any other error: false.
Future<bool> attachSignerWithPolicy({
  required String signerId,
  required List<String> policyIds,
  required Future<String?> Function(String signerId, List<String> policyIds)
  add,
  required Future<bool> Function(String signerId) remove,
  LoggerService? logger,
}) async {
  if (signerId.isEmpty || policyIds.isEmpty) {
    logger?.error('Server signer not attached: no policy');
    return false;
  }
  final policies = List<String>.unmodifiable(policyIds);

  final error = await add(signerId, policies);
  if (error == null) {
    logger?.info('Server signer attached', tag: 'WalletManager');
    return true;
  }
  if (!isDuplicateSignerError(error)) {
    logger?.error('Failed to attach server signer: $error');
    return false;
  }

  logger?.info(
    'Server signer already on the wallet; replacing it with the policy',
    tag: 'WalletManager',
  );
  if (!await remove(signerId)) {
    logger?.error('Could not replace the existing server signer');
    return false;
  }
  final retry = await add(signerId, policies);
  if (retry == null) {
    logger?.info('Server signer re-attached with policy', tag: 'WalletManager');
    return true;
  }
  logger?.error('Failed to re-attach server signer: $retry');
  return false;
}
