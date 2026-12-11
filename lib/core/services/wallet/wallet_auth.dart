import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logger_service.dart';
import '../phoenix/phoenix_auth_service.dart';
import 'mwa_wallet_service.dart';
import 'privy_wallet_manager.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Wallet auth for dream-server.
//
// Two schemes, both sent in X-Wallet-Address / X-Wallet-Signature /
// X-Timestamp (base64 Ed25519 over the UTF-8 message):
//
//  - Legacy:  `dream-ai:<address>:<timestampMs>`. Read routes and anything
//             that does not move money. Callers may cache it for a few
//             minutes so an outside wallet is not asked to sign every refresh.
//  - Bound v1: `dream-server:v1:<address>:<timestampMs>:<METHOD>:<path>:
//             <sha256hex(body)>`, plus `X-Wallet-Auth: v1`. Money actions.
//             The hash is over the exact body bytes sent (the empty string
//             when there is no body), so the JSON is encoded once, hashed,
//             and those same bytes are sent. Each v1 signature is single-use
//             on the server: signed fresh for every request, never cached
//             and never reused on a retry.
//
// The server answers 401 `{ "error": "fresh_signature_required" }` when a
// route needs v1 and did not get it (or got a used or stale one);
// [sendWithWalletAuth] signs a new one and sends once more.
// ─────────────────────────────────────────────────────────────────────────────

const String kWalletAuthHeaderAddress = 'X-Wallet-Address';
const String kWalletAuthHeaderSignature = 'X-Wallet-Signature';
const String kWalletAuthHeaderTimestamp = 'X-Timestamp';
const String kWalletAuthHeaderScheme = 'X-Wallet-Auth';
const String kWalletAuthV1 = 'v1';
const String kFreshSignatureRequired = 'fresh_signature_required';

/// The legacy message: `dream-ai:<address>:<timestampMs>`.
String legacyWalletAuthMessage(String address, String timestampMs) =>
    'dream-ai:$address:$timestampMs';

/// SHA-256 of an empty body, lowercase hex.
const String kEmptyBodySha256 =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

/// SHA-256 of [bytes], lowercase hex.
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// The exact bytes to send for a JSON request body, encoded once so the
/// bytes that are hashed are the bytes that go out. Null when there is no
/// body.
Uint8List? encodeJsonBody(Object? data) {
  if (data == null) return null;
  if (data is Uint8List) return data;
  if (data is List<int>) return Uint8List.fromList(data);
  if (data is String) return Uint8List.fromList(utf8.encode(data));
  return Uint8List.fromList(utf8.encode(jsonEncode(data)));
}

/// The bound v1 message. [method] is upper-cased; [path] is the URL path
/// without its query or fragment (e.g. `/v1/agents/42/resume`);
/// [bodySha256] is [sha256Hex] of the body bytes sent.
String boundWalletAuthMessage({
  required String address,
  required String timestampMs,
  required String method,
  required String path,
  required String bodySha256,
}) {
  return 'dream-server:v1:$address:$timestampMs:'
      '${method.toUpperCase()}:${pathWithoutQuery(path)}:$bodySha256';
}

/// [path] with any `?query` and `#fragment` removed.
String pathWithoutQuery(String path) {
  var end = path.length;
  final q = path.indexOf('?');
  if (q >= 0) end = q;
  final h = path.indexOf('#');
  if (h >= 0 && h < end) end = h;
  return path.substring(0, end);
}

/// The URL path Dio sends for [path] on a client whose base URL is
/// [baseUrl], so the signed path always matches the request line (a base
/// URL with its own path prefix included).
String requestPathFor(String baseUrl, String path) =>
    RequestOptions(baseUrl: baseUrl, path: pathWithoutQuery(path)).uri.path;

/// True when the server asked for a fresh bound signature.
bool isFreshSignatureRequired(Object error) {
  if (error is! DioException) return false;
  if (error.response?.statusCode != 401) return false;
  final body = error.response?.data;
  return body is Map && body['error'] == kFreshSignatureRequired;
}

/// The wallet did not sign (declined, unavailable, or no wallet).
class WalletSignatureException implements Exception {
  final String message;
  const WalletSignatureException([this.message = 'The wallet did not sign.']);

  @override
  String toString() => message;
}

/// Signs [message] (UTF-8) with [walletAddress]'s wallet. Returns the base64
/// signature, or null if it could not sign.
typedef WalletMessageSigner =
    Future<String?> Function(String walletAddress, String message);

/// Builds the auth headers for both schemes.
class WalletAuthSigner {
  WalletAuthSigner(
    this._sign, {
    DateTime Function()? clock,
    LoggerService? logger,
  }) : _clock = clock ?? DateTime.now,
       _logger = logger;

  final WalletMessageSigner _sign;
  final DateTime Function() _clock;
  final LoggerService? _logger;

