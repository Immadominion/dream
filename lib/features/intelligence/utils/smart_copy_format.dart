import '../../../core/utils/format_utils.dart' show addThousandsSep;

/// Number formatting for Smart Copy. One rule set for every surface:
///
/// * Dollars carry thousands separators. Under $1,000 they show cents;
///   from $1,000 they round to whole dollars; from $1M they go compact.
/// * PnL is always signed (+/-). Zero is shown unsigned.
/// * Percent moves show one decimal; win rates show none; funding per hour
///   shows four (the scale it actually moves on).
/// * Missing values are '--', never a fake zero.
const String kMissing = '--';

String scUsd(double? v) {
  if (v == null) return kMissing;
  final body = '\$${_magnitude(v.abs())}';
  return v < 0 && !_isZero(v) ? '-$body' : body;
}

String scPnl(double? v) {
  if (v == null) return kMissing;
  final body = '\$${_magnitude(v.abs())}';
  if (_isZero(v)) return '\$0';
  return v > 0 ? '+$body' : '-$body';
}

/// Compact dollars for market-size numbers (open interest, volume).
String scUsdCompact(double? v) {
  if (v == null) return kMissing;
  final a = v.abs();
  final sign = v < 0 ? '-' : '';
  if (a >= 1e9) return '$sign\$${_trimZeros((a / 1e9).toStringAsFixed(2))}B';
  if (a >= 1e6) return '$sign\$${_trimZeros((a / 1e6).toStringAsFixed(2))}M';
  if (a >= 1e3) return '$sign\$${_trimZeros((a / 1e3).toStringAsFixed(1))}K';
  return '$sign\$${a.toStringAsFixed(0)}';
}

/// Signed percent move, e.g. `+3.2%`, `-12.0%`.
String scMove(double? pct, {int decimals = 1}) {
  if (pct == null) return kMissing;
  final rounded = double.parse(pct.toStringAsFixed(decimals));
  if (rounded == 0) return '${(0).toStringAsFixed(decimals)}%';
  final sign = rounded > 0 ? '+' : '-';
  return '$sign${rounded.abs().toStringAsFixed(decimals)}%';
}

/// Unsigned percent, e.g. a win rate `61%` or a volatility `4.8%`.
String scPct(double? pct, {int decimals = 0}) {
  if (pct == null) return kMissing;
  return '${pct.toStringAsFixed(decimals)}%';
}

/// Funding as plain percent per hour, e.g. `+0.0125%/h`.
String scFundingPerHour(double? pctPerHour) {
  if (pctPerHour == null) return kMissing;
  final rounded = double.parse(pctPerHour.toStringAsFixed(4));
  if (rounded == 0) return '0.0000%/h';
  final sign = rounded > 0 ? '+' : '-';
  return '$sign${rounded.abs().toStringAsFixed(4)}%/h';
}

/// `5×`, `2.5×`, `--`.
String scLeverage(double? v) {
  if (v == null || v <= 0) return kMissing;
  final text = v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : _trimZeros(v.toStringAsFixed(1));
  return '$text×';
}

/// `just now`, `4m ago`, `3h ago`, `2d ago`, or a date past a month.
String scAgo(DateTime? at, {DateTime? now}) {
  if (at == null) return kMissing;
  final n = (now ?? DateTime.now()).toUtc();
  final d = n.difference(at.toUtc());
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = at.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

/// A market price at the precision it trades on: `$96,840`,
/// `$238.42`, `$1.0889` (FX), `$0.000021` (small tokens).
String scPrice(double? v) {
  if (v == null || v <= 0) return kMissing;
  if (v >= 1000) return '\$${addThousandsSep(v.round().toString())}';
  if (v >= 10) return '\$${v.toStringAsFixed(2)}';
  if (v >= 0.01) return '\$${v.toStringAsFixed(4)}';
  return '\$${_trimZeros(v.toStringAsPrecision(2))}';
}

/// Whole counts with separators: `1,840`.
String scCount(int? v) => v == null ? kMissing : addThousandsSep('$v');

String scShortAddress(String address) {
  if (address.length <= 10) return address;
  return '${address.substring(0, 4)}…${address.substring(address.length - 4)}';
}

/// What a daily funding amount means for the holder, in words.
/// Positive is a cost; negative is income.
String scFundingPerDayWords(double? perDayUsd) {
  if (perDayUsd == null) return kMissing;
  final cents = (perDayUsd.abs() * 100).round();
  if (cents == 0) return 'Under 1¢ a day';
  final amount = scUsd(perDayUsd.abs());
  return perDayUsd > 0 ? 'You pay $amount a day' : 'You earn $amount a day';
}

String _magnitude(double a) {
  if (a >= 1e6) return scUsdCompact(a).substring(1);
  if (a >= 999.995) return addThousandsSep(a.round().toString());
  return a.toStringAsFixed(2);
}

bool _isZero(double v) => v.abs() < 0.005;

String _trimZeros(String s) =>
    s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
