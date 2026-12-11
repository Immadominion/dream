import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../models/smart_copy_models.dart';
import '../../providers/smart_copy_providers.dart';
import '../../services/smart_copy_service.dart';
import '../../utils/smart_copy_format.dart';
import 'smart_copy_widgets.dart';

/// dream-server's funding lines (src/intel/funding.ts): the interest part
/// most perps charge, and the rate at which a side counts as crowded.
const double _kBaseFundingPctPerHour = 0.00125;
const double _kCrowdedPctPerHour = 2 * _kBaseFundingPctPerHour;

/// Normal, high, crowded: the three zones of the funding meter.
const List<Color> _kZoneColors = [
  AppColors.bullish,
  AppColors.warning,
  AppColors.bearish,
];

/// "Before you copy": what a copy of this market costs and risks, at the
/// user's size. Asked again (debounced) whenever size or leverage changes.
///
/// Layout (data first, no paragraphs): market header, funding meter with
/// the cost per day, funding by venue, suggested stop, three numbers, and
/// the server's read lines behind "Why".
class BeforeYouCopyPanel extends ConsumerStatefulWidget {
  final List<CopyCheckTarget> targets;
  final double sizeUsd;
  final double leverage;
  final String? initialTargetKey;

  /// One-tap fill of the stop-loss field, with the suggested percent.
  /// Null hides the button.
  final ValueChanged<double>? onUseStop;

  /// The stop currently set, in percent, so the button can say "Set" and
  /// the stop meter can show where it sits.
  final double? currentStopPct;

  /// Draw the panel without its own card (when it already sits in one).
  final bool embedded;

  const BeforeYouCopyPanel({
    super.key,
    required this.targets,
    required this.sizeUsd,
    this.leverage = kCopyEngineLeverage,
    this.initialTargetKey,
    this.onUseStop,
    this.currentStopPct,
    this.embedded = false,
  });

  @override
  ConsumerState<BeforeYouCopyPanel> createState() => _BeforeYouCopyPanelState();
}

class _BeforeYouCopyPanelState extends ConsumerState<BeforeYouCopyPanel> {
  static const _debounce = Duration(milliseconds: 450);

  late String _selectedKey;
  late double _querySize;
  late double _queryLeverage;
  Timer? _timer;

  /// Last answer per market, shown dimmed while a new size is asked.
  final Map<String, MarketCheck> _last = {};

  @override
  void initState() {
    super.initState();
    _selectedKey = _resolveKey(widget.initialTargetKey);
    _querySize = widget.sizeUsd;
    _queryLeverage = widget.leverage;
  }

  @override
  void didUpdateWidget(covariant BeforeYouCopyPanel old) {
    super.didUpdateWidget(old);
    if (!widget.targets.any((t) => t.key == _selectedKey)) {
      _selectedKey = _resolveKey(widget.initialTargetKey);
    }
    if (widget.sizeUsd != old.sizeUsd || widget.leverage != old.leverage) {
      _timer?.cancel();
      _timer = Timer(_debounce, () {
        if (!mounted) return;
        setState(() {
          _querySize = widget.sizeUsd;
          _queryLeverage = widget.leverage;
        });
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _resolveKey(String? preferred) {
    if (widget.targets.isEmpty) return '';
    if (preferred != null && widget.targets.any((t) => t.key == preferred)) {
      return preferred;
    }
    return widget.targets.first.key;
  }

  CopyCheckTarget? get _target {
    for (final t in widget.targets) {
      if (t.key == _selectedKey) return t;
    }
    return widget.targets.isEmpty ? null : widget.targets.first;
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    if (target == null) return const SizedBox.shrink();

    final query = marketCheckQuery(
      symbol: target.symbol,
      side: target.side,
      sizeUsd: _querySize,
      leverage: _queryLeverage,
    );
    final async = ref.watch(marketCheckProvider(query));
    final fresh = async.hasValue && !async.isLoading ? async.value : null;
    if (fresh != null) _last[target.key] = fresh;
    final shown = fresh ?? _last[target.key];
    final pending =
        async.isLoading ||
        _querySize != widget.sizeUsd ||
        _queryLeverage != widget.leverage;
    final isSample = ref.read(smartCopySourceProvider).isSample;
    final inset = EdgeInsets.symmetric(horizontal: widget.embedded ? 0 : 6.w);

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.targets.length > 1) ...[
          _TargetChips(
            targets: widget.targets,
            selected: _selectedKey,
            onSelect: (k) => setState(() => _selectedKey = k),
          ),
          SizedBox(height: 12.h),
        ],
        Padding(
          padding: inset,
          child: _Header(target: target, check: shown, pending: pending),
        ),
        SizedBox(height: 14.h),
        if (shown == null && async.hasError && !async.isLoading)
          _ErrorBlock(
            message: smartCopyErrorMessage(async.error!),
            onRetry: () => ref.invalidate(marketCheckProvider(query)),
          )
        else if (shown == null)
          const _LoadingBlock()
        else
          AnimatedOpacity(
            opacity: pending ? 0.55 : 1,
            duration: const Duration(milliseconds: 150),
            child: _CheckBody(
              check: shown,
              target: target,
              sizeUsd: _querySize,
              leverage: _queryLeverage,
              onUseStop: widget.onUseStop,
              currentStopPct: widget.currentStopPct,
            ),
          ),
        if (shown != null) ...[
          SizedBox(height: 12.h),
          Padding(
            padding: inset,
            child: SmartDataFooter(
              attribution: shown.attribution,
              refreshFailed: async.hasError && !async.isLoading,
              isSample: isSample,
            ),
          ),
        ],
      ],
    );

    if (widget.embedded) return body;

    return DreamCard(
      padding: EdgeInsets.fromLTRB(8.r, 12.r, 8.r, 10.r),
      child: body,
    );
  }
}

// ── Market picker ────────────────────────────────────────────────────────────

class _TargetChips extends StatelessWidget {
  final List<CopyCheckTarget> targets;
  final String selected;
  final ValueChanged<String> onSelect;

