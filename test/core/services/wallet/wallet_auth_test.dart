import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:dream/core/services/wallet/wallet_auth.dart';
import 'package:flutter_test/flutter_test.dart';

const _wallet = '7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU';

/// Records what was signed, and signs it as `sig(message)`.
class _Recorder {
  final messages = <String>[];
  bool refuse = false;

  Future<String?> sign(String wallet, String message) async {
    messages.add(message);
    if (refuse) return null;
    return base64Encode(utf8.encode('sig($message)'));
  }
}

/// A clock that moves on 1 ms each time it is read.
DateTime Function() _tickingClock() {
  var t = DateTime.utc(2026, 12, 11).millisecondsSinceEpoch;
  return () => DateTime.fromMillisecondsSinceEpoch(t++, isUtc: true);
}

/// What the server would check: SHA-256 of the bytes it received.
String _hashOf(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  group('messages', () {
    test('legacy is dream-ai:<address>:<ts>', () {
      expect(
        legacyWalletAuthMessage(_wallet, '1765400000000'),
        'dream-ai:$_wallet:1765400000000',
      );
    });

    test('v1 binds method, path without query, and the body hash', () {
      expect(
        boundWalletAuthMessage(
          address: _wallet,
          timestampMs: '1765400000000',
          method: 'patch',
          path: '/v1/agents/ag_1?x=1#frag',
          bodySha256: kEmptyBodySha256,
        ),
        'dream-server:v1:$_wallet:1765400000000:PATCH:/v1/agents/ag_1:'
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('body hash is lowercase hex SHA-256', () {
      expect(sha256Hex(const []), kEmptyBodySha256);
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('a JSON body is encoded once; no body stays null', () {
      expect(encodeJsonBody(null), isNull);
      expect(
        utf8.decode(encodeJsonBody({'leaderWallet': 'abc', 'n': 1})!),
        '{"leaderWallet":"abc","n":1}',
      );
    });

    test('the signed path is the path Dio sends, base path included', () {
      expect(
        requestPathFor('https://dream.test', '/v1/copy/enable'),
        '/v1/copy/enable',
      );
      expect(
        requestPathFor('https://dream.test/api/', '/v1/copy/enable?a=b'),
        '/api/v1/copy/enable',
      );
    });
  });

  group('WalletAuthSigner', () {
    test('v1 headers are signed fresh for every request', () async {
      final rec = _Recorder();
      final signer = WalletAuthSigner(rec.sign, clock: _tickingClock());
      final body = encodeJsonBody({'leaderWallet': 'abc'});

      final a = await signer.boundHeaders(
        _wallet,
        method: 'POST',
        path: '/v1/copy/disable',
        body: body,
      );
      final b = await signer.boundHeaders(
        _wallet,
        method: 'POST',
        path: '/v1/copy/disable',
        body: body,
      );

      expect(rec.messages, hasLength(2));
      expect(a[kWalletAuthHeaderScheme], kWalletAuthV1);
      expect(a[kWalletAuthHeaderAddress], _wallet);
      expect(
        a[kWalletAuthHeaderTimestamp],
        isNot(b[kWalletAuthHeaderTimestamp]),
      );
      expect(
        a[kWalletAuthHeaderSignature],
        isNot(b[kWalletAuthHeaderSignature]),
      );
      expect(
        rec.messages.first,
        'dream-server:v1:$_wallet:${a[kWalletAuthHeaderTimestamp]}:'
        'POST:/v1/copy/disable:${_hashOf(body!)}',
      );
    });

    test('no body signs the hash of the empty string', () async {
      final rec = _Recorder();
      await WalletAuthSigner(
        rec.sign,
      ).boundHeaders(_wallet, method: 'POST', path: '/v1/x', body: null);
      expect(rec.messages.single, endsWith(':POST:/v1/x:$kEmptyBodySha256'));
    });

    test('v1 refuses to send unsigned', () async {
      final rec = _Recorder()..refuse = true;
      final signer = WalletAuthSigner(rec.sign);
      expect(
        () => signer.boundHeaders(
          _wallet,
          method: 'POST',
          path: '/v1/x',
          body: null,
        ),
        throwsA(isA<WalletSignatureException>()),
      );
    });

    test('legacy headers carry no scheme and never throw', () async {
      final rec = _Recorder()..refuse = true;
      final h = await WalletAuthSigner(rec.sign).legacyHeaders(_wallet);
      expect(h.containsKey(kWalletAuthHeaderScheme), isFalse);
      expect(h[kWalletAuthHeaderSignature], '');
      expect(rec.messages.single, startsWith('dream-ai:$_wallet:'));
    });
  });

  group('sendWithWalletAuth', () {
    Dio dioFor(_Server server) =>
        Dio(BaseOptions(baseUrl: 'https://dream.test'))
          ..httpClientAdapter = server;

    test('signs the hash of the exact bytes it sends', () async {
      final rec = _Recorder();
      final server = _Server((o) => (200, {'ok': true}));

      await sendWithWalletAuth<dynamic>(
        dioFor(server),
        WalletAuthSigner(rec.sign, clock: _tickingClock()),
        walletAddress: _wallet,
        method: 'post',
        path: '/v1/copy/enable',
        bound: true,
        data: {
          'leaderWallet': 'abc',
          'settings': {'copyUSDC': 50.0, 'maxSlippage': 0.005},
        },
      );

      final sent = server.requests.single;
      expect(sent.headers[kWalletAuthHeaderScheme], kWalletAuthV1);
      expect(sent.contentType, startsWith(Headers.jsonContentType));
      expect(jsonDecode(utf8.decode(sent.body)), {
        'leaderWallet': 'abc',
        'settings': {'copyUSDC': 50.0, 'maxSlippage': 0.005},
      });
      expect(
        rec.messages.single,
        endsWith(':POST:/v1/copy/enable:${_hashOf(sent.body)}'),
      );
    });

    test('no body: nothing is sent and the empty hash is signed', () async {
      final rec = _Recorder();
      final server = _Server((o) => (200, {'amountUsd': 5}));

      await sendWithWalletAuth<dynamic>(
        dioFor(server),
        WalletAuthSigner(rec.sign, clock: _tickingClock()),
        walletAddress: _wallet,
        method: 'POST',
        path: '/v1/broadcasters/payout',
        bound: true,
      );

      expect(server.requests.single.body, isEmpty);
      expect(
        rec.messages.single,
        endsWith(':POST:/v1/broadcasters/payout:$kEmptyBodySha256'),
      );
    });

    test('fresh_signature_required gets a new v1 signature, once', () async {
      final rec = _Recorder();
      final server = _Server(
        (o) => o.headers[kWalletAuthHeaderScheme] == kWalletAuthV1
            ? (200, {'ok': true})
            : (401, {'error': kFreshSignatureRequired}),
      );

      final resp = await sendWithWalletAuth<dynamic>(
        dioFor(server),
        WalletAuthSigner(rec.sign, clock: _tickingClock()),
        walletAddress: _wallet,
        method: 'PATCH',
        path: '/v1/agents/ag_1',
        bound: false,
        data: {'budgetUsd': 100},
      );

      expect(resp.statusCode, 200);
      expect(server.requests, hasLength(2));
      // The same bytes both times, and the v1 hash is over them.
      expect(server.requests[1].body, server.requests[0].body);
      expect(rec.messages.first, startsWith('dream-ai:'));
      expect(
        rec.messages.last,
        endsWith(':PATCH:/v1/agents/ag_1:${_hashOf(server.requests[1].body)}'),
      );
    });

    test('a refused v1 signature is never sent again', () async {
      final rec = _Recorder();
      final server = _Server((o) => (401, {'error': kFreshSignatureRequired}));

      await expectLater(
        sendWithWalletAuth<dynamic>(
          dioFor(server),
          WalletAuthSigner(rec.sign, clock: _tickingClock()),
          walletAddress: _wallet,
          method: 'POST',
          path: '/v1/copy/enable',
          bound: true,
          data: {'leaderWallet': 'abc'},
        ),
        throwsA(isA<DioException>()),
      );
      expect(server.requests, hasLength(2));
      final sigs = server.requests
          .map((r) => r.headers[kWalletAuthHeaderSignature])
          .toList();
      expect(sigs[0], isNot(sigs[1]));
      expect(server.requests[1].body, server.requests[0].body);
    });
  });
}

class _Sent {
  _Sent(this.headers, this.contentType, this.body);

  final Map<String, dynamic> headers;
  final String? contentType;
  final List<int> body;
}

/// Answers each request with what [reply] says, and keeps each request's
/// headers and the exact body bytes received.
class _Server implements HttpClientAdapter {
  _Server(this.reply);

  final (int, Object?) Function(RequestOptions) reply;
  final requests = <_Sent>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        body.addAll(chunk);
      }
    }
    requests.add(_Sent(Map.of(options.headers), options.contentType, body));
    final (status, data) = reply(options);
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
