// Smart Copy data models (Long Tail entry, from 1 Dec 2026).
//
// These mirror the dream-server `/v1/intel/*` contract in
// docs/LONGTAIL-SMART-COPY.md one-to-one. All amounts are USD numbers and all
// percentages are plain percent (2.5 means 2.5%). Parsing is tolerant: a
// missing or malformed number becomes null and is shown as "--", never as 0.

/// Copied positions open at 1x today: dream-server's copy engine sends
/// `copyUSDC` as isolated collateral and buys `copyUSDC / entryPrice` of the
/// asset, so the copy's notional equals the copy amount. The market check is
/// asked for that exact position. Change this only together with the engine.
const double kCopyEngineLeverage = 1.0;

enum TraderKind {
  person,
  bot,
  unknown;

  static TraderKind parse(Object? raw) => switch (_str(raw)?.toLowerCase()) {
    'person' || 'human' => TraderKind.person,
    'bot' || 'maker' || 'market_maker' => TraderKind.bot,
    _ => TraderKind.unknown,
  };
}

enum TraderSource {
  chain,
  broadcaster;

  static TraderSource parse(Object? raw) =>
      _str(raw)?.toLowerCase() == 'broadcaster'
      ? TraderSource.broadcaster
      : TraderSource.chain;
}

enum TraderSort {
  pnl7d('pnl7d', '7d PnL'),
  pnl30d('pnl30d', '30d PnL'),
  winRate('winRate', 'Win rate');

  const TraderSort(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

/// One open perps position as the intel endpoints describe it.
class IntelPosition {
  final String symbol;
  final String side; // 'long' | 'short'
  final double? sizeUsd;
  final double? leverage;
  final double? entryPrice;
  final double? uPnlUsd;

  const IntelPosition({
    required this.symbol,
    required this.side,
    this.sizeUsd,
    this.leverage,
    this.entryPrice,
    this.uPnlUsd,
  });

  bool get isLong => side == 'long';

  factory IntelPosition.fromJson(Map<String, dynamic> j) => IntelPosition(
    symbol: normalizeSymbol(_str(j['symbol']) ?? ''),
    side: normalizeSide(j['side']) ?? 'long',
    sizeUsd: _num(j['sizeUsd']),
    leverage: _num(j['leverage']),
    entryPrice: _num(j['entryPrice']),
    uPnlUsd: _num(j['uPnlUsd']),
  );
}

/// One row of `GET /v1/intel/traders`.
class IntelTrader {
  final String address;
  final TraderSource source;
  final String? label;
  final TraderKind kind;
  final double? pnl7dUsd;
  final double? pnl30dUsd;
  final double? winRatePct;
  final int? trades30d;
  final double? maxDrawdownPct;
  final double? collateralUsd;
  final DateTime? lastTradeAt;
  final List<IntelPosition> openPositions;

  /// Holds a Seeker Genesis Token. Missing from the server reads as false.
  final bool seeker;

  const IntelTrader({
    required this.address,
    this.source = TraderSource.chain,
    this.label,
    this.kind = TraderKind.unknown,
    this.pnl7dUsd,
    this.pnl30dUsd,
    this.winRatePct,
    this.trades30d,
    this.maxDrawdownPct,
    this.collateralUsd,
    this.lastTradeAt,
    this.openPositions = const [],
    this.seeker = false,
  });

  bool get isBroadcaster => source == TraderSource.broadcaster;
  bool get isBot => kind == TraderKind.bot;

  double? metric(TraderSort sort) => switch (sort) {
    TraderSort.pnl7d => pnl7dUsd,
    TraderSort.pnl30d => pnl30dUsd,
    TraderSort.winRate => winRatePct,
  };

  IntelTrader copyWith({String? label, TraderSource? source}) => IntelTrader(
    address: address,
    source: source ?? this.source,
    label: label ?? this.label,
    kind: kind,
    pnl7dUsd: pnl7dUsd,
    pnl30dUsd: pnl30dUsd,
    winRatePct: winRatePct,
    trades30d: trades30d,
    maxDrawdownPct: maxDrawdownPct,
    collateralUsd: collateralUsd,
    lastTradeAt: lastTradeAt,
    openPositions: openPositions,
    seeker: seeker,
  );

  /// Null when the row has no usable address.
  static IntelTrader? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final address = _str(j['address']);
    if (address == null || address.length < 32) return null;
    return IntelTrader(
      address: address,
      source: TraderSource.parse(j['source']),
      label: _str(j['label']),
      kind: TraderKind.parse(j['kind']),
      pnl7dUsd: _num(j['pnl7dUsd']),
      pnl30dUsd: _num(j['pnl30dUsd']),
      winRatePct: _num(j['winRatePct']),
      trades30d: _int(j['trades30d']),
      maxDrawdownPct: _num(j['maxDrawdownPct']),
      collateralUsd: _num(j['collateralUsd']),
      lastTradeAt: _date(j['lastTradeAt']),
      openPositions: _list(j['openPositions'], IntelPosition.fromJson),
      seeker: j['seeker'] == true,
    );
  }
}

class IntelTradersResponse {
  final List<IntelTrader> traders;
  final DateTime? updatedAt;
  final String attribution;

