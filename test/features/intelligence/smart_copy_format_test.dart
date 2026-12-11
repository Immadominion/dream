import 'package:flutter_test/flutter_test.dart';

import 'package:dream/features/intelligence/utils/smart_copy_format.dart';

void main() {
  group('dollars', () {
    test('cents under \$1,000, whole dollars with separators above', () {
      expect(scUsd(12.5), '\$12.50');
      expect(scUsd(999.99), '\$999.99');
      expect(scUsd(999.996), '\$1,000');
      expect(scUsd(9200), '\$9,200');
      expect(scUsd(1250000), '\$1.25M');
      expect(scUsd(-3.29), '-\$3.29');
      expect(scUsd(null), kMissing);
    });

    test('PnL is signed, zero is not', () {
      expect(scPnl(1840.5), '+\$1,841');
      expect(scPnl(-220), '-\$220.00');
      expect(scPnl(0.001), '\$0');
      expect(scPnl(null), kMissing);
    });

    test('compact sizes', () {
      expect(scUsdCompact(41200000), '\$41.2M');
      expect(scUsdCompact(2500000000), '\$2.5B');
      expect(scUsdCompact(18400), '\$18.4K');
      expect(scUsdCompact(950), '\$950');
    });
  });

  group('percent', () {
    test('moves are signed with one decimal', () {
      expect(scMove(3.44), '+3.4%');
      expect(scMove(-6.06), '-6.1%');
      expect(scMove(0.04), '0.0%');
      expect(scMove(null), kMissing);
    });

    test('rates and funding', () {
      expect(scPct(61.4), '61%');
      expect(scPct(4.83, decimals: 1), '4.8%');
      expect(scFundingPerHour(0.0125), '+0.0125%/h');
      expect(scFundingPerHour(-0.0048), '-0.0048%/h');
      expect(scFundingPerHour(0.00001), '0.0000%/h');
    });
  });

  test('prices keep the precision their market trades on', () {
    expect(scPrice(96840.2), '\$96,840');
    expect(scPrice(238.42), '\$238.42');
    expect(scPrice(1.08893), '\$1.0889');
    expect(scPrice(0.000021), '\$0.000021');
    expect(scPrice(null), kMissing);
  });

  test('leverage, counts and addresses', () {
    expect(scLeverage(5), '5×');
    expect(scLeverage(2.5), '2.5×');
    expect(scLeverage(0), kMissing);
    expect(scCount(1840), '1,840');
    expect(scCount(null), kMissing);
    expect(
      scShortAddress('5ZXe42Uu5uq6CjQqfQmdkeJN8LFiEhBcj59ke6p6qHpM'),
      '5ZXe…qHpM',
    );
  });

  test('relative time', () {
    final now = DateTime.utc(2026, 12, 10, 12);
    expect(
      scAgo(now.subtract(const Duration(seconds: 20)), now: now),
      'just now',
    );
    expect(scAgo(now.subtract(const Duration(minutes: 4)), now: now), '4m ago');
    expect(scAgo(now.subtract(const Duration(hours: 3)), now: now), '3h ago');
    expect(scAgo(now.subtract(const Duration(days: 2)), now: now), '2d ago');
    expect(scAgo(null), kMissing);
  });

  test('funding per day in words', () {
    expect(scFundingPerDayWords(0.15), 'You pay \$0.15 a day');
    expect(scFundingPerDayWords(-0.42), 'You earn \$0.42 a day');
    expect(scFundingPerDayWords(0.004), 'Under 1¢ a day');
    expect(scFundingPerDayWords(null), kMissing);
  });
}