  const _TargetChips({
    required this.targets,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final s = DreamSurfaces.of(context);
    // One scrolling line: a leader can hold many markets at once.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final t in targets) ...[
            if (t != targets.first) SizedBox(width: 6.w),
            DreamPress(
              onTap: t.key == selected ? null : () => onSelect(t.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 7.h),
                decoration: ShapeDecoration(
                  shape: dreamShape(12.r),
                  color: t.key == selected
                      ? c.primary.withValues(alpha: 0.18)
                      : s.tile,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      t.side == 'long'
                          ? PhosphorIcons.trendUp(PhosphorIconsStyle.fill)
                          : PhosphorIcons.trendDown(PhosphorIconsStyle.fill),
                      size: 13.sp,
                      color: t.side == 'long'
                          ? AppColors.bullish
                          : AppColors.bearish,
                    ),
                    SizedBox(width: 5.w),
                    Text(
                      normalizeSymbol(t.symbol),
                      style: DreamType.title(
                        12.5.sp,
                        color: t.key == selected ? c.onSurface : c.muted,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Header: market, side, their leverage, price, 24h ─────────────────────────

class _Header extends StatelessWidget {
  final CopyCheckTarget target;
  final MarketCheck? check;
  final bool pending;

  const _Header({required this.target, this.check, required this.pending});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final isLong = target.side == 'long';
    final change = check?.change24hPct;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                normalizeSymbol(target.symbol),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DreamType.title(
                  21.sp,
                  color: c.onSurface,
                  weight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 7.h),
              Wrap(
                spacing: 6.w,
                runSpacing: 4.h,
                children: [
                  DreamChip(
                    text: isLong ? 'Long' : 'Short',
                    color: isLong ? AppColors.bullish : AppColors.bearish,
                    icon: isLong
                        ? PhosphorIcons.trendUp(PhosphorIconsStyle.fill)
                        : PhosphorIcons.trendDown(PhosphorIconsStyle.fill),
                  ),
                  if (target.leaderLeverage != null)
                    DreamChip(
                      text: '${scLeverage(target.leaderLeverage)} theirs',
                      color: c.muted,
                    ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(width: 10.w),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pending) ...[
                  SizedBox(
                    width: 11.r,
                    height: 11.r,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: c.muted,
                    ),
                  ),
                  SizedBox(width: 8.w),
                ],
                if (check != null)
                  Text(
                    scPrice(check!.price),
                    style: DreamType.number(21.sp, color: c.onSurface),
                  ),
              ],
            ),
            if (change != null) ...[
              SizedBox(height: 7.h),
              DreamChip(
                text: '${scMove(change)} 24h',
                color: change >= 0 ? AppColors.bullish : AppColors.bearish,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

// ── The check ────────────────────────────────────────────────────────────────

class _CheckBody extends StatelessWidget {
  final MarketCheck check;
  final CopyCheckTarget target;
  final double sizeUsd;
  final double leverage;
  final ValueChanged<double>? onUseStop;
  final double? currentStopPct;

  const _CheckBody({
    required this.check,
    required this.target,
    required this.sizeUsd,
    required this.leverage,
    this.onUseStop,
    this.currentStopPct,
  });

  @override
  Widget build(BuildContext context) {
    final isLong = target.side == 'long';
    final you = check.forYou;
    final gap = SizedBox(height: 8.h);
    final why = [
      if (you.crowdedReason != null) you.crowdedReason!,
      ...check.read.take(2),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _FundingTile(check: check, isLong: isLong, sizeUsd: sizeUsd),
        if (check.fundingRatePctPerHour != null &&
            check.otherVenues.isNotEmpty) ...[
          gap,
          _VenuesTile(check: check, isLong: isLong),
        ],
        if (you.suggestedStopPct != null) ...[
          gap,
          _StopTile(
            pct: you.suggestedStopPct!,
            isLong: isLong,
            leverage: leverage,
            onUse: onUseStop,
            currentStopPct: currentStopPct,
          ),
        ],
        gap,
        _NumbersTile(check: check),
        if (why.isNotEmpty) ...[SizedBox(height: 10.h), _WhyBlock(lines: why)],
      ],
    );
  }
}

/// What this side pays per hour, from the venue's signed rate (positive:
/// longs pay shorts).
double _sidePays(double rate, bool isLong) => isLong ? rate : -rate;

String _sideWord(bool isLong) => isLong ? 'Longs' : 'Shorts';

/// Unsigned percent at funding precision: `0.0125%`.
String _ratePct(double v) => '${v.abs().toStringAsFixed(4)}%';

// Funding: cost per day, crowded or not, and where the rate sits.

class _FundingTile extends StatelessWidget {
  final MarketCheck check;
  final bool isLong;
  final double sizeUsd;

  const _FundingTile({
    required this.check,
    required this.isLong,
    required this.sizeUsd,
  });

  /// Equal thirds for the three zones, so the zone reads at a glance:
  /// paid or normal (up to the base rate), high (up to the crowded line),
  /// crowded (to 4x the line, then pinned).
  static double _position(double pays) {
    const b = _kBaseFundingPctPerHour;
    const k = _kCrowdedPctPerHour;
    if (pays <= b) return ((pays + k) / (b + k)).clamp(0.0, 1.0) / 3;
    if (pays < k) return 1 / 3 + (pays - b) / (k - b) / 3;
    return (2 / 3 + (pays - k) / (3 * k) / 3).clamp(0.0, 1.0);
  }

  static int _zone(double pays) => pays < _kBaseFundingPctPerHour
      ? 0
      : pays < _kCrowdedPctPerHour
      ? 1
      : 2;

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final you = check.forYou;
    final perDay = you.fundingCostPerDayUsd;
    final rate = check.fundingRatePctPerHour;
    final pays = rate == null ? null : _sidePays(rate, isLong);

    final cents = perDay == null ? 0 : (perDay.abs() * 100).round();
    final (String label, String value, Color color) = perDay == null
        ? ('Funding a day', kMissing, c.onSurface)
        : cents == 0
        ? ('Funding a day', '<\$0.01', c.onSurface)
        : perDay > 0
        ? ('You pay a day', scUsd(perDay), AppColors.bearish)
        : ('You earn a day', scUsd(perDay.abs()), AppColors.bullish);

    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 14.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DreamStat(
                  label: label,
                  value: value,
                  valueColor: color,
                  valueSize: 32.sp,
                  sub: 'On your ${scUsd(sizeUsd)}',
                ),
              ),
              SizedBox(width: 10.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (you.crowded != null) _CrowdedChip(crowded: you.crowded!),
                  if (pays != null) ...[
                    SizedBox(height: 12.h),
                    _EndStat(
                      label: pays < 0
                          ? '${_sideWord(isLong)} earn'
                          : '${_sideWord(isLong)} pay',
                      value: '${_ratePct(pays)}/h',
                    ),
                  ],
                ],
              ),
            ],
          ),
          if (pays != null) ...[
            SizedBox(height: 16.h),
            DreamMeter(
              value: _position(pays),
              knobColor: _kZoneColors[_zone(pays)],
              zones: const [
                DreamMeterZone(0, 1 / 3, AppColors.bullish),
                DreamMeterZone(1 / 3, 2 / 3, AppColors.warning),
                DreamMeterZone(2 / 3, 1, AppColors.bearish),
              ],
            ),
            SizedBox(height: 8.h),
            _ZoneLabels(active: _zone(pays)),
          ],
        ],
      ),
    );
  }
}

