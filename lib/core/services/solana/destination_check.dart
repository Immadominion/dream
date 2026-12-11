import 'package:solana/dto.dart' show BinaryAccountData, Commitment, Encoding;
import 'package:solana/solana.dart'
    show Ed25519HDPublicKey, RpcClient, isPointOnEd25519Curve;

// ─────────────────────────────────────────────────────────────────────────────
// Where USDC may be sent.
//
// A pasted address is looked up on-chain (getAccountInfo) before anything is
// built:
//  - a USDC token account (an exchange deposit address, usually) receives
//    directly, with no new account made for it;
//  - a wallet (owned by the System program, or not on-chain yet, and on the
//    ed25519 curve) receives at its USDC associated token account;
//  - anything else (owned by another program, a program itself, a PDA, a
//    token account for another mint) is refused, because USDC sent there
//    can be lost.
// ─────────────────────────────────────────────────────────────────────────────

const String kSystemProgramId = '11111111111111111111111111111111';
const String kSplTokenProgramId = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';

/// SPL token account layout: mint (32), owner (32), amount (8),
/// delegate (36), state (1) at 108, ... 165 bytes in all.
const int kSplTokenAccountSize = 165;
const int _stateOffset = 108;
const int _stateInitialized = 1;

enum DestinationKind {
  /// A wallet: USDC goes to its associated token account.
  wallet,

  /// A USDC token account: USDC goes straight to it.
  usdcTokenAccount,

  /// Not safe to send to.
  refused,
}

class DestinationCheck {
  final DestinationKind kind;
  final String address;

  /// Why it was refused, in plain words. Null unless [kind] is refused.
  final String? reason;

  const DestinationCheck._(this.kind, this.address, [this.reason]);

  const DestinationCheck.wallet(String address)
    : this._(DestinationKind.wallet, address);

  const DestinationCheck.usdcTokenAccount(String address)
    : this._(DestinationKind.usdcTokenAccount, address);

  const DestinationCheck.refused(String address, String reason)
    : this._(DestinationKind.refused, address, reason);

  bool get isRefused => kind == DestinationKind.refused;
}

class DestinationMessages {
  static const invalid = 'That address is not valid';
  static const program = 'That address belongs to a program, not a wallet';
  static const otherToken = 'That account holds a different token, not USDC';
  static const closedAccount = 'That USDC account cannot receive right now';
}

/// Decides what [address] is from its on-chain account. [exists] is false
/// when getAccountInfo returned nothing (a wallet that was never funded).
DestinationCheck classifyDestination({
  required String address,
  required bool exists,
  required String usdcMint,
  String? ownerProgram,
  bool executable = false,
  List<int>? data,
}) {
  final List<int> key;
  try {
    key = Ed25519HDPublicKey.fromBase58(address).bytes;
  } catch (_) {
    return DestinationCheck.refused(address, DestinationMessages.invalid);
  }
  final onCurve = isPointOnEd25519Curve(key);

  if (!exists) {
    // Nothing on-chain yet. Only a real keypair can sign for what lands at
    // its token account later; a PDA cannot.
    return onCurve
        ? DestinationCheck.wallet(address)
        : DestinationCheck.refused(address, DestinationMessages.program);
  }

  if (executable) {
    return DestinationCheck.refused(address, DestinationMessages.program);
  }

  if (ownerProgram == kSystemProgramId) {
    return onCurve
        ? DestinationCheck.wallet(address)
        : DestinationCheck.refused(address, DestinationMessages.program);
  }

  if (ownerProgram == kSplTokenProgramId) {
    final bytes = data ?? const <int>[];
    if (bytes.length != kSplTokenAccountSize) {
      return DestinationCheck.refused(address, DestinationMessages.program);
    }
    final mint = Ed25519HDPublicKey(bytes.sublist(0, 32)).toBase58();
    if (mint != usdcMint) {
      return DestinationCheck.refused(address, DestinationMessages.otherToken);
    }
    if (bytes[_stateOffset] != _stateInitialized) {
      return DestinationCheck.refused(
        address,
        DestinationMessages.closedAccount,
      );
    }
    return DestinationCheck.usdcTokenAccount(address);
  }

  return DestinationCheck.refused(address, DestinationMessages.program);
}

/// Looks [address] up on-chain and classifies it. Throws if the lookup
/// fails, so the caller never sends on a guess.
Future<DestinationCheck> checkUsdcDestination(
  RpcClient rpc,
  String address, {
  required String usdcMint,
}) async {
  try {
    Ed25519HDPublicKey.fromBase58(address);
  } catch (_) {
    return DestinationCheck.refused(address, DestinationMessages.invalid);
  }
  final result = await rpc.getAccountInfo(
    address,
    encoding: Encoding.base64,
    commitment: Commitment.confirmed,
  );
  final account = result.value;
  if (account == null) {
    return classifyDestination(
      address: address,
      exists: false,
      usdcMint: usdcMint,
    );
  }
  final data = account.data;
  return classifyDestination(
    address: address,
    exists: true,
    usdcMint: usdcMint,
    ownerProgram: account.owner,
    executable: account.executable,
    data: data is BinaryAccountData ? data.data : null,
  );
}
