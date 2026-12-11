// ═════════════════════════════════════════════════════════════════════════════
// FIXTURES. NOT REAL DATA.
//
// Sample answers shaped exactly like dream-server's /v1/intel/* contract
// (docs/LONGTAIL-SMART-COPY.md), used only when the app is built with
// --dart-define=SMART_COPY_FIXTURES=true in debug or profile mode. Release
// builds never reach this file (see kSmartCopyFixtures).
//
// The wallet addresses are randomly generated and belong to no one. Names,
// numbers and lines are invented to look like a realistic day on Solana
// perps; none of them describe a real trader or a real market moment.
// ═════════════════════════════════════════════════════════════════════════════

import '../models/smart_copy_models.dart';
import '../services/smart_copy_service.dart';

/// Answers from the fixtures below, through the same parsers as the network.
class FixtureSmartCopySource implements SmartCopySource {
  FixtureSmartCopySource({this.latency = const Duration(milliseconds: 450)});

  final Duration latency;

  @override
  bool get isSample => true;

  @override
  Future<IntelTradersResponse> fetchTraders({
    TraderSort sort = TraderSort.pnl7d,
    int limit = 100,
    bool seekerOnly = false,
  }) async {
    await Future<void>.delayed(latency);
    final json = fixtureTradersJson(sort: sort, limit: limit);
    if (seekerOnly) {
      json['traders'] = (json['traders'] as List)
          .where((t) => (t as Map)['seeker'] == true)
          .toList();
    }
    return IntelTradersResponse.fromJson(json);
  }

  @override
  Future<WalletReport> fetchWallet(String address) async {
    await Future<void>.delayed(latency);
    return WalletReport.fromJson(fixtureWalletJson(address));
  }

  @override
  Future<MarketCheck> fetchMarket(MarketCheckQuery query) async {
    await Future<void>.delayed(latency ~/ 2);
    return MarketCheck.fromJson(fixtureMarketJson(query));
  }
}

const _attribution = 'Data by CoinGecko API';

String _ago(Duration d) => DateTime.now().toUtc().subtract(d).toIso8601String();

/// Addresses used across the fixtures, so a tap on a Discover row opens the
/// matching report card.
abstract final class FixtureWallets {
  static const kofi = '5ZXe42Uu5uq6CjQqfQmdkeJN8LFiEhBcj59ke6p6qHpM';
  static const swingChain = '59NFifWUBWrAhbZqJP9mKp6Wt8MBypQCawpzQpudhTVV';
  static const ada = '5usADUdvhPmsPm2YQXgM19uyjiZ6G2RQLGRYupZdYvtD';
  static const makerBot = 'wF4mf3futsdZMBVoPQVw2C1aqTX7kPXQLyFrfS7dwwBC';
  static const chain5 = '6hRwzm7eKfkoBJfkNjAJnfAA6KmdwsEPYLVNAvVm7vx8';
  static const chain6 = 'sDArokhMEpRuzpX3yVu8CLRnT8bBBuoHPY2pwhzdT7yp';
  static const gridBot = 'Mb2dgae7CqmQAWkkVY9Dq7jqeYBuHar1E7W3EHKHbjBC';
  static const tunde = 'SE9xYJBwQ358Ph2WuJbz89nGExpzeFJZhEABeooi6d4q';
  static const chain9 = 'zqAaE5gyhorEawGd1gG3t9LjAsUcqvN59caq9PAwAJJU';
  static const crankBot = 'Dvbp3Kw2x2uHHvWnPGwKwm4MNY1jbk3WteC2TYVjDQNM';
  static const chain11 = 'bxA1gK8mheVRmr6uFssoK8GNFvTXxX3FYrHawfgXUdV6';
  static const chain12 = 'ZeDbHVQfHFqNm5vwGY8g6fFKiJTqzbJFZWjZyu6ZmNoX';
}

