import 'dart:convert';

import 'package:dream/core/services/solana/destination_check.dart';
import 'package:dream/core/services/solana/solana_rpc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solana/solana.dart';

const _usdc = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _otherMint = 'So11111111111111111111111111111111111111112';

/// An SPL token account's bytes for [mint], in [state].
List<int> _tokenAccount(String mint, {int state = 1}) {
  final bytes = List<int>.filled(kSplTokenAccountSize, 0);
  bytes.setRange(0, 32, Ed25519HDPublicKey.fromBase58(mint).bytes);
  bytes[108] = state;
  return bytes;
}

void main() {
  late String wallet; // on the curve: a real keypair
  late String pda; // off the curve

  setUpAll(() async {
    wallet = (await Ed25519HDKeyPair.random()).address;
    pda = (await findAssociatedTokenAddress(
      owner: Ed25519HDPublicKey.fromBase58(wallet),
      mint: Ed25519HDPublicKey.fromBase58(_usdc),
    )).toBase58();
  });

  DestinationCheck classify(
    String address, {
    bool exists = true,
    String? owner,
    bool executable = false,
    List<int>? data,
  }) => classifyDestination(
    address: address,
    exists: exists,
    usdcMint: _usdc,
    ownerProgram: owner,
    executable: executable,
    data: data,
  );

  test('not base58 is refused', () {
    final c = classify('not-an-address', exists: false);
    expect(c.kind, DestinationKind.refused);
    expect(c.reason, DestinationMessages.invalid);
  });

  test('a new wallet (nothing on-chain yet) gets its USDC account', () {
    expect(classify(wallet, exists: false).kind, DestinationKind.wallet);
  });

  test('a System-owned wallet gets its USDC account', () {
    expect(
      classify(wallet, owner: kSystemProgramId).kind,
      DestinationKind.wallet,
    );
  });

  test('a PDA is refused, on-chain or not', () {
    expect(classify(pda, exists: false).kind, DestinationKind.refused);
    expect(
      classify(pda, owner: kSystemProgramId).reason,
      DestinationMessages.program,
    );
  });

  test('a USDC token account receives directly', () {
    final c = classify(
      pda,
      owner: kSplTokenProgramId,
      data: _tokenAccount(_usdc),
    );
    expect(c.kind, DestinationKind.usdcTokenAccount);
    expect(c.address, pda);
  });

  test('a token account for another mint is refused', () {
    final c = classify(
      pda,
      owner: kSplTokenProgramId,
      data: _tokenAccount(_otherMint),
    );
    expect(c.isRefused, isTrue);
    expect(c.reason, DestinationMessages.otherToken);
  });

  test('a frozen USDC account is refused', () {
    final c = classify(
      pda,
      owner: kSplTokenProgramId,
      data: _tokenAccount(_usdc, state: 2),
    );
    expect(c.reason, DestinationMessages.closedAccount);
  });

  test('a mint or other Token-program account is refused', () {
    expect(
      classify(
        _usdc,
        owner: kSplTokenProgramId,
        data: List.filled(82, 0),
      ).reason,
      DestinationMessages.program,
    );
  });

  test('anything owned by another program, or a program, is refused', () {
    expect(
      classify(
        wallet,
        owner: 'PhoeNiXZ8ByJGLkxNfZRnkUfjvmuYqLR89jjFHGqdXY',
      ).reason,
      DestinationMessages.program,
    );
    expect(
      classify(
        wallet,
        owner: 'BPFLoaderUpgradeab1e11111111111111111111111',
        executable: true,
      ).reason,
      DestinationMessages.program,
    );
  });

  group('checkUsdcDestination', () {
    setUp(() {
      dotenv.loadFromString(
        envString: 'DREAM_SERVER_URL=https://dream.test\n',
        isOptional: true,
      );
    });

    Future<DestinationCheck> lookUp(
      String address,
      Map<String, dynamic>? account,
      List<String> methods,
    ) {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        methods.add(body['method'] as String);
        expect(request.url.toString(), 'https://dream.test/v1/rpc');
        return http.Response(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': body['id'],
            'result': {
              'context': {'slot': 1},
              'value': account,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      return http.runWithClient(
        () => checkUsdcDestination(
          createSolanaRpcClient(),
          address,
          usdcMint: _usdc,
        ),
        () => client,
      );
    }

    test('reads the account with getAccountInfo through the proxy', () async {
      final methods = <String>[];
      final c = await lookUp(pda, {
        'lamports': 2039280,
        'owner': kSplTokenProgramId,
        'data': [base64Encode(_tokenAccount(_usdc)), 'base64'],
        'executable': false,
        'rentEpoch': 0,
        'space': kSplTokenAccountSize,
      }, methods);
      expect(methods, ['getAccountInfo']);
      expect(c.kind, DestinationKind.usdcTokenAccount);
    });

    test('an address with no account is a new wallet', () async {
      final c = await lookUp(wallet, null, []);
      expect(c.kind, DestinationKind.wallet);
    });
  });
}