  const IntelTradersResponse({
    required this.traders,
    this.updatedAt,
    this.attribution = kCoinGeckoAttribution,
  });

  factory IntelTradersResponse.fromJson(Map<String, dynamic> j) =>
      IntelTradersResponse(
        traders: (j['traders'] is List ? j['traders'] as List : const [])
            .map(IntelTrader.tryParse)
            .whereType<IntelTrader>()
            .toList(growable: false),
        updatedAt: _date(j['updatedAt']),
        attribution: _attribution(j['attribution']),
      );
}

// ── Wallet report ────────────────────────────────────────────────────────────

class PerpsRecord {
  final bool found;
  final double? collateralUsd;
  final double? uPnlUsd;
  final double? pnl7dUsd;
  final double? pnl30dUsd;
  final double? winRatePct;
  final int? trades30d;
  final List<IntelPosition> openPositions;

  const PerpsRecord({
    this.found = false,
    this.collateralUsd,
    this.uPnlUsd,
    this.pnl7dUsd,
    this.pnl30dUsd,
    this.winRatePct,
    this.trades30d,
    this.openPositions = const [],
  });

  factory PerpsRecord.fromJson(Object? raw) {
    if (raw is! Map) return const PerpsRecord();
    final j = raw.cast<String, dynamic>();
    return PerpsRecord(
      found: j['found'] == true,
      collateralUsd: _num(j['collateralUsd']),
      uPnlUsd: _num(j['uPnlUsd']),
      pnl7dUsd: _num(j['pnl7dUsd']),
      pnl30dUsd: _num(j['pnl30dUsd']),
      winRatePct: _num(j['winRatePct']),
      trades30d: _int(j['trades30d']),
      openPositions: _list(j['openPositions'], IntelPosition.fromJson),
    );
  }
}

class TokenPnl {
  final String symbol;
  final double? realizedPnlUsd;

  const TokenPnl({required this.symbol, this.realizedPnlUsd});

  static TokenPnl? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final symbol = _str(raw['symbol']);
    if (symbol == null) return null;
    return TokenPnl(
      symbol: symbol,
      realizedPnlUsd: _num(raw['realizedPnlUsd']),
    );
  }
}

class SpotRecord {
  final bool found;
  final double? realizedPnlUsd;
  final double? unrealizedPnlUsd;
  final int? tokens;
  final List<TokenPnl> best;
  final List<TokenPnl> worst;
  final int? trades30d;
  final DateTime? lastTradeAt;

  const SpotRecord({
    this.found = false,
    this.realizedPnlUsd,
    this.unrealizedPnlUsd,
    this.tokens,
    this.best = const [],
    this.worst = const [],
    this.trades30d,
    this.lastTradeAt,
  });

