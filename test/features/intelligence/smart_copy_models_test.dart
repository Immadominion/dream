import 'package:flutter_test/flutter_test.dart';

import 'package:dream/features/intelligence/data/smart_copy_fixtures.dart';
import 'package:dream/features/intelligence/models/intelligence_models.dart';
import 'package:dream/features/intelligence/models/smart_copy_models.dart';
import 'package:dream/features/intelligence/providers/smart_copy_providers.dart';

const _addr = '5ZXe42Uu5uq6CjQqfQmdkeJN8LFiEhBcj59ke6p6qHpM';
const _addr2 = 'wF4mf3futsdZMBVoPQVw2C1aqTX7kPXQLyFrfS7dwwBC';

void main() {
  group('traders response', () {
    test('parses the contract shape', () {
      final r = IntelTradersResponse.fromJson({
        'traders': [
          {
            'address': _addr,
            'source': 'broadcaster',
            'label': 'Kofi',
            'kind': 'person',
            'pnl7dUsd': 1840.5,
            'pnl30dUsd': -220,
            'winRatePct': 61,
            'trades30d': 48,
            'maxDrawdownPct': 12.4,
            'collateralUsd': 9200,
            'lastTradeAt': '2026-12-10T08:00:00Z',
            'openPositions': [
              {
                'symbol': 'SOL-PERP',
                'side': 'long',
                'sizeUsd': 4600,
                'leverage': 5,
                'entryPrice': 228.4,
                'uPnlUsd': 112.3,
              },
            ],
          },
        ],
        'updatedAt': '2026-12-10T09:00:00Z',
        'attribution': 'Data by CoinGecko API',
      });

      expect(r.traders, hasLength(1));
      final t = r.traders.single;
      expect(t.isBroadcaster, isTrue);
      expect(t.kind, TraderKind.person);
      expect(t.pnl30dUsd, -220);
      expect(t.trades30d, 48);
      expect(t.lastTradeAt, DateTime.utc(2026, 12, 10, 8));
      expect(t.openPositions.single.isLong, isTrue);
      expect(t.metric(TraderSort.winRate), 61);
      expect(r.updatedAt, DateTime.utc(2026, 12, 10, 9));
    });

    test('is tolerant: drops bad rows, keeps nulls as nulls', () {
      final r = IntelTradersResponse.fromJson({
        'traders': [
          {'address': 'short'},
          'not a map',
          {
            'address': _addr2,
            'kind': 'market_maker',
            'pnl7dUsd': '12.5',
            'winRatePct': null,
            'trades30d': 'lots',
          },
        ],
      });
      final t = r.traders.single;
      expect(t.kind, TraderKind.bot);
      expect(t.source, TraderSource.chain);
      expect(t.pnl7dUsd, 12.5);
      expect(t.winRatePct, isNull);
      expect(t.trades30d, isNull);
      expect(r.updatedAt, isNull);
      expect(r.attribution, kCoinGeckoAttribution);
    });

    test('seeker is read when present and false when missing', () {
      final r = IntelTradersResponse.fromJson({
        'traders': [
          {'address': _addr, 'seeker': true},
          {'address': _addr2},
        ],
      });
      expect(r.traders[0].seeker, isTrue);
      expect(r.traders[1].seeker, isFalse);
      expect(WalletReport.fromJson({'address': _addr}).seeker, isFalse);
      expect(
        WalletReport.fromJson({'address': _addr, 'seeker': true}).seeker,
        isTrue,
      );
    });

    test('unknown kind words fall back to unknown', () {
      expect(TraderKind.parse('cyborg'), TraderKind.unknown);
      expect(TraderKind.parse(null), TraderKind.unknown);
      expect(TraderKind.parse('Human'), TraderKind.person);
    });
  });

  group('wallet report', () {
    test('parses perps, spot and the read', () {
      final w = WalletReport.fromJson(fixtureWalletJson(FixtureWallets.kofi));
      expect(w.address, FixtureWallets.kofi);
      expect(w.kind, TraderKind.person);
      expect(w.kindReasons, isNotEmpty);
      expect(w.perps.found, isTrue);
      expect(w.perps.openPositions, isNotEmpty);
      expect(w.spot.found, isTrue);
      expect(w.spot.best, isNotEmpty);
      expect(w.spot.worst, isNotEmpty);
      expect(w.read, hasLength(3));
    });

    test('missing sections read as not found', () {
      final w = WalletReport.fromJson({'address': _addr});
      expect(w.perps.found, isFalse);
      expect(w.spot.found, isFalse);
      expect(w.kind, TraderKind.unknown);
      expect(w.read, isEmpty);
    });
  });

  group('market check', () {
    test('parses the contract and flattens the venue block', () {
      final m = MarketCheck.fromJson({
        'symbol': 'sol-perp',
        'coinGeckoId': 'solana',
        'price': 231.2,
        'change24hPct': 3.4,
        'change7dPct': -6.1,
        'volatility7dPct': 4.8,
        'phoenix': {
          'fundingRatePctPerHour': 0.0125,
          'openInterestUsd': 41200000,
          'volume24hUsd': 182000000,
          'markVsIndexPct': 0.04,
        },
        'otherVenues': [
          {'venue': 'A', 'fundingRatePctPerHour': 0.004},
          {'venue': 'B', 'fundingRatePctPerHour': 0.009},
          {'venue': 'C', 'fundingRatePctPerHour': null},
        ],
        'forYou': {
          'fundingCostPerDayUsd': 0.15,
          'crowded': true,
          'crowdedReason': 'Longs are paying a lot to stay in.',
          'suggestedStopPct': 7.5,
        },
        'read': ['One.', 'Two.'],
        'updatedAt': '2026-12-10T09:00:00Z',
      });
      expect(m.symbol, 'SOL');
      expect(m.fundingRatePctPerHour, 0.0125);
      expect(m.otherVenues, hasLength(2));
      expect(m.otherVenueRange, (0.004, 0.009));
      expect(m.forYou.crowded, isTrue);
      expect(m.forYou.suggestedStopPct, 7.5);
      expect(m.read, hasLength(2));
    });

    test('fixture funding cost follows size and side', () {
      final long = MarketCheck.fromJson(
        fixtureMarketJson(
          marketCheckQuery(symbol: 'SOL', side: 'long', sizeUsd: 50),
        ),
      );
      final short = MarketCheck.fromJson(
        fixtureMarketJson(
          marketCheckQuery(symbol: 'SOL', side: 'short', sizeUsd: 50),
        ),
      );
      expect(long.forYou.fundingCostPerDayUsd, closeTo(0.15, 1e-9));
      expect(short.forYou.fundingCostPerDayUsd, closeTo(-0.15, 1e-9));
      expect(long.forYou.crowded, isTrue);
      expect(short.forYou.crowded, isFalse);
    });

    test('queries normalise so equal questions share a cache key', () {
      final a = marketCheckQuery(symbol: 'sol-perp', side: 'BUY', sizeUsd: 50);
      final b = marketCheckQuery(
        symbol: 'SOL',
        side: 'long',
        sizeUsd: 50.0000001,
      );
      expect(a, b);
      expect(a.leverage, kCopyEngineLeverage);
    });

    test('sides and symbols normalise', () {
      expect(normalizeSide('ask'), 'short');
      expect(normalizeSide('Bid'), 'long');
      expect(normalizeSide('sideways'), isNull);
      expect(normalizeSymbol(' btc-perp '), 'BTC');
    });
  });

  group('discover helpers', () {
    const a = IntelTrader(address: _addr, pnl7dUsd: 10, winRatePct: 70);
    const b = IntelTrader(address: _addr2, pnl7dUsd: 50);
    const c = IntelTrader(
      address: '59NFifWUBWrAhbZqJP9mKp6Wt8MBypQCawpzQpudhTVV',
      winRatePct: 40,
    );

    test('sorts high to low with missing values last', () {
      expect(sortTraders([a, c, b], TraderSort.pnl7d).map((t) => t.address), [
        _addr2,
        _addr,
        c.address,
      ]);
      expect(sortTraders([b, c, a], TraderSort.winRate).map((t) => t.address), [
        _addr,
        c.address,
        _addr2,
      ]);
    });

    test('registry marks broadcasters and fills missing names only', () {
      final out = applyBroadcasterRegistry(
        [a, const IntelTrader(address: _addr2, label: 'Own name')],
        const [
          LeaderProfile(address: _addr, label: 'Kofi', isBroadcaster: true),
          LeaderProfile(address: _addr2, label: 'Other', isBroadcaster: true),
        ],
      );
      expect(out[0].isBroadcaster, isTrue);
      expect(out[0].label, 'Kofi');
      expect(out[1].label, 'Own name');
    });

    test('stale only past the limit; an unknown time is not flagged', () {
      final now = DateTime.utc(2026, 12, 10, 12);
      expect(isStale(null, kMarketStaleAfter, now: now), isFalse);
      expect(
        isStale(
          now.subtract(kMarketStaleAfter - const Duration(seconds: 30)),
          kMarketStaleAfter,
          now: now,
        ),
        isFalse,
      );
      expect(
        isStale(
          now.subtract(kMarketStaleAfter + const Duration(seconds: 30)),
          kMarketStaleAfter,
          now: now,
        ),
        isTrue,
      );
    });

    test('the Seeker filter keeps only Seeker owners', () {
      final state = DiscoverState(
        data: IntelTradersResponse.fromJson(fixtureTradersJson()),
        seekerOnly: true,
      );
      expect(state.visible, isNotEmpty);
      expect(state.visible.every((t) => t.seeker), isTrue);
      expect(state.seekerCount, state.visible.length);
    });

    test('bots are hidden unless asked for', () {
      final state = DiscoverState(
        data: IntelTradersResponse.fromJson(fixtureTradersJson()),
      );
      expect(state.botCount, greaterThan(0));
      expect(state.visible.any((t) => t.isBot), isFalse);
      expect(state.copyWith(showBots: true).visible.length, state.all.length);
    });
  });
}