Map<String, dynamic> _pos(
  String symbol,
  String side,
  double sizeUsd,
  double leverage,
  double entryPrice,
  double uPnlUsd,
) => {
  'symbol': symbol,
  'side': side,
  'sizeUsd': sizeUsd,
  'leverage': leverage,
  'entryPrice': entryPrice,
  'uPnlUsd': uPnlUsd,
};

List<Map<String, dynamic>> _traderRows() => [
  {
    'address': FixtureWallets.kofi,
    'seeker': true,
    'source': 'broadcaster',
    'label': 'Kofi',
    'kind': 'person',
    'pnl7dUsd': 4812.40,
    'pnl30dUsd': 18230.15,
    'winRatePct': 64.0,
    'trades30d': 41,
    'maxDrawdownPct': 9.8,
    'collateralUsd': 22400.0,
    'lastTradeAt': _ago(const Duration(minutes: 38)),
    'openPositions': [_pos('SOL', 'long', 11200, 5, 238.42, 412.80)],
  },
  {
    'address': FixtureWallets.makerBot,
    'source': 'chain',
    'label': null,
    'kind': 'bot',
    'pnl7dUsd': 6210.05,
    'pnl30dUsd': 21402.60,
    'winRatePct': 52.0,
    'trades30d': 1840,
    'maxDrawdownPct': 2.1,
    'collateralUsd': 310000.0,
    'lastTradeAt': _ago(const Duration(seconds: 40)),
    'openPositions': [
      _pos('SOL', 'short', 42000, 2, 241.10, -96.40),
      _pos('BTC', 'long', 38500, 2, 96840, 120.15),
    ],
  },
  {
    'address': FixtureWallets.swingChain,
    'seeker': true,
    'source': 'chain',
    'label': null,
    'kind': 'person',
    'pnl7dUsd': 3920.00,
    'pnl30dUsd': 9104.55,
    'winRatePct': 58.0,
    'trades30d': 63,
    'maxDrawdownPct': 14.2,
    'collateralUsd': 15800.0,
    'lastTradeAt': _ago(const Duration(hours: 3)),
    'openPositions': [_pos('BTC', 'short', 18600, 3, 97210, 233.40)],
  },
  {
    'address': FixtureWallets.ada,
    'source': 'broadcaster',
    'label': 'Ada Swings',
    'kind': 'person',
    'pnl7dUsd': 2140.75,
    'pnl30dUsd': 12870.00,
    'winRatePct': 71.0,
    'trades30d': 22,
    'maxDrawdownPct': 6.1,
    'collateralUsd': 9600.0,
    'lastTradeAt': _ago(const Duration(hours: 9)),
    'openPositions': [
      _pos('ETH', 'long', 6400, 4, 3620.50, 88.20),
      _pos('JUP', 'long', 1500, 3, 0.8410, -21.75),
    ],
  },
  {
    'address': FixtureWallets.chain5,
    'source': 'chain',
    'label': null,
    'kind': 'person',
    'pnl7dUsd': 1388.20,
    'pnl30dUsd': -2410.60,
    'winRatePct': 47.0,
    'trades30d': 88,
    'maxDrawdownPct': 31.5,
    'collateralUsd': 4100.0,
    'lastTradeAt': _ago(const Duration(hours: 1)),
    'openPositions': <Map<String, dynamic>>[],
  },
  {
    'address': FixtureWallets.chain6,
    'source': 'chain',
    'label': null,
    'kind': 'unknown',
    'pnl7dUsd': 920.10,
    'pnl30dUsd': 3315.00,
    'winRatePct': 55.0,
    'trades30d': 19,
    'maxDrawdownPct': 12.0,
    'collateralUsd': 2650.0,
    'lastTradeAt': _ago(const Duration(days: 1, hours: 2)),
    'openPositions': [_pos('SOL', 'long', 2000, 10, 236.80, 54.10)],
  },
  {
    'address': FixtureWallets.gridBot,
    'source': 'chain',
    'label': null,
    'kind': 'bot',
    'pnl7dUsd': 410.33,
    'pnl30dUsd': 1980.00,
    'winRatePct': 50.0,
    'trades30d': 3412,
    'maxDrawdownPct': 3.4,
    'collateralUsd': 48000.0,
    'lastTradeAt': _ago(const Duration(seconds: 12)),
    'openPositions': [_pos('ETH', 'long', 5200, 1, 3611.00, 4.30)],
  },
  {
    'address': FixtureWallets.tunde,
    'seeker': true,
    'source': 'broadcaster',
    'label': 'Tunde',
    'kind': 'person',
    'pnl7dUsd': -640.25,
    'pnl30dUsd': 5920.40,
    'winRatePct': 60.0,
    'trades30d': 35,
    'maxDrawdownPct': 18.9,
    'collateralUsd': 7300.0,
    'lastTradeAt': _ago(const Duration(hours: 5)),
    'openPositions': [_pos('SOL', 'short', 3000, 2, 242.90, -31.60)],
  },
  {
    'address': FixtureWallets.chain9,
    'seeker': true,
    'source': 'chain',
    'label': null,
    'kind': 'person',
    'pnl7dUsd': 275.90,
    'pnl30dUsd': 1140.00,
    'winRatePct': 66.0,
    'trades30d': 12,
    'maxDrawdownPct': 7.7,
    'collateralUsd': 1200.0,
    'lastTradeAt': _ago(const Duration(days: 2)),
    'openPositions': <Map<String, dynamic>>[],
  },
  {
    'address': FixtureWallets.crankBot,
    'source': 'chain',
    'label': null,
    'kind': 'bot',
    'pnl7dUsd': -120.44,
    'pnl30dUsd': 615.00,
    'winRatePct': 49.0,
    'trades30d': 2205,
    'maxDrawdownPct': 1.8,
    'collateralUsd': 12500.0,
    'lastTradeAt': _ago(const Duration(seconds: 5)),
    'openPositions': <Map<String, dynamic>>[],
  },
  {
    'address': FixtureWallets.chain11,
    'source': 'chain',
    'label': null,
    'kind': 'person',
    'pnl7dUsd': -1912.30,
    'pnl30dUsd': -4388.00,
    'winRatePct': 38.0,
    'trades30d': 54,
    'maxDrawdownPct': 42.7,
    'collateralUsd': 3900.0,
    'lastTradeAt': _ago(const Duration(hours: 7)),
    'openPositions': [_pos('BONK', 'long', 2500, 8, 0.0000312, -188.50)],
  },
  {
    'address': FixtureWallets.chain12,
    'source': 'chain',
    'label': null,
    'kind': 'unknown',
    'pnl7dUsd': 64.12,
    'pnl30dUsd': null,
    'winRatePct': null,
    'trades30d': 3,
    'maxDrawdownPct': null,
    'collateralUsd': 500.0,
    'lastTradeAt': _ago(const Duration(days: 4)),
    'openPositions': <Map<String, dynamic>>[],
  },
];

