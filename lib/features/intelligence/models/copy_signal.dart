import 'smart_copy_models.dart';

/// A leader's new trade, carried by a push notification (Smart Copy alerts).
///
/// Push `data` keys (all strings, as FCM requires):
///   route    = "copy"
///   leader   = leader wallet (base58)
///   symbol   = market, e.g. "SOL" or "SOL-PERP"
///   side     = "long" | "short"
///   leverage = leader's leverage, e.g. "5"
///   label    = optional display name for the leader
///
/// `leaderWallet` / `leaderSide` are accepted too, matching the payload
/// dream-server already writes for copy executions.
class CopySignal {
  final String leader;
  final String symbol;
  final String side;
  final double? leverage;
  final String? label;

  const CopySignal({
    required this.leader,
    required this.symbol,
    required this.side,
    this.leverage,
    this.label,
  });

  static const route = 'copy';

  CopyCheckTarget get target =>
      CopyCheckTarget(symbol: symbol, side: side, leaderLeverage: leverage);

  /// Parses push data. Returns null unless every required field is valid.
  static CopySignal? fromData(Map<String, dynamic> data) {
    String? read(List<String> keys) {
      for (final k in keys) {
        final v = data[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final routeValue = read(['route', 'type'])?.toLowerCase();
    if (routeValue != route && routeValue != 'copy_signal') return null;

    final leader = read(['leader', 'leaderWallet', 'leader_wallet']);
    final rawSymbol = read(['symbol', 'market']);
    final side = normalizeSide(read(['side', 'leaderSide', 'leader_side']));
    if (leader == null || leader.length < 32 || leader.length > 44) {
      return null;
    }
    if (!RegExp(r'^[1-9A-HJ-NP-Za-km-z]+$').hasMatch(leader)) return null;
    if (rawSymbol == null || side == null) return null;
    final symbol = normalizeSymbol(rawSymbol);
    if (!RegExp(r'^[A-Z0-9]{1,12}$').hasMatch(symbol)) return null;

    final leverage = double.tryParse(read(['leverage']) ?? '');
    return CopySignal(
      leader: leader,
      symbol: symbol,
      side: side,
      leverage: leverage != null && leverage > 0 && leverage.isFinite
          ? leverage
          : null,
      label: read(['label', 'leaderLabel', 'leader_label']),
    );
  }

  /// Local notifications carry one string payload; a copy signal travels as
  /// a query string so taps from the tray and from the in-app feed decode the
  /// same way. Any other payload (a bare symbol) returns null.
  static CopySignal? fromPayload(String? payload) {
    if (payload == null || !payload.startsWith('$route?')) return null;
    final params = Uri.splitQueryString(payload.substring(route.length + 1));
    return fromData({'route': route, ...params});
  }

  String toPayload() {
    final params = <String, String>{
      'leader': leader,
      'symbol': symbol,
      'side': side,
      if (leverage != null) 'leverage': _trim(leverage!),
      'label': ?label,
    };
    return '$route?${Uri(queryParameters: params).query}';
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
}
