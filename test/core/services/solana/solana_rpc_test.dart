import 'dart:convert';
import 'dart:io';

import 'package:dream/core/constants/app_constants.dart';
import 'package:dream/core/services/solana/solana_rpc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// JSON-RPC answers by method; records every call.
class _Rpc {
  _Rpc(this.answer);

  final Object? Function(String method, List<dynamic> params, int call) answer;
  final requests = <http.Request>[];
  final methods = <String>[];

  late final client = MockClient((request) async {
    requests.add(request);
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final method = body['method'] as String;
    methods.add(method);
    final result = answer(
      method,
      (body['params'] as List?) ?? const [],
      methods.length,
    );
    return http.Response(
      jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}),
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

Map<String, dynamic> _statuses(Map<String, dynamic>? status) => {
  'context': {'slot': 1},
  'value': [status],
};

void main() {
  setUp(() {
    dotenv.loadFromString(
      envString: 'DREAM_SERVER_URL=https://dream.test\n',
      isOptional: true,
    );
  });

  test('every method the app uses is on the proxy allowlist', () {
    expect(kRpcMethodsUsedByApp.difference(kRpcProxyAllowedMethods), isEmpty);
    // Not forwarded by the proxy, so the app must not call it.
    expect(kRpcMethodsUsedByApp, isNot(contains('getProgramAccounts')));
  });

  test('the proxy URL is dream-server /v1/rpc with no key', () {
    expect(AppConstants.solanaRpcProxyUrl, 'https://dream.test/v1/rpc');
    final uri = Uri.parse(AppConstants.solanaRpcProxyUrl);
    expect(uri.query, isEmpty);
  });

  test('calls go to the proxy, with no key anywhere in the request', () async {
    final rpc = _Rpc(
      (method, params, _) => {
        'context': {'slot': 1},
        'value': 42,
      },
    );
    await http.runWithClient(() async {
      final balance = await createSolanaRpcClient().getBalance(
        '7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU',
      );
      expect(balance.value, 42);
    }, () => rpc.client);

    final request = rpc.requests.single;
    expect(request.method, 'POST');
    expect(request.url.toString(), 'https://dream.test/v1/rpc');
    expect(rpc.methods.single, 'getBalance');
    expect(kRpcProxyAllowedMethods, contains(rpc.methods.single));
    final everything = '${request.url} ${request.headers} ${request.body}'
        .toLowerCase();
    expect(everything, isNot(contains('api-key')));
    expect(everything, isNot(contains('helius')));
  });

  test('no source file in lib/ still names the RPC provider key', () {
    final hits = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) {
          final text = f.readAsStringSync();
          return text.contains('HELIUS_API_KEY') ||
              text.contains('api-key=') ||
              text.contains('wss://mainnet.helius');
        })
        .map((f) => f.path)
        .toList();
    expect(hits, isEmpty);
  });

  group('waitForSignature', () {
    const sig = '5j7s1QjmRKFuDbCWMRVRNibSV2VAAEcNKP6HWU7GwPdXkBZvhz8n4vQl';

    Future<void> run(_Rpc rpc, {int maxAttempts = 5}) => http.runWithClient(
      () => waitForSignature(
        createSolanaRpcClient(),
        sig,
        maxAttempts: maxAttempts,
        interval: Duration.zero,
      ),
      () => rpc.client,
    );

    test('polls getSignatureStatuses until confirmed', () async {
      final rpc = _Rpc(
        (method, params, call) => call < 3
            ? _statuses(null)
            : _statuses({
                'slot': 1,
                'confirmations': 1,
                'err': null,
                'confirmationStatus': 'confirmed',
              }),
      );
      await run(rpc);
      expect(rpc.methods, everyElement('getSignatureStatuses'));
      expect(rpc.methods, hasLength(3));
    });

    test('an on-chain error is thrown as failed', () async {
      final rpc = _Rpc(
        (method, params, call) => _statuses({
          'slot': 1,
          'confirmations': 1,
          'err': {
            'InstructionError': [0, 'Custom'],
          },
          'confirmationStatus': 'confirmed',
        }),
      );
      await expectLater(run(rpc), throwsA(isA<TransactionFailedException>()));
    });

    test('no status in time is thrown as not confirmed', () async {
      final rpc = _Rpc((method, params, call) => _statuses(null));
      await expectLater(
        run(rpc, maxAttempts: 3),
        throwsA(isA<TransactionNotConfirmedException>()),
      );
      expect(rpc.methods, hasLength(3));
    });
  });
}