  String _timestamp() => _clock().millisecondsSinceEpoch.toString();

  /// Legacy headers. Never throws: a failed signature is sent empty and the
  /// server answers 401, as before.
  Future<Map<String, String>> legacyHeaders(String walletAddress) async {
    final ts = _timestamp();
    String signature = '';
    try {
      signature =
          await _sign(
            walletAddress,
            legacyWalletAuthMessage(walletAddress, ts),
          ) ??
          '';
    } catch (e) {
      _logger?.error('Wallet auth signing failed: $e', tag: '[WalletAuth]');
    }
    return {
      kWalletAuthHeaderAddress: walletAddress,
      kWalletAuthHeaderSignature: signature,
      kWalletAuthHeaderTimestamp: ts,
    };
  }

  /// Bound v1 headers for one request whose body is exactly [body] (null
  /// or empty for none). Single-use: call again for every send, retries
  /// included. Throws [WalletSignatureException] when the wallet does not
  /// sign, so nothing is sent unsigned.
  Future<Map<String, String>> boundHeaders(
    String walletAddress, {
    required String method,
    required String path,
    required List<int>? body,
  }) async {
    final ts = _timestamp();
    final message = boundWalletAuthMessage(
      address: walletAddress,
      timestampMs: ts,
      method: method,
      path: path,
      bodySha256: body == null || body.isEmpty
          ? kEmptyBodySha256
          : sha256Hex(body),
    );
    String? signature;
    try {
      signature = await _sign(walletAddress, message);
    } catch (e) {
      _logger?.error('Bound auth signing failed: $e', tag: '[WalletAuth]');
    }
    if (signature == null || signature.isEmpty) {
      throw const WalletSignatureException();
    }
    return {
      kWalletAuthHeaderAddress: walletAddress,
      kWalletAuthHeaderSignature: signature,
      kWalletAuthHeaderTimestamp: ts,
      kWalletAuthHeaderScheme: kWalletAuthV1,
    };
  }
}

/// Sends one dream-server request with wallet auth.
///
/// [bound] picks v1 for money routes. [data] is encoded to JSON once and
/// the same bytes are hashed, signed and sent, on the retry too. A 401
/// `fresh_signature_required` (a route that turned out to need v1, or a
/// used or stale signature) gets a new v1 signature and is sent once more;
/// a second refusal is thrown. [legacyHeaders] lets a caller supply cached
/// legacy headers.
Future<Response<T>> sendWithWalletAuth<T>(
  Dio dio,
  WalletAuthSigner signer, {
  required String walletAddress,
  required String method,
  required String path,
  required bool bound,
  Object? data,
  Map<String, dynamic>? queryParameters,
  Future<Map<String, String>> Function()? legacyHeaders,
}) async {
  final verb = method.toUpperCase();
  final signedPath = requestPathFor(dio.options.baseUrl, path);
  final body = encodeJsonBody(data);

  // A new signature each call: the server accepts each v1 signature once.
  Future<Map<String, String>> boundHeaders() => signer.boundHeaders(
    walletAddress,
    method: verb,
    path: signedPath,
    body: body,
  );

  Future<Response<T>> send(Map<String, String> headers) => dio.request<T>(
    path,
    data: body,
    queryParameters: queryParameters,
    options: Options(
      method: verb,
      headers: headers,
      contentType: body == null ? null : Headers.jsonContentType,
    ),
  );

  final first = bound
      ? await boundHeaders()
      : await (legacyHeaders?.call() ?? signer.legacyHeaders(walletAddress));
  try {
    return await send(first);
  } on DioException catch (e) {
    if (!isFreshSignatureRequired(e)) rethrow;
    return send(await boundHeaders());
  }
}

/// Signs with whichever wallet the user signed in with: the connected
/// outside wallet (MWA) when that is the session, otherwise the Dream
/// embedded wallet (Privy). Both sign the UTF-8 bytes of the message.
final walletAuthSignerProvider = Provider<WalletAuthSigner>((ref) {
  final logger = ref.watch(loggerServiceProvider);
  final privyWallet = ref.watch(privyWalletManagerProvider);
  final mwa = ref.watch(mwaWalletServiceProvider);
  final phoenixAuth = ref.watch(phoenixAuthServiceProvider);

  Future<String?> sign(String walletAddress, String message) async {
    final isMwa =
        phoenixAuth.persistedWalletType == 'mwa' &&
        mwa.connectedPublicKey == walletAddress;
    if (isMwa) {
      final result = await mwa.signMessage(message);
      final sig = result.signature;
      if (!result.success || sig == null) return null;
      return base64Encode(sig);
    }
    final wallet = await privyWallet.getOrCreateWallet();
    if (wallet == null) return null;
    return privyWallet.signMessage(wallet, message);
  }

  return WalletAuthSigner(sign, logger: logger);
});