class _CrowdedChip extends StatelessWidget {
  final bool crowded;

  const _CrowdedChip({required this.crowded});

  @override
  Widget build(BuildContext context) {
    return DreamChip(
      text: crowded ? 'Crowded side' : 'Not crowded',
      color: crowded ? AppColors.bearish : AppColors.bullish,
      icon: crowded
          ? PhosphorIcons.warning(PhosphorIconsStyle.fill)
          : PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
    );
  }
}

class _ZoneLabels extends StatelessWidget {
  final int active;

  const _ZoneLabels({required this.active});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    const names = ['NORMAL', 'HIGH', 'CROWDED'];
    const aligns = [TextAlign.left, TextAlign.center, TextAlign.right];
    return Row(
      children: [
        for (var i = 0; i < 3; i++)
          Expanded(
            child: Text(
              names[i],
              textAlign: aligns[i],
              style: DreamType.label(
                9.5.sp,
                color: i == active
                    ? _kZoneColors[i]
                    : c.muted.withValues(alpha: 0.55),
              ),
            ),
          ),
      ],
    );
  }
}

/// A small label-over-value stat, right aligned.
class _EndStat extends StatelessWidget {
  final String label;
  final String value;

  const _EndStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 1,
          style: DreamType.label(10.sp, color: c.muted),
        ),
        SizedBox(height: 4.h),
        Text(
          value,
          maxLines: 1,
          style: DreamType.number(
            15.sp,
            color: c.onSurface,
            weight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

// Funding by venue: this side's rate on Phoenix against each other venue.

class _VenuesTile extends StatelessWidget {
  final MarketCheck check;
  final bool isLong;

  const _VenuesTile({required this.check, required this.isLong});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final here = _sidePays(check.fundingRatePctPerHour!, isLong);
    final rows = <(String, double, bool)>[
      ('Phoenix', here, true),
      for (final v in check.otherVenues)
        if (v.fundingRatePctPerHour != null)
          (
            v.venue.isEmpty ? 'Other' : v.venue,
            _sidePays(v.fundingRatePctPerHour!, isLong),
            false,
          ),
    ];
    final maxAbs = rows.fold<double>(0, (m, r) => math.max(m, r.$2.abs()));
    final diverging = rows.any((r) => r.$2 < 0);

    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 13.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'FUNDING BY VENUE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DreamType.label(10.5.sp, color: c.muted),
                ),
              ),
              Text(
                '${_sideWord(isLong).toUpperCase()} PAY /H',
                style: DreamType.label(
                  9.5.sp,
                  color: c.muted.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) SizedBox(height: 9.h),
            _VenueRow(
              name: rows[i].$1,
              pays: rows[i].$2,
              here: here,
              highlight: rows[i].$3,
              maxAbs: maxAbs,
              diverging: diverging,
            ),
          ],
        ],
      ),
    );
  }
}