/// `GET /v1/intel/traders?sort=&limit=`
Map<String, dynamic> fixtureTradersJson({
  TraderSort sort = TraderSort.pnl7d,
  int limit = 50,
}) {
  final key = switch (sort) {
    TraderSort.pnl7d => 'pnl7dUsd',
    TraderSort.pnl30d => 'pnl30dUsd',
    TraderSort.winRate => 'winRatePct',
  };
  final rows = _traderRows()
    ..sort((a, b) {
      final av = (a[key] as num?)?.toDouble();
      final bv = (b[key] as num?)?.toDouble();
      if (av == null && bv == null) return 0;
      if (av == null) return 1;
      if (bv == null) return -1;
      return bv.compareTo(av);
    });
  return {
    'traders': rows.take(limit).toList(),
    'updatedAt': _ago(const Duration(minutes: 2)),
    'attribution': _attribution,
  };
}

/// `GET /v1/intel/wallet/:address`
Map<String, dynamic> fixtureWalletJson(String address) {
  final row = _traderRows().cast<Map<String, dynamic>?>().firstWhere(
    (r) => r!['address'] == address,
    orElse: () => null,
  );
  final base = <String, dynamic>{
    'address': address,
    'seeker': row?['seeker'] == true,
    'updatedAt': _ago(const Duration(minutes: 1)),
    'attribution': _attribution,
  };

  if (address == FixtureWallets.kofi) {
    return {
      ...base,
      'kind': 'person',
      'kindReasons': [
        '41 trades in 30 days, about one a day',
        'Long quiet gaps between trades, often overnight',
        'Trade sizes vary from \$800 to \$11,200',
      ],
      'phoenix': {
        'found': true,
        'collateralUsd': 22400.0,
        'uPnlUsd': 412.80,
        'pnl7dUsd': 4812.40,
        'pnl30dUsd': 18230.15,
        'winRatePct': 64.0,
        'trades30d': 41,
        'openPositions': row!['openPositions'],
      },
      'spot': {
        'found': true,
        'realizedPnlUsd': 6240.90,
        'unrealizedPnlUsd': -310.25,
        'tokens': 23,
        'best': [
          {'symbol': 'JUP', 'realizedPnlUsd': 2980.40},
          {'symbol': 'JTO', 'realizedPnlUsd': 1415.00},
          {'symbol': 'PYTH', 'realizedPnlUsd': 902.35},
        ],
        'worst': [
          {'symbol': 'WIF', 'realizedPnlUsd': -1120.60},
          {'symbol': 'POPCAT', 'realizedPnlUsd': -486.10},
        ],
        'trades30d': 57,
        'lastTradeAt': _ago(const Duration(hours: 6)),
      },
      'read': [
        'Up \$18,230 on perps in 30 days; 64% of 41 trades closed green.',
        'Worst fall from a peak was 9.8%, small next to the gains.',
        'On spot, +\$6,241 realized across 23 tokens; best JUP, worst WIF.',
      ],
    };
  }

  if (address == FixtureWallets.makerBot) {
    return {
      ...base,
      'kind': 'bot',
      'kindReasons': [
        '1,840 trades in 30 days, about 61 a day',
        'Trades every hour of the day, never idle for more than 20 minutes',
        'Holds both sides of SOL and BTC at once',
      ],
      'phoenix': {
        'found': true,
        'collateralUsd': 310000.0,
        'uPnlUsd': 23.75,
        'pnl7dUsd': 6210.05,
        'pnl30dUsd': 21402.60,
        'winRatePct': 52.0,
        'trades30d': 1840,
        'openPositions': row!['openPositions'],
      },
      'spot': {'found': false},
      'read': [
        '1,840 perps trades in 30 days, about 61 a day, around the clock.',
        'Wins 52% of trades for small, steady gains; worst fall 2.1%.',
        'No spot trades found for this wallet.',
      ],
    };
  }

  if (row != null) {
    final kind = row['kind'] as String;
    final trades = row['trades30d'] as int?;
    final pnl30 = (row['pnl30dUsd'] as num?)?.toDouble();
    final win = (row['winRatePct'] as num?)?.toDouble();
    return {
      ...base,
      'kind': kind,
      'kindReasons': switch (kind) {
        'bot' => [
          '$trades trades in 30 days, all day and night',
          'Orders land seconds apart, many at the same size',
        ],
        'person' => [
          '$trades trades in 30 days, with gaps of hours between them',
          'Trade sizes vary from trade to trade',
        ],
        _ => ['Only $trades trades so far, too few to tell'],
      },
      'phoenix': {
        'found': true,
        'collateralUsd': row['collateralUsd'],
        'uPnlUsd': (row['openPositions'] as List).fold<double>(
          0,
          (s, p) => s + ((p as Map)['uPnlUsd'] as num).toDouble(),
        ),
        'pnl7dUsd': row['pnl7dUsd'],
        'pnl30dUsd': row['pnl30dUsd'],
        'winRatePct': row['winRatePct'],
        'trades30d': row['trades30d'],
        'openPositions': row['openPositions'],
      },
      'spot': {
        'found': true,
        'realizedPnlUsd': 812.40,
        'unrealizedPnlUsd': 96.10,
        'tokens': 9,
        'best': [
          {'symbol': 'JUP', 'realizedPnlUsd': 640.00},
          {'symbol': 'RAY', 'realizedPnlUsd': 215.75},
        ],
        'worst': [
          {'symbol': 'BONK', 'realizedPnlUsd': -88.20},
        ],
        'trades30d': 14,
        'lastTradeAt': _ago(const Duration(days: 3)),
      },
      'read': [
        pnl30 == null
            ? 'Too new for a 30-day record.'
            : '${pnl30 >= 0 ? 'Up' : 'Down'} \$${pnl30.abs().toStringAsFixed(0)} on perps in 30 days over $trades trades.',
        win == null
            ? 'Not enough closed trades for a win rate.'
            : '${win.toStringAsFixed(0)}% of trades closed green; worst fall ${row['maxDrawdownPct']}%.',
        'On spot, +\$812 realized across 9 tokens.',
      ],
    };
  }

  // Any other pasted wallet: no perps account, a little spot history.
  return {
    ...base,
    'kind': 'unknown',
    'kindReasons': ['Too little history to tell'],
    'phoenix': {'found': false},
    'spot': {
      'found': true,
      'realizedPnlUsd': -42.10,
      'unrealizedPnlUsd': 12.50,
      'tokens': 4,
      'best': [
        {'symbol': 'JUP', 'realizedPnlUsd': 18.40},
      ],
      'worst': [
        {'symbol': 'WIF', 'realizedPnlUsd': -61.30},
      ],
      'trades30d': 6,
      'lastTradeAt': _ago(const Duration(days: 9)),
    },
    'read': [
      'No perps account, so there is nothing to copy yet.',
      'On spot, -\$42 realized across 4 tokens in 6 trades.',
      'Last trade was 9 days ago.',
    ],
  };
}

