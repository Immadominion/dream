import 'package:solana/solana.dart';
import 'package:tld_parser/tld_parser.dart';

import '../logger_service.dart';
import 'solana_rpc.dart';

/// Resolves Solana wallet addresses to human-readable domain names via the
/// AllDomains ANS Protocol (`tld_parser`), reading the chain through the RPC
/// proxy.
///
/// Only the wallet's main domain (the one it set for reverse lookup) is
/// read: that takes getAccountInfo alone. Searching every TLD for any domain
/// the wallet owns needs getProgramAccounts, which the proxy does not
/// forward, so a wallet with no main domain shows its address.
class WalletNameService {
  static final _logger = LoggerService();

  static TldParser? _parser;

  static TldParser _getParser() {
    _parser ??= TldParser(createSolanaRpcClient());
    return _parser!;
  }

  /// Resolves [walletAddress] to its main AllDomains name.
  ///
  /// Returns the domain string (e.g. `"benji.skr"`) or `null` when:
  /// - The wallet has no main domain set
  /// - The RPC call fails or times out
  static Future<String?> resolveWalletName(String walletAddress) async {
    if (walletAddress.isEmpty) return null;

    try {
      final pubkey = Ed25519HDPublicKey.fromBase58(walletAddress);
      final mainDomain = await _getParser().tryGetMainDomain(pubkey);
      if (mainDomain != null) {
        _logger.info(
          'Resolved $walletAddress to ${mainDomain.fullDomain}',
          tag: '[WalletName]',
        );
        return mainDomain.fullDomain;
      }
      return null;
    } catch (e) {
      _logger.error('AllDomains resolution error: $e', tag: '[WalletName]');
      return null;
    }
  }
}