class _VenueRow extends StatelessWidget {
  final String name;
  final double pays;
  final double here;
  final bool highlight;
  final double maxAbs;
  final bool diverging;

  const _VenueRow({
    required this.name,
    required this.pays,
    required this.here,
    required this.highlight,
    required this.maxAbs,
    required this.diverging,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final frac = maxAbs <= 0 ? 0.0 : pays.abs() / maxAbs;
    final barColor = highlight ? c.primary : c.muted.withValues(alpha: 0.35);

    // Rates from other venues arrive rounded to 3 decimals, so a gap under
    // half of the last digit counts as the same.
    final diff = here - pays;
    final (String? tag, Color tagColor) = highlight
        ? (null, c.muted)
        : diff.abs() < 0.0005
        ? ('Same', c.muted)
        : diff > 0
        ? ('Higher here', AppColors.warning)
        : ('Lower here', AppColors.bullish);

    final signed = pays == 0
        ? '0.0000%'
        : '${pays > 0 ? '+' : '-'}${_ratePct(pays)}';

    return Row(
      children: [
        SizedBox(
          width: 84.w,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DreamType.title(
                  13.sp,
                  color: highlight ? c.onSurface : c.muted,
                  weight: highlight ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              if (tag != null) ...[
                SizedBox(height: 2.h),
                Text(
                  tag,
                  maxLines: 1,
                  style: DreamType.label(9.sp, color: tagColor),
                ),
              ],
            ],
          ),
        ),
        SizedBox(width: 8.w),
        Expanded(
          child: _Bar(
            frac: frac,
            negative: pays < 0,
            diverging: diverging,
            color: barColor,
          ),
        ),
        SizedBox(width: 10.w),
        SizedBox(
          width: 66.w,
          child: Text(
            signed,
            maxLines: 1,
            textAlign: TextAlign.right,
            style: DreamType.number(
              13.sp,
              color: highlight ? c.onSurface : c.muted,
              weight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// One horizontal bar. With [diverging], zero sits in the middle: paying
/// grows right, being paid grows left.
class _Bar extends StatelessWidget {
  final double frac;
  final bool negative;
  final bool diverging;
  final Color color;

  const _Bar({
    required this.frac,
    required this.negative,
    required this.diverging,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final h = 10.h;
    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (context, box) {
          final full = diverging ? box.maxWidth / 2 : box.maxWidth;
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: frac),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) {
              final w = math.max(3.0, full * t);
              final bar = DecoratedBox(
                decoration: ShapeDecoration(
                  shape: dreamShape(h / 2),
                  color: color,
                ),
                child: SizedBox(width: w, height: h),
              );
              if (!diverging) {
                return Align(alignment: Alignment.centerLeft, child: bar);
              }
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: full - 0.5,
                    top: -2,
                    bottom: -2,
                    child: Container(
                      width: 1,
                      color: c.muted.withValues(alpha: 0.4),
                    ),
                  ),
                  Positioned(
                    left: negative ? full - w : full,
                    top: 0,
                    bottom: 0,
                    child: bar,
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

// Stop: from entry to liquidation, the suggested stop and yours.

class _StopTile extends StatelessWidget {
  final double pct;
  final bool isLong;
  final double leverage;
  final ValueChanged<double>? onUse;
  final double? currentStopPct;

  const _StopTile({
    required this.pct,
    required this.isLong,
    required this.leverage,
    this.onUse,
    this.currentStopPct,
  });

  static String _pctText(double v) {
    final whole = (v - v.roundToDouble()).abs() < 0.05;
    return scPct(v, decimals: whole ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final sign = isLong ? '-' : '+';
    final pctText = _pctText(pct);
    final yours = onUse == null ? null : currentStopPct;
    final applied = yours != null && (yours - pct).abs() < 0.05;

    // Roughly where liquidation sits at this leverage: the whole margin.
    final liqPct = 100 / math.max(1.0, leverage);
    double at(double v) => (v / liqPct).clamp(0.0, 1.0);

    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 14.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DreamStat(
                  label: 'Suggested stop',
                  value: '$sign$pctText',
                  valueSize: 26.sp,
                  sub: isLong ? 'Below entry' : 'Above entry',
                ),
              ),
              if (yours != null && !applied) ...[
                SizedBox(width: 10.w),
                _EndStat(label: 'Your stop', value: '$sign${_pctText(yours)}'),
              ],
            ],
          ),
          SizedBox(height: 16.h),
          DreamMeter(
            value: at(yours ?? pct),
            mark: yours != null && !applied ? at(pct) : null,
            knobColor: AppColors.warning,
            zones: const [
              DreamMeterZone(0, 0.5, AppColors.bullish),
              DreamMeterZone(0.5, 0.8, AppColors.warning),
              DreamMeterZone(0.8, 1, AppColors.bearish),
            ],
            leftLabel: 'Entry',
            rightLabel: 'Liquidation',
          ),
          if (onUse != null) ...[
            SizedBox(height: 12.h),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: applied
                  ? const _StopSet(key: ValueKey('set'))
                  : DreamButton(
                      key: const ValueKey('use'),
                      label: 'Use $pctText',
                      icon: PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill),
                      tone: DreamButtonTone.raisedHigh,
                      size: DreamButtonSize.medium,
                      onPressed: () => onUse!(pct),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Where the "Use" button was, once the suggestion is the stop.
class _StopSet extends StatelessWidget {
  const _StopSet({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46.h,
      decoration: ShapeDecoration(
        shape: dreamShape(15.r),
        color: AppColors.bullish.withValues(alpha: 0.12),
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            PhosphorIcons.checkCircle(PhosphorIconsStyle.fill),
            size: 18.sp,
            color: AppColors.bullish,
          ),
          SizedBox(width: 8.w),
          Text(
            'Set',
            style: DreamType.title(
              14.5.sp,
              color: AppColors.bullish,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// Three numbers: the 7d move, how much it swings a day, open interest.

class _NumbersTile extends StatelessWidget {
  final MarketCheck check;

  const _NumbersTile({required this.check});

  @override
  Widget build(BuildContext context) {
    final move = check.change7dPct;
    return DreamTile(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 13.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 8,
            child: DreamStat(
              label: '7D move',
              value: scMove(move),
              valueSize: 17.sp,
              valueColor: move == null
                  ? null
                  : move >= 0
                  ? AppColors.bullish
                  : AppColors.bearish,
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            flex: 10,
            child: DreamStat(
              label: 'Daily swing',
              value: scPct(check.volatility7dPct, decimals: 1),
              valueSize: 17.sp,
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            flex: 12,
            child: DreamStat(
              label: 'Open interest',
              value: scUsdCompact(check.openInterestUsd),
              valueSize: 17.sp,
            ),
          ),
        ],
      ),
    );
  }
}

// The server's read, folded away until asked.

class _WhyBlock extends StatefulWidget {
  final List<String> lines;

  const _WhyBlock({required this.lines});

  @override
  State<_WhyBlock> createState() => _WhyBlockState();
}

class _WhyBlockState extends State<_WhyBlock> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // In a Row the button keeps its own width.
        Row(
          children: [
            DreamButton(
              label: 'Why',
              icon: _open
                  ? PhosphorIcons.caretUp(PhosphorIconsStyle.fill)
                  : PhosphorIcons.question(PhosphorIconsStyle.fill),
              size: DreamButtonSize.small,
              expand: false,
              onPressed: () => setState(() => _open = !_open),
            ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.only(top: 10.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final line in widget.lines.take(3))
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6.w,
                            vertical: 3.h,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: EdgeInsets.only(top: 6.h),
                                child: Container(
                                  width: 5.r,
                                  height: 5.r,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                              SizedBox(width: 9.w),
                              Expanded(
                                child: Text(
                                  line,
                                  style: DreamType.body(
                                    12.5.sp,
                                    color: c.onSurface.withValues(alpha: 0.85),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

// ── Loading and error ────────────────────────────────────────────────────────

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    Widget bone(double w, double h) => Container(
      width: w,
      height: h,
      decoration: ShapeDecoration(
        shape: dreamShape(h / 2),
        color: c.stroke.withValues(alpha: 0.7),
      ),
    );
    Widget tile(List<Widget> children) => DreamTile(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
    return Semantics(
      label: 'Loading market check',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          tile([
            bone(70.w, 9.h),
            SizedBox(height: 10.h),
            bone(110.w, 26.h),
            SizedBox(height: 18.h),
            bone(double.infinity, 8.h),
          ]),
          SizedBox(height: 8.h),
          tile([
            bone(90.w, 9.h),
            SizedBox(height: 12.h),
            bone(double.infinity, 10.h),
            SizedBox(height: 10.h),
            bone(160.w, 10.h),
          ]),
        ],
      ),
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorBlock({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return DreamTile(
      child: Row(
        children: [
          Icon(
            PhosphorIcons.warningCircle(PhosphorIconsStyle.fill),
            size: 20.sp,
            color: AppColors.error,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              'Couldn\'t load this check. $message',
              style: DreamType.body(12.5.sp, color: c.muted),
            ),
          ),
          SizedBox(width: 10.w),
          DreamButton(
            label: 'Retry',
            icon: PhosphorIcons.arrowClockwise(PhosphorIconsStyle.fill),
            size: DreamButtonSize.small,
            expand: false,
            onPressed: () {
              HapticFeedback.selectionClick();
              onRetry();
            },
          ),
        ],
      ),
    );
  }
}