class _FixtureMarket {
  final String coinGeckoId;
  final double price;
  final double change24h;
  final double change7d;
  final double volatility7d;
  final double funding; // % per hour, positive: longs pay shorts
  final double openInterest;
  final double volume24h;
  final double markVsIndex;
  final List<(String, double, double)> others;
  final String crowdedSide; // 'long' | 'short' | ''
  final String crowdedReason;
  final String calmReason;
  final double stop;
  final List<String> read;

  const _FixtureMarket({
    required this.coinGeckoId,
    required this.price,
    required this.change24h,
    required this.change7d,
    required this.volatility7d,
    required this.funding,
    required this.openInterest,
    required this.volume24h,
    required this.markVsIndex,
    required this.others,
    required this.crowdedSide,
    required this.crowdedReason,
    required this.calmReason,
    required this.stop,
    required this.read,
  });
}

const _markets = <String, _FixtureMarket>{
  'SOL': _FixtureMarket(
    coinGeckoId: 'solana',
    price: 239.84,
    change24h: 4.6,
    change7d: 11.2,
    volatility7d: 4.9,
    funding: 0.0125,
    openInterest: 48210000,
    volume24h: 162400000,
    markVsIndex: 0.08,
    others: [('Venue A', 0.0041, 612000000), ('Venue B', 0.0058, 95000000)],
    crowdedSide: 'long',
    crowdedReason:
        'Longs pay 0.0125% an hour here, about 2.5 times the rate elsewhere.',
    calmReason:
        'Shorts are paid 0.0125% an hour here, so the short side is not crowded.',
    stop: 7.5,
    read: [
      'SOL is up 11.2% in 7 days and swings about 4.9% a day.',
      'Funding here is the highest of three venues.',
    ],
  ),
  'BTC': _FixtureMarket(
    coinGeckoId: 'bitcoin',
    price: 97120,
    change24h: -0.4,
    change7d: 1.8,
    volatility7d: 1.9,
    funding: 0.0011,
    openInterest: 61800000,
    volume24h: 241000000,
    markVsIndex: -0.01,
    others: [('Venue A', 0.0010, 2410000000), ('Venue B', 0.0013, 188000000)],
    crowdedSide: '',
    crowdedReason: '',
    calmReason: 'Funding is near zero and matches other venues.',
    stop: 4.0,
    read: [
      'BTC moved 1.8% in 7 days and swings about 1.9% a day.',
      'Funding is close to zero on every venue.',
    ],
  ),
  'ETH': _FixtureMarket(
    coinGeckoId: 'ethereum',
    price: 3644.10,
    change24h: 1.2,
    change7d: 3.9,
    volatility7d: 3.1,
    funding: 0.0018,
    openInterest: 27400000,
    volume24h: 88100000,
    markVsIndex: 0.02,
    others: [('Venue A', 0.0016, 1320000000), ('Venue B', 0.0021, 74000000)],
    crowdedSide: '',
    crowdedReason: '',
    calmReason: 'Funding is in line with other venues.',
    stop: 6.0,
    read: [
      'ETH is up 3.9% in 7 days and swings about 3.1% a day.',
      'Funding here matches other venues.',
    ],
  ),
  'JUP': _FixtureMarket(
    coinGeckoId: 'jupiter-exchange-solana',
    price: 0.8312,
    change24h: -2.7,
    change7d: -8.4,
    volatility7d: 6.8,
    funding: -0.0048,
    openInterest: 3150000,
    volume24h: 9800000,
    markVsIndex: -0.12,
    others: [('Venue A', -0.0021, 41000000)],
    crowdedSide: 'short',
    crowdedReason: 'Shorts pay 0.0048% an hour here, twice the rate elsewhere.',
    calmReason:
        'Longs are paid 0.0048% an hour, so the long side is not crowded.',
    stop: 12.0,
    read: [
      'JUP is down 8.4% in 7 days and swings about 6.8% a day.',
      'Shorts are paying to hold their side.',
    ],
  ),
  'BONK': _FixtureMarket(
    coinGeckoId: 'bonk',
    price: 0.0000298,
    change24h: -5.9,
    change7d: -14.6,
    volatility7d: 9.7,
    funding: 0.0210,
    openInterest: 1840000,
    volume24h: 7200000,
    markVsIndex: 0.21,
    others: [('Venue A', 0.0080, 22000000)],
    crowdedSide: 'long',
    crowdedReason:
        'Longs pay 0.0210% an hour here while price fell 14.6% this week.',
    calmReason: 'Shorts are paid 0.0210% an hour here.',
    stop: 18.0,
    read: [
      'BONK is down 14.6% in 7 days and swings about 9.7% a day.',
      'Longs are paying the most to hold of any market here.',
    ],
  ),
};

