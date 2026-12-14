import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dream/core/services/wallet/mwa_wallet_service.dart';
import 'package:dream/core/services/wallet/privy_wallet_manager.dart';
import 'package:dream/core/services/wallet/session_wallet_signer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privy_flutter/privy_flutter.dart' as privy;

class _Embedded implements privy.EmbeddedSolanaWallet {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Privy implements PrivyWalletManager {
  int lookups = 0;
  int signatures = 0;
  String address = 'owner';
  Completer<WalletInfo?>? pending;

  WalletInfo get wallet =>
      WalletInfo(address: address, embeddedWallet: _Embedded());

  @override
  Future<WalletInfo?> getOrCreateWallet() async {
    lookups++;
    return pending == null ? wallet : pending!.future;
  }

  @override
  Future<String?> signMessage(WalletInfo wallet, String message) async {
    signatures++;
    return base64Encode(List.filled(64, 1));
  }

  @override
  Future<String?> signTransaction(WalletInfo wallet, Uint8List message) =>
      signMessage(wallet, 'transaction');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mwa implements MwaWalletService {
  String? address;
  int signatures = 0;
  Completer<MwaSignResult>? pending;

  @override
  String? get connectedPublicKey => address;

  @override
  Future<MwaSignResult> signMessage(String message) async {
    signatures++;
    return pending == null
        ? MwaSignResult.success(Uint8List(64))
        : pending!.future;
  }

  @override
  Future<MwaSignResult> signTransactionMessage(Uint8List message) =>
      signMessage('transaction');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Privy embedded;
  late _Mwa external;
  WalletSigningSession? session;
  late SessionWalletSigner signer;

  setUp(() {
    embedded = _Privy();
    external = _Mwa();
    session = const WalletSigningSession(address: 'owner', external: true);
    signer = SessionWalletSigner(
      privy: embedded,
      mwa: external,
      sessionReader: () => session,
    );
  });

  for (final transaction in [false, true]) {
    final kind = transaction ? 'transaction' : 'request';
    Future<Object> sign() => transaction
        ? signer.signTransactionMessage('owner', Uint8List.fromList([1, 2, 3]))
        : signer.signMessage('owner', 'challenge');

    test('$kind: disconnected external never consults Privy', () async {
      await expectLater(sign(), throwsStateError);
      expect(embedded.lookups, 0);
      expect(embedded.signatures, 0);
      expect(external.signatures, 0);
    });

    test('$kind: another MWA account never falls back to Privy', () async {
      external.address = 'another-account';
      await expectLater(sign(), throwsStateError);
      expect(embedded.lookups, 0);
      expect(external.signatures, 0);
    });

    test('$kind: external session signs only through its MWA wallet', () async {
      external.address = 'owner';
      await sign();
      expect(external.signatures, 1);
      expect(embedded.lookups, 0);
    });

    test('$kind: embedded session ignores leftover MWA connection', () async {
      session = const WalletSigningSession(address: 'owner', external: false);
      external.address = 'owner';
      await sign();
      expect(embedded.signatures, 1);
      expect(external.signatures, 0);
    });

    test('$kind: wrong embedded account is refused before signing', () async {
      session = const WalletSigningSession(address: 'owner', external: false);
      embedded.address = 'another-account';
      await expectLater(sign(), throwsStateError);
      expect(embedded.signatures, 0);
    });

    test(
      '$kind: account switch during wallet lookup cancels signing',
      () async {
        session = const WalletSigningSession(address: 'owner', external: false);
        embedded.pending = Completer<WalletInfo?>();
        final result = sign();
        final expectation = expectLater(result, throwsStateError);
        session = const WalletSigningSession(
          address: 'another-account',
          external: false,
        );
        embedded.pending!.complete(embedded.wallet);
        await expectation;
        expect(embedded.signatures, 0);
      },
    );

    test('$kind: sign-out during wallet prompt discards signature', () async {
      external.address = 'owner';
      external.pending = Completer<MwaSignResult>();
      final result = sign();
      final expectation = expectLater(result, throwsStateError);
      session = null;
      external.pending!.complete(MwaSignResult.success(Uint8List(64)));
      await expectation;
      expect(embedded.lookups, 0);
    });

    test(
      '$kind: session source switch at same address cancels signing',
      () async {
        session = const WalletSigningSession(address: 'owner', external: false);
        embedded.pending = Completer<WalletInfo?>();
        final expectation = expectLater(sign(), throwsStateError);
        session = const WalletSigningSession(address: 'owner', external: true);
        external.address = 'owner';
        embedded.pending!.complete(embedded.wallet);
        await expectation;
        expect(embedded.signatures, 0);
      },
    );
  }

  test('requested owner must be the current session wallet', () async {
    await expectLater(
      signer.signMessage('stranger', 'challenge'),
      throwsStateError,
    );
    expect(embedded.lookups, 0);
    expect(external.signatures, 0);
  });

  test('a caller without an active-session reader cannot sign', () async {
    final detached = SessionWalletSigner(
      privy: embedded,
      mwa: external,
      sessionReader: null,
    );
    await expectLater(
      detached.signMessage('owner', 'challenge'),
      throwsStateError,
    );
    expect(embedded.lookups, 0);
  });
}