  factory SpotRecord.fromJson(Object? raw) {
    if (raw is! Map) return const SpotRecord();
    final j = raw.cast<String, dynamic>();
    List<TokenPnl> tokens(Object? v) => (v is List ? v : const [])
        .map(TokenPnl.tryParse)
        .whereType<TokenPnl>()
        .toList(growable: false);
    return SpotRecord(
      found: j['found'] == true,
      realizedPnlUsd: _num(j['realizedPnlUsd']),
      unrealizedPnlUsd: _num(j['unrealizedPnlUsd']),
      tokens: _int(j['tokens']),
      best: tokens(j['best']),
      worst: tokens(j['worst']),
      trades30d: _int(j['trades30d']),
      lastTradeAt: _date(j['lastTradeAt']),
    );
  }
}

/// `GET /v1/intel/wallet/:address`
class WalletReport {
  final String address;
  final TraderKind kind;
  final List<String> kindReasons;
  final PerpsRecord perps;
  final SpotRecord spot;
  final List<String> read;
  final DateTime? updatedAt;
  final String attribution;

  /// Holds a Seeker Genesis Token. Missing reads as false.
  final bool seeker;

  const WalletReport({
    required this.address,
    this.kind = TraderKind.unknown,
    this.kindReasons = const [],
    this.perps = const PerpsRecord(),
    this.spot = const SpotRecord(),
    this.read = const [],
    this.updatedAt,
    this.attribution = kCoinGeckoAttribution,
    this.seeker = false,
  });

  factory WalletReport.fromJson(Map<String, dynamic> j) => WalletReport(
    address: _str(j['address']) ?? '',
    kind: TraderKind.parse(j['kind']),
    kindReasons: _strings(j['kindReasons']),
    perps: PerpsRecord.fromJson(j['phoenix']),
    spot: SpotRecord.fromJson(j['spot']),
    read: _strings(j['read']),
    updatedAt: _date(j['updatedAt']),
    attribution: _attribution(j['attribution']),
    seeker: j['seeker'] == true,
  );
}

// ── Market check ─────────────────────────────────────────────────────────────

class VenueFunding {
  final String venue;
  final double? fundingRatePctPerHour;
  final double? openInterestUsd;

  const VenueFunding({
    required this.venue,
    this.fundingRatePctPerHour,
    this.openInterestUsd,
  });

  static VenueFunding? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return VenueFunding(
      venue: _str(raw['venue']) ?? '',
      fundingRatePctPerHour: _num(raw['fundingRatePctPerHour']),
      openInterestUsd: _num(raw['openInterestUsd']),
    );
  }
}

class MarketForYou {
  /// Positive: you pay this much a day. Negative: you are paid.
  final double? fundingCostPerDayUsd;
  final bool? crowded;
  final String? crowdedReason;
  final double? suggestedStopPct;

  const MarketForYou({
    this.fundingCostPerDayUsd,
    this.crowded,
    this.crowdedReason,
    this.suggestedStopPct,
  });

  factory MarketForYou.fromJson(Object? raw) {
    if (raw is! Map) return const MarketForYou();
    final crowded = raw['crowded'];
    return MarketForYou(
      fundingCostPerDayUsd: _num(raw['fundingCostPerDayUsd']),
      crowded: crowded is bool ? crowded : null,
      crowdedReason: _str(raw['crowdedReason']),
      suggestedStopPct: _num(raw['suggestedStopPct']),
    );
  }
}

/// `GET /v1/intel/market/:symbol?side=&sizeUsd=&leverage=`
class MarketCheck {
  final String symbol;
  final String? coinGeckoId;
  final double? price;
  final double? change24hPct;
  final double? change7dPct;
  final double? volatility7dPct;
  final double? fundingRatePctPerHour;
  final double? openInterestUsd;
  final double? volume24hUsd;
  final double? markVsIndexPct;
  final List<VenueFunding> otherVenues;
  final MarketForYou forYou;
  final List<String> read;
  final DateTime? updatedAt;
  final String attribution;

  const MarketCheck({
    required this.symbol,
    this.coinGeckoId,
    this.price,
    this.change24hPct,
    this.change7dPct,
    this.volatility7dPct,
    this.fundingRatePctPerHour,
    this.openInterestUsd,
    this.volume24hUsd,
    this.markVsIndexPct,
    this.otherVenues = const [],
    this.forYou = const MarketForYou(),
    this.read = const [],
    this.updatedAt,
    this.attribution = kCoinGeckoAttribution,
  });

