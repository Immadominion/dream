import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth/client_auth_provider.dart';
import 'mwa_wallet_service.dart';
import 'privy_wallet_manager.dart';

/// The wallet and signing source selected by the current app session.
class WalletSigningSession {
  const WalletSigningSession({required this.address, required this.external});

  final String address;
  final bool external;
}

typedef WalletSigningSessionReader = WalletSigningSession? Function();

/// Read lazily: auth constructs notification services before its own state exists.
/// A signer must also see account changes after its service was constructed.
final walletSigningSessionReaderProvider = Provider<WalletSigningSessionReader>(
  (ref) => () {
    if (!ref.mounted) return null;
    final auth = ref.read(clientAuthProvider);
    final address = auth.walletAddress;
    if (!auth.isAuthenticated || address == null || address.isEmpty) {
      return null;
    }
    return WalletSigningSession(
      address: address,
      external: auth.isExternalWallet,
    );
  },
);

/// Never substitutes an embedded wallet for an external session (or vice versa).
/// Rechecks the session across awaits, so a stale account action cannot be sent.
class SessionWalletSigner {
  SessionWalletSigner({
    required PrivyWalletManager privy,
    required MwaWalletService mwa,
    required WalletSigningSessionReader? sessionReader,
  }) : _privy = privy,
       _mwa = mwa,
       _sessionReader = sessionReader;

  final PrivyWalletManager _privy;
  final MwaWalletService _mwa;
  final WalletSigningSessionReader? _sessionReader;

  WalletSigningSession _session(String authority) {
    final session = _sessionReader?.call();
    if (session == null || session.address != authority || authority.isEmpty) {
      throw StateError('Wallet session changed. Sign in again.');
    }
    return session;
  }

  void _recheck(WalletSigningSession expected) {
    final current = _session(expected.address);
    if (current.external != expected.external) {
      throw StateError('Wallet session changed. Sign in again.');
    }
    if (expected.external && _mwa.connectedPublicKey != expected.address) {
      throw StateError('Reconnect the wallet you signed in with.');
    }
  }

  List<int> _signature(String? encoded) {
    if (encoded == null) throw StateError('Wallet did not sign.');
    final signature = base64Decode(encoded);
    if (signature.length != 64) throw StateError('Invalid wallet signature.');
    return signature;
  }

  Future<List<int>> _sign(
    String authority, {
    required Future<MwaSignResult> Function() externalSign,
    required Future<String?> Function(WalletInfo) embeddedSign,
  }) async {
    final session = _session(authority);
    _recheck(session);
    if (session.external) {
      final result = await externalSign();
      _recheck(session);
      if (!result.success || result.signature == null) {
        throw StateError(result.error ?? 'Wallet did not sign.');
      }
      if (result.signature!.length != 64) {
        throw StateError('Invalid wallet signature.');
      }
      return result.signature!.toList();
    }

    final wallet = await _privy.getOrCreateWallet();
    _recheck(session);
    if (wallet == null || wallet.address != authority) {
      throw StateError(
        'Embedded wallet does not match your signed-in account.',
      );
    }
    final signature = _signature(await embeddedSign(wallet));
    _recheck(session);
    return signature;
  }

  Future<String> signMessage(String authority, String message) async =>
      base64Encode(
        await _sign(
          authority,
          externalSign: () => _mwa.signMessage(message),
          embeddedSign: (wallet) => _privy.signMessage(wallet, message),
        ),
      );

  Future<List<int>> signTransactionMessage(
    String authority,
    Uint8List message,
  ) => _sign(
    authority,
    externalSign: () => _mwa.signTransactionMessage(message),
    embeddedSign: (wallet) => _privy.signTransaction(wallet, message),
  );
}