/// `GET /v1/intel/market/:symbol?side=&sizeUsd=&leverage=`
Map<String, dynamic> fixtureMarketJson(MarketCheckQuery q) {
  final m = _markets[q.symbol] ?? _markets['ETH']!;
  final notional = q.sizeUsd * q.leverage;
  // Positive funding: longs pay shorts. Cost per day on this notional.
  final perDay = notional * m.funding / 100 * 24 * (q.side == 'long' ? 1 : -1);
  final crowded = m.crowdedSide == q.side;
  return {
    'symbol': q.symbol,
    'coinGeckoId': m.coinGeckoId,
    'price': m.price,
    'change24hPct': m.change24h,
    'change7dPct': m.change7d,
    'volatility7dPct': m.volatility7d,
    'phoenix': {
      'fundingRatePctPerHour': m.funding,
      'openInterestUsd': m.openInterest,
      'volume24hUsd': m.volume24h,
      'markVsIndexPct': m.markVsIndex,
    },
    'otherVenues': [
      for (final (venue, rate, oi) in m.others)
        {'venue': venue, 'fundingRatePctPerHour': rate, 'openInterestUsd': oi},
    ],
    'forYou': {
      'fundingCostPerDayUsd': double.parse(perDay.toStringAsFixed(4)),
      'crowded': crowded,
      'crowdedReason': crowded ? m.crowdedReason : m.calmReason,
      'suggestedStopPct': m.stop,
    },
    'read': m.read,
    'updatedAt': _ago(const Duration(seconds: 30)),
    'attribution': _attribution,
  };
}
