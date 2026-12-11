import 'package:flutter_test/flutter_test.dart';

import 'package:dream/features/intelligence/models/copy_signal.dart';

const _leader = '5ZXe42Uu5uq6CjQqfQmdkeJN8LFiEhBcj59ke6p6qHpM';

void main() {
  test('reads push data with the server key names', () {
    final s = CopySignal.fromData({
      'route': 'copy',
      'leaderWallet': _leader,
      'symbol': 'SOL-PERP',
      'leaderSide': 'bid',
      'leverage': '5',
      'leaderLabel': 'Kofi',
    });
    expect(s, isNotNull);
    expect(s!.leader, _leader);
    expect(s.symbol, 'SOL');
    expect(s.side, 'long');
    expect(s.leverage, 5);
    expect(s.label, 'Kofi');
    expect(s.target.key, 'SOL:long');
  });

  test('ignores pushes that are not copy alerts or are incomplete', () {
    expect(
      CopySignal.fromData({
        'route': 'trade',
        'leader': _leader,
        'symbol': 'SOL',
        'side': 'long',
      }),
      isNull,
    );
    expect(
      CopySignal.fromData({'route': 'copy', 'symbol': 'SOL', 'side': 'long'}),
      isNull,
    );
    expect(
      CopySignal.fromData({
        'route': 'copy',
        'leader': 'not-a-wallet',
        'symbol': 'SOL',
        'side': 'long',
      }),
      isNull,
    );
    expect(
      CopySignal.fromData({
        'route': 'copy',
        'leader': _leader,
        'symbol': 'SOL; drop',
        'side': 'long',
      }),
      isNull,
    );
  });

  test('round-trips through a local notification payload', () {
    const s = CopySignal(
      leader: _leader,
      symbol: 'ETH',
      side: 'short',
      leverage: 2.5,
      label: 'Ada & Co',
    );
    final back = CopySignal.fromPayload(s.toPayload());
    expect(back, isNotNull);
    expect(back!.leader, _leader);
    expect(back.symbol, 'ETH');
    expect(back.side, 'short');
    expect(back.leverage, 2.5);
    expect(back.label, 'Ada & Co');
  });

  test('plain symbol payloads are not copy alerts', () {
    expect(CopySignal.fromPayload('SOL-PERP'), isNull);
    expect(CopySignal.fromPayload(null), isNull);
  });
}