  factory MarketCheck.fromJson(Map<String, dynamic> j) {
    final venue = j['phoenix'] is Map
        ? (j['phoenix'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return MarketCheck(
      symbol: normalizeSymbol(_str(j['symbol']) ?? ''),
      coinGeckoId: _str(j['coinGeckoId']),
      price: _num(j['price']),
      change24hPct: _num(j['change24hPct']),
      change7dPct: _num(j['change7dPct']),
      volatility7dPct: _num(j['volatility7dPct']),
      fundingRatePctPerHour: _num(venue['fundingRatePctPerHour']),
      openInterestUsd: _num(venue['openInterestUsd']),
      volume24hUsd: _num(venue['volume24hUsd']),
      markVsIndexPct: _num(venue['markVsIndexPct']),
      otherVenues: (j['otherVenues'] is List ? j['otherVenues'] as List : [])
          .map(VenueFunding.tryParse)
          .whereType<VenueFunding>()
          .where((v) => v.fundingRatePctPerHour != null)
          .toList(growable: false),
      forYou: MarketForYou.fromJson(j['forYou']),
      read: _strings(j['read']),
      updatedAt: _date(j['updatedAt']),
      attribution: _attribution(j['attribution']),
    );
  }

  /// Lowest and highest funding among the other venues, or null if none.
  (double, double)? get otherVenueRange {
    final rates = otherVenues
        .map((v) => v.fundingRatePctPerHour)
        .whereType<double>()
        .toList();
    if (rates.isEmpty) return null;
    rates.sort();
    return (rates.first, rates.last);
  }
}

/// The key the market check is asked with. Records give value equality, so
/// identical questions share one cached answer.
typedef MarketCheckQuery = ({
  String symbol,
  String side,
  double sizeUsd,
  double leverage,
});

MarketCheckQuery marketCheckQuery({
  required String symbol,
  required String side,
  required double sizeUsd,
  double leverage = kCopyEngineLeverage,
}) => (
  symbol: normalizeSymbol(symbol),
  side: normalizeSide(side) ?? 'long',
  // Cents are enough; avoids a new request for every float wobble.
  sizeUsd: (sizeUsd * 100).roundToDouble() / 100,
  leverage: (leverage * 10).roundToDouble() / 10,
);

/// One market a leader is (or just went) in, offered for the check.
class CopyCheckTarget {
  final String symbol;
  final String side;
  final double? leaderLeverage;
  final double? leaderSizeUsd;

  const CopyCheckTarget({
    required this.symbol,
    required this.side,
    this.leaderLeverage,
    this.leaderSizeUsd,
  });

  String get key => '${normalizeSymbol(symbol)}:$side';

  factory CopyCheckTarget.fromIntel(IntelPosition p) => CopyCheckTarget(
    symbol: p.symbol,
    side: p.side,
    leaderLeverage: p.leverage,
    leaderSizeUsd: p.sizeUsd,
  );
}

// ── Shared helpers ───────────────────────────────────────────────────────────

const String kCoinGeckoAttribution = 'Data by CoinGecko API';

/// `SOL-PERP`, `sol` and `SOL` all become `SOL`.
String normalizeSymbol(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'-PERP$'), '');

/// Maps long/short/buy/sell/bid/ask to `long` or `short`.
String? normalizeSide(Object? raw) => switch (_str(raw)?.toLowerCase()) {
  'long' || 'buy' || 'bid' => 'long',
  'short' || 'sell' || 'ask' => 'short',
  _ => null,
};

String _attribution(Object? raw) => _str(raw) ?? kCoinGeckoAttribution;

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

double? _num(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is String) {
    final parsed = double.tryParse(v.trim());
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

int? _int(Object? v) => _num(v)?.round();

DateTime? _date(Object? v) {
  final s = _str(v);
  return s == null ? null : DateTime.tryParse(s)?.toUtc();
}

List<String> _strings(Object? v) => (v is List ? v : const [])
    .map(_str)
    .whereType<String>()
    .toList(growable: false);

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) parse) =>
    (v is List ? v : const [])
        .whereType<Map>()
        .map((m) => parse(m.cast<String, dynamic>()))
        .toList(growable: false);
