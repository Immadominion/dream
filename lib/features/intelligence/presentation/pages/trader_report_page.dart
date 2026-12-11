import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/auth/client_auth_provider.dart';
import '../../../../core/providers/solana/wallet_name_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../models/intelligence_models.dart';
import '../../models/smart_copy_models.dart';
import '../../providers/copy_trading_provider.dart';
import '../../providers/smart_copy_providers.dart';
import '../../services/smart_copy_service.dart';
import '../../utils/smart_copy_format.dart';
import '../copy_flow.dart';
import '../widgets/before_you_copy_panel.dart';
import '../widgets/smart_copy_widgets.dart';

/// The report card, laid out as data (Dec 2026 UI pass,
/// docs/ui-pass-dec2026/DIRECTION.md):
///
/// 1. A profile widget card: identity tile, a hero tile with the 30-day PnL
///    on abstract art, and four stat tiles.
/// 2. Person or bot, with the reasons as a short list.
/// 3. Open positions: a split bar by market, then one tile per position with
///    its "Before you copy" check.
/// 4. Spot on Solana: realized and unrealized, best and worst tokens as
///    diverging bars.
/// 5. The read, then the CoinGecko attribution.
class TraderReportPage extends ConsumerWidget {
  final String address;

  /// The Discover row it was opened from, for name and badge while loading.
  final IntelTrader? seed;

  const TraderReportPage({super.key, required this.address, this.seed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.dreamColors;
    final report = ref.watch(walletReportProvider(address));
    final domain = ref.watch(walletNameProvider(address)).asData?.value;
    final isSample = ref.read(smartCopySourceProvider).isSample;
    // Pasted wallets have no Discover row; the broadcaster registry, if the
    // copy tab already loaded it, still gives the name and the badge.
    final registered = ref
        .watch(copyTradingProvider)
        .discover
        .where((l) => l.address == address && l.isBroadcaster)
        .firstOrNull;
    final label = seed?.label ?? registered?.label ?? domain;
    final name = label ?? scShortAddress(address);
    final isBroadcaster = (seed?.isBroadcaster ?? false) || registered != null;

    Future<void> refresh() async {
      ref.invalidate(walletReportProvider(address));
      try {
        await ref.read(walletReportProvider(address).future);
      } catch (_) {
        // The error is shown by the page.
      }
    }

    final data = report.value;
    final failed = data == null && report.hasError && !report.isLoading;
    final gap = SizedBox(height: 12.h);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leadingWidth: 62.w,
        leading: Center(
          child: DreamIconButton(
            size: 40.r,
            iconSize: 19.sp,
            tooltip: 'Back',
            icon: PhosphorIconsFill.caretLeft,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        title: Text(
          'Report card',
          style: DreamType.title(18.sp, color: colors.onSurface),
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        backgroundColor: colors.surfaceVariant,
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 28.h),
          children: [
            _ProfileCard(
              address: address,
              name: name,
              isBroadcaster: isBroadcaster,
              seeker: data?.seeker ?? seed?.seeker ?? false,
              report: data,
              loading: data == null && !failed,
              drawdownPct: seed?.maxDrawdownPct,
            ),
            if (data != null) ...[
              gap,
              _VerdictCard(kind: data.kind, reasons: data.kindReasons),
              if (data.perps.found) ...[
                gap,
                _PositionsCard(positions: data.perps.openPositions),
              ],
              gap,
              _SpotCard(spot: data.spot),
              if (data.read.isNotEmpty) ...[
                gap,
                _ReadCard(lines: data.read.take(3).toList()),
              ],
              SizedBox(height: 18.h),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w),
                child: SmartDataFooter(
                  attribution: data.attribution,
                  refreshFailed: report.hasError && !report.isLoading,
                  isSample: isSample,
                ),
              ),
            ] else if (failed)
              Padding(
                padding: EdgeInsets.only(top: 36.h),
                child: _ErrorState(
                  notFound:
                      report.error is SmartCopyException &&
                      (report.error as SmartCopyException).isNotFound,
                  message: smartCopyErrorMessage(report.error!),
                  onRetry: refresh,
                ),
              )
            else ...[
              gap,
              const _LoadingCard(),
            ],
          ],
        ),
      ),
      bottomNavigationBar: data == null
          ? null
          : _CopyBar(
              report: data,
              name: name,
              label: label,
              isBroadcaster: isBroadcaster,
            ),
    );
  }
}

// Profile card ----------------------------------------------------------------

/// Height shared by the four stat tiles so the grid lines up.
double get _statTileHeight => 80.h;

/// One widget card, as in the @orbit reference: identity on top, the hero
/// number on art, then the stat tiles.
class _ProfileCard extends StatelessWidget {
  final String address;
  final String name;
  final bool isBroadcaster;
  final bool seeker;
  final WalletReport? report;
  final bool loading;
  final double? drawdownPct;

  const _ProfileCard({
    required this.address,
    required this.name,
    required this.isBroadcaster,
    required this.seeker,
    required this.report,
    required this.loading,
    this.drawdownPct,
  });

  @override
  Widget build(BuildContext context) {
    final r = report;
    final gap = SizedBox(height: 8.r);
    return DreamCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _IdentityTile(
            address: address,
            name: name,
            isBroadcaster: isBroadcaster,
            seeker: seeker,
          ),
          if (r == null && loading) ...[
            gap,
            _Placeholder(height: 156.h),
            gap,
            Row(
              children: [
                Expanded(child: _Placeholder(height: _statTileHeight)),
                SizedBox(width: 8.r),
                Expanded(child: _Placeholder(height: _statTileHeight)),
              ],
            ),
          ] else if (r != null && !r.perps.found) ...[
            gap,
            const _NoPerpsTile(),
          ] else if (r != null) ...[
            gap,
            _HeroTile(
              address: address,
              perps: r.perps,
              kind: r.kind,
              drawdownPct: drawdownPct,
            ),
            gap,
            _StatGrid(perps: r.perps),
          ],
        ],
      ),
    );
  }
}

class _IdentityTile extends StatelessWidget {
  final String address;
  final String name;
  final bool isBroadcaster;
  final bool seeker;

  const _IdentityTile({
    required this.address,
    required this.name,
    required this.isBroadcaster,
    required this.seeker,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final nameStyle = DreamType.title(
      19.sp,
      color: c.onSurface,
      weight: FontWeight.w800,
    );
    // A wallet with no name is shown by its short address once, as the
    // title, rather than twice.
    final unnamed = name == scShortAddress(address);
    return DreamTile(
      padding: EdgeInsets.all(12.r),
      child: Row(
        children: [
          _Avatar(label: name, size: 52.r),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (unnamed)
                  _AddressLine(address: address, style: nameStyle)
                else ...[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: nameStyle,
                  ),
                  SizedBox(height: 3.h),
                  _AddressLine(address: address),
                ],
                if (isBroadcaster || seeker) ...[
                  SizedBox(height: 8.h),
                  Wrap(
                    spacing: 6.w,
                    runSpacing: 6.h,
                    children: [
                      if (isBroadcaster)
                        const DreamChip(
                          text: 'Broadcaster',
                          color: AppColors.primaryLight,
                          icon: PhosphorIconsFill.broadcast,
                        ),
                      if (seeker)
                        const DreamChip(
                          text: 'Seeker',
                          color: AppColors.accent,
                          icon: PhosphorIconsFill.deviceMobile,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Squircle monogram, like the square logo tile in the reference header.
class _Avatar extends StatelessWidget {
  final String label;
  final double size;

  const _Avatar({required this.label, required this.size});

  @override
  Widget build(BuildContext context) {
    final initial = label.isEmpty ? '?' : label.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        shape: dreamShape(size * 0.3),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(AppColors.primaryLight, AppColors.primary, 0.35)!,
            Color.lerp(AppColors.primaryDark, Colors.black, 0.25)!,
          ],
        ),
      ),
      child: Text(
        initial,
        style: DreamType.title(
          size * 0.42,
          color: Colors.white,
          weight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Short address in a spaced, tabular style (or [style], when it stands in
/// for the name). Tap copies the full address.
class _AddressLine extends StatelessWidget {
  final String address;
  final TextStyle? style;

  const _AddressLine({required this.address, this.style});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final textStyle =
        style ??
        DreamType.body(
          12.5.sp,
          color: c.muted,
          weight: FontWeight.w600,
        ).copyWith(letterSpacing: 0.9);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Clipboard.setData(ClipboardData(text: address));
        HapticFeedback.selectionClick();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Address copied'),
            backgroundColor: c.surfaceVariant,
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              scShortAddress(address),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle,
            ),
          ),
          SizedBox(width: 6.w),
          Icon(
            PhosphorIcons.copySimple(PhosphorIconsStyle.bold),
            size: style == null ? 12.sp : 15.sp,
            color: c.muted,
          ),
        ],
      ),
    );
  }
}

const List<Color> _artUp = [
  Color(0xFF14B8A6),
  Color(0xFF15803D),
  Color(0xFF0F766E),
];
const List<Color> _artDown = [
  Color(0xFFEA580C),
  Color(0xFFB91C1C),
  Color(0xFFF97316),
];
const List<Color> _artFlat = [
  Color(0xFF4F46E5),
  Color(0xFF334155),
  Color(0xFF6366F1),
];

/// Dark glass behind the chips on the art, so they read on any colour.
const Color _onArt = Color(0x66000000);

/// The big number: 30-day PnL on art that turns teal when up and orange
/// when down, with the verdict and the 7-day change as chips.
class _HeroTile extends StatelessWidget {
  final String address;
  final PerpsRecord perps;
  final TraderKind kind;
  final double? drawdownPct;

  const _HeroTile({
    required this.address,
    required this.perps,
    required this.kind,
    this.drawdownPct,
  });

  @override
  Widget build(BuildContext context) {
    final pnl = perps.pnl30dUsd;
    final art = pnl == null || pnl.abs() < 0.005
        ? _artFlat
        : pnl > 0
        ? _artUp
        : _artDown;
    final week = perps.pnl7dUsd;
    final seed = address.codeUnits.fold<int>(0, (a, b) => a + b) % 7 + 1;

    final (kindText, kindIcon, kindColor) = switch (kind) {
      TraderKind.person => ('PERSON', PhosphorIconsFill.user, _onArt),
      TraderKind.bot => ('BOT', PhosphorIconsFill.robot, AppColors.warningDark),
      TraderKind.unknown => ('UNCLEAR', PhosphorIconsFill.question, _onArt),
    };

    return DreamArt(
      colors: art,
      seed: seed,
      radius: 20.r,
      padding: EdgeInsets.fromLTRB(18.w, 16.h, 18.w, 16.h),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 124.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '30D PNL',
              style: DreamType.label(
                11.sp,
                color: Colors.white.withValues(alpha: 0.75),
              ),
            ),
            SizedBox(height: 10.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                scPnl(pnl),
                maxLines: 1,
                style: DreamType.number(52.sp, color: Colors.white),
              ),
            ),
            SizedBox(height: 14.h),
            Wrap(
              spacing: 6.w,
              runSpacing: 6.h,
              children: [
                DreamChip(
                  text: kindText,
                  icon: kindIcon,
                  color: kindColor,
                  solid: true,
                ),
                if (week != null)
                  DreamChip(
                    text: '${scUsd(week.abs())} in 7 days',
                    icon: week.abs() < 0.005
                        ? null
                        : week > 0
                        ? PhosphorIconsFill.arrowUp
                        : PhosphorIconsFill.arrowDown,
                    color: _onArt,
                    solid: true,
                  ),
                if (drawdownPct != null)
                  DreamChip(
                    text: '${scPct(drawdownPct, decimals: 1)} worst fall',
                    icon: PhosphorIconsFill.trendDown,
                    color: _onArt,
                    solid: true,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatGrid extends StatelessWidget {
  final PerpsRecord perps;

  const _StatGrid({required this.perps});

  @override
  Widget build(BuildContext context) {
    final gap = SizedBox(width: 8.r);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _WinRateTile(pct: perps.winRatePct)),
            gap,
            Expanded(
              child: _StatTile(
                label: 'Trades 30D',
                value: scCount(perps.trades30d),
                icon: PhosphorIconsFill.arrowsLeftRight,
              ),
            ),
          ],
        ),
        SizedBox(height: 8.r),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: 'Collateral',
                value: scUsd(perps.collateralUsd),
                icon: PhosphorIconsFill.vault,
              ),
            ),
            gap,
            Expanded(
              child: _StatTile(
                label: 'Open PnL',
                value: scPnl(perps.uPnlUsd),
                valueColor: pnlColor(context, perps.uPnlUsd),
                icon: (perps.uPnlUsd ?? 0) < 0
                    ? PhosphorIconsFill.trendDown
                    : PhosphorIconsFill.trendUp,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final IconData icon;

  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return SizedBox(
      height: _statTileHeight,
      child: DreamTile(
        child: Row(
          children: [
            Expanded(
              child: DreamStat(
                label: label,
                value: value,
                valueColor: valueColor,
                valueSize: 22.sp,
              ),
            ),
            SizedBox(width: 6.w),
            Icon(icon, size: 18.sp, color: c.muted.withValues(alpha: 0.55)),
          ],
        ),
      ),
    );
  }
}

class _WinRateTile extends StatelessWidget {
  final double? pct;

  const _WinRateTile({required this.pct});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final v = pct;
    final color = v == null
        ? c.muted
        : v >= 50
        ? AppColors.bullish
        : AppColors.warning;
    return SizedBox(
      height: _statTileHeight,
      child: DreamTile(
        padding: EdgeInsets.symmetric(horizontal: 12.r, vertical: 10.r),
        child: Row(
          children: [
            DreamRing(
              value: (v ?? 0) / 100,
              size: 50.r,
              stroke: 5.r,
              color: color,
              child: Padding(
                padding: EdgeInsets.all(8.r),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    scPct(v),
                    maxLines: 1,
                    style: DreamType.number(14.sp, color: c.onSurface),
                  ),
                ),
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                'WIN RATE',
                maxLines: 2,
                style: DreamType.label(10.5.sp, color: c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoPerpsTile extends StatelessWidget {
  const _NoPerpsTile();

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return DreamTile(
      child: Row(
        children: [
          Icon(PhosphorIconsFill.chartBar, size: 24.sp, color: c.muted),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No perps account',
                  style: DreamType.title(15.sp, color: c.onSurface),
                ),
                SizedBox(height: 2.h),
                Text(
                  'Nothing to copy from this wallet',
                  style: DreamType.body(12.sp, color: c.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Person or bot ---------------------------------------------------------------

class _VerdictCard extends StatefulWidget {
  final TraderKind kind;
  final List<String> reasons;

  const _VerdictCard({required this.kind, required this.reasons});

  @override
  State<_VerdictCard> createState() => _VerdictCardState();
}

class _VerdictCardState extends State<_VerdictCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final kind = widget.kind;
    final reasons = widget.reasons.take(4).toList();
    final (icon, title, accent) = switch (kind) {
      TraderKind.person => (
        PhosphorIconsFill.user,
        'Trades like a person',
        AppColors.primaryLight,
      ),
      TraderKind.bot => (
        PhosphorIconsFill.robot,
        'Trades like a bot',
        AppColors.warning,
      ),
      TraderKind.unknown => (
        PhosphorIconsFill.question,
        'Not clear yet: person or bot',
        c.muted,
      ),
    };
    // A person's reasons sit behind "Why"; a bot's are shown, since they
    // are the warning.
    final collapsible = kind == TraderKind.person && reasons.isNotEmpty;
    final showReasons = reasons.isNotEmpty && (!collapsible || _open);

    return DreamCard(
      padding: EdgeInsets.all(14.r),
      color: kind == TraderKind.bot
          ? Color.lerp(s.card, AppColors.warning, 0.06)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 24.sp, color: accent),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  title,
                  style: DreamType.title(15.5.sp, color: c.onSurface),
                ),
              ),
              if (collapsible) ...[
                SizedBox(width: 8.w),
                IntrinsicWidth(
                  child: DreamButton(
                    label: 'Why',
                    icon: _open
                        ? PhosphorIconsFill.caretUp
                        : PhosphorIconsFill.caretDown,
                    size: DreamButtonSize.small,
                    expand: false,
                    onPressed: () => setState(() => _open = !_open),
                  ),
                ),
              ],
            ],
          ),
          if (kind == TraderKind.bot) ...[
            SizedBox(height: 10.h),
            const DreamChip(
              text: 'Hidden in Find traders',
              icon: PhosphorIconsFill.eyeSlash,
              color: AppColors.warning,
            ),
          ],
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !showReasons
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: EdgeInsets.only(top: 12.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final reason in reasons)
                          _ReasonRow(text: reason, color: accent),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  final String text;
  final Color color;

  const _ReasonRow({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Padding(
      padding: EdgeInsets.only(bottom: 7.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 6.r,
            height: 6.r,
            margin: EdgeInsets.only(top: 6.h, right: 10.w, left: 2.w),
            decoration: ShapeDecoration(
              shape: dreamShape(2.r),
              color: color.withValues(alpha: 0.85),
            ),
          ),
          Expanded(
            child: Text(text, style: DreamType.body(12.5.sp, color: c.muted)),
          ),
        ],
      ),
    );
  }
}

// Open positions ----------------------------------------------------------------

const List<Color> _marketColors = [
  AppColors.primaryLight,
  AppColors.accent,
  AppColors.warningLight,
  Color(0xFFEC4899),
  AppColors.primaryVariant,
];

class _PositionsCard extends StatelessWidget {
  final List<IntelPosition> positions;

  const _PositionsCard({required this.positions});

  /// Position size by market, largest first; past five, the rest are "Other".
  List<DreamSegment> _segments(Color other) {
    final bySymbol = <String, double>{};
    for (final p in positions) {
      final size = p.sizeUsd?.abs() ?? 0;
      if (size <= 0) continue;
      bySymbol[p.symbol] = (bySymbol[p.symbol] ?? 0) + size;
    }
    final sorted = bySymbol.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final out = <DreamSegment>[];
    for (var i = 0; i < sorted.length && i < _marketColors.length; i++) {
      out.add(DreamSegment(sorted[i].key, sorted[i].value, _marketColors[i]));
    }
    if (sorted.length > _marketColors.length) {
      final rest = sorted
          .skip(_marketColors.length)
          .fold<double>(0, (a, e) => a + e.value);
      out.add(DreamSegment('Other', rest, other));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final segments = _segments(c.muted);
    return DreamCard(
      padding: EdgeInsets.all(12.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 4.h, 4.w, 0),
            child: _CardLabel(
              title: 'Open positions',
              trailing: positions.isEmpty ? null : '${positions.length}',
            ),
          ),
          if (positions.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 12.h, 4.w, 6.h),
              child: Row(
                children: [
                  Icon(
                    PhosphorIconsFill.moonStars,
                    size: 18.sp,
                    color: c.muted.withValues(alpha: 0.7),
                  ),
                  SizedBox(width: 8.w),
                  Text(
                    'No open positions',
                    style: DreamType.body(
                      13.sp,
                      color: c.muted,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (segments.length >= 2) ...[
              SizedBox(height: 14.h),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w),
                child: DreamSegmentBar(segments: segments, height: 12.h),
              ),
            ],
            SizedBox(height: 12.h),
            for (var i = 0; i < positions.length; i++) ...[
              if (i > 0) SizedBox(height: 8.r),
              _PositionTile(position: positions[i]),
            ],
          ],
        ],
      ),
    );
  }
}

class _PositionTile extends ConsumerStatefulWidget {
  final IntelPosition position;

  const _PositionTile({required this.position});

  @override
  ConsumerState<_PositionTile> createState() => _PositionTileState();
}

class _PositionTileState extends ConsumerState<_PositionTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final p = widget.position;
    final sideColor = p.isLong ? AppColors.bullish : AppColors.bearish;
    final lev = p.leverage;
    // High leverage sits closer to liquidation, so it is coloured.
    final levColor = lev == null
        ? c.muted
        : lev >= 20
        ? AppColors.bearish
        : lev >= 10
        ? AppColors.warning
        : c.muted;
    final copySize = const CopySettings().copyUSDC;

    // The market check opens under the tile, not inside it, so the card
    // never holds a tile that holds the check's own tiles.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DreamTile(
          padding: EdgeInsets.all(12.r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  // Wraps the chips under the market on a narrow screen
                  // instead of cutting them.
                  Expanded(
                    child: Wrap(
                      spacing: 6.w,
                      runSpacing: 6.h,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          p.symbol,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DreamType.title(
                            16.5.sp,
                            color: c.onSurface,
                            weight: FontWeight.w800,
                          ),
                        ),
                        DreamChip(
                          text: p.isLong ? 'Long' : 'Short',
                          color: sideColor,
                        ),
                        if (lev != null && lev > 0)
                          DreamChip(text: scLeverage(lev), color: levColor),
                      ],
                    ),
                  ),
                  SizedBox(width: 8.w),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: 124.w),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        scPnl(p.uPnlUsd),
                        maxLines: 1,
                        style: DreamType.number(
                          17.sp,
                          color: pnlColor(context, p.uPnlUsd),
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 12.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: DreamStat(
                            label: 'Size',
                            value: scUsd(p.sizeUsd),
                            valueSize: 14.5.sp,
                          ),
                        ),
                        SizedBox(width: 12.w),
                        Flexible(
                          child: DreamStat(
                            label: 'Entry',
                            value: scPrice(p.entryPrice),
                            valueSize: 14.5.sp,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 8.w),
                  IntrinsicWidth(
                    child: DreamButton(
                      label: 'Before you copy',
                      icon: _open
                          ? PhosphorIconsFill.caretUp
                          : PhosphorIconsFill.shieldCheck,
                      size: DreamButtonSize.small,
                      tone: _open
                          ? DreamButtonTone.raisedHigh
                          : DreamButtonTone.raised,
                      expand: false,
                      onPressed: () => setState(() => _open = !_open),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.fromLTRB(4.w, 14.h, 4.w, 6.h),
                  child: BeforeYouCopyPanel(
                    embedded: true,
                    targets: [CopyCheckTarget.fromIntel(p)],
                    sizeUsd: copySize,
                  ),
                ),
        ),
      ],
    );
  }
}

// Spot --------------------------------------------------------------------------

class _SpotCard extends StatelessWidget {
  final SpotRecord spot;

  const _SpotCard({required this.spot});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    if (!spot.found) {
      return DreamCard(
        padding: EdgeInsets.all(16.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const _CardLabel(title: 'Spot on Solana'),
            SizedBox(height: 12.h),
            Row(
              children: [
                Icon(
                  PhosphorIconsFill.coins,
                  size: 20.sp,
                  color: c.muted.withValues(alpha: 0.7),
                ),
                SizedBox(width: 10.w),
                Text(
                  'No spot trades',
                  style: DreamType.title(14.5.sp, color: c.muted),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final facts = [
      if (spot.tokens != null) '${scCount(spot.tokens)} tokens',
      if (spot.trades30d != null) '${scCount(spot.trades30d)} trades',
      if (spot.lastTradeAt != null) 'last trade ${scAgo(spot.lastTradeAt)}',
    ];
    final hasTokens = spot.best.isNotEmpty || spot.worst.isNotEmpty;

    return DreamCard(
      padding: EdgeInsets.all(12.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 4.h, 4.w, 0),
            child: const _CardLabel(
              title: 'Spot on Solana',
              trailing: '30 days',
            ),
          ),
          SizedBox(height: 12.h),
          Row(
            children: [
              Expanded(
                child: DreamTile(
                  child: DreamStat(
                    label: 'Realized',
                    value: scPnl(spot.realizedPnlUsd),
                    valueColor: pnlColor(context, spot.realizedPnlUsd),
                    valueSize: 22.sp,
                  ),
                ),
              ),
              SizedBox(width: 8.r),
              Expanded(
                child: DreamTile(
                  child: DreamStat(
                    label: 'Unrealized',
                    value: scPnl(spot.unrealizedPnlUsd),
                    valueColor: pnlColor(context, spot.unrealizedPnlUsd),
                    valueSize: 22.sp,
                  ),
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 12.h, 4.w, 0),
              child: Text(
                facts.join('  ·  ').toUpperCase(),
                style: DreamType.label(
                  10.sp,
                  color: c.muted.withValues(alpha: 0.75),
                ),
              ),
            ),
          if (hasTokens)
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 18.h, 4.w, 4.h),
              child: _DivergingBars(best: spot.best, worst: spot.worst),
            ),
        ],
      ),
    );
  }
}

/// Best and worst tokens on one axis: gains grow right in green, losses grow
/// left in red, each sized by its realized PnL against the largest one.
class _DivergingBars extends StatelessWidget {
  final List<TokenPnl> best;
  final List<TokenPnl> worst;

  const _DivergingBars({required this.best, required this.worst});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;

    // Split by sign rather than by list, so a token is always drawn on the
    // side its number belongs to; a token in both lists is drawn once.
    final seen = <String>{};
    final all = <TokenPnl>[
      for (final t in [...best, ...worst])
        if (t.realizedPnlUsd != null &&
            t.realizedPnlUsd!.abs() >= 0.005 &&
            seen.add(t.symbol))
          t,
    ];
    double v(TokenPnl t) => t.realizedPnlUsd!;
    // Largest gain on top, largest loss at the bottom.
    final gains = all.where((t) => v(t) > 0).toList()
      ..sort((a, b) => v(b).compareTo(v(a)));
    final losses = all.where((t) => v(t) < 0).toList()
      ..sort((a, b) => v(a).compareTo(v(b)));
    final shownGains = gains.take(3).toList();
    final shownLosses = losses.take(3).toList().reversed.toList();
    final maxAbs = [
      ...shownGains,
      ...shownLosses,
    ].fold<double>(0, (m, t) => math.max(m, v(t).abs()));

    final axis = c.muted.withValues(alpha: 0.3);

    Widget row({required Widget left, required Widget right}) => SizedBox(
      height: 30.h,
      child: Row(
        children: [
          Expanded(child: left),
          Container(width: 2, color: axis),
          Expanded(child: right),
        ],
      ),
    );

    Widget empty(String text, {required bool onLeft}) => Align(
      alignment: onLeft ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 10.w),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            style: DreamType.body(12.sp, color: c.muted),
          ),
        ),
      ),
    );

    Widget label(TokenPnl t, {required bool onLeft}) {
      final pnl = v(t);
      return Align(
        alignment: onLeft ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 10.w),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t.symbol,
                  maxLines: 1,
                  style: DreamType.title(
                    12.5.sp,
                    color: c.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
                SizedBox(width: 6.w),
                Text(
                  scPnl(pnl),
                  maxLines: 1,
                  style: DreamType.number(
                    12.5.sp,
                    color: pnlColor(context, pnl),
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget bar(TokenPnl t) {
      final pnl = v(t);
      final up = pnl > 0;
      final frac = maxAbs <= 0 ? 0.0 : pnl.abs() / maxAbs;
      return Padding(
        padding: EdgeInsets.only(left: up ? 3 : 0, right: up ? 0 : 3),
        child: LayoutBuilder(
          builder: (context, box) => Align(
            alignment: up ? Alignment.centerLeft : Alignment.centerRight,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: frac),
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeOutCubic,
              builder: (context, f, _) => Container(
                width: math.max(4.0, box.maxWidth * f),
                height: 14.h,
                decoration: ShapeDecoration(
                  shape: dreamShape(5.r),
                  color: (up ? AppColors.bullish : AppColors.bearish)
                      .withValues(alpha: 0.9),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              'WORST',
              style: DreamType.label(
                10.5.sp,
                color: AppColors.bearish.withValues(alpha: 0.85),
              ),
            ),
            const Spacer(),
            Text(
              'BEST',
              style: DreamType.label(
                10.5.sp,
                color: AppColors.bullish.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
        SizedBox(height: 8.h),
        if (shownGains.isEmpty)
          row(
            left: const SizedBox.shrink(),
            right: empty('No realized gains', onLeft: false),
          ),
        for (final t in shownGains)
          row(left: label(t, onLeft: true), right: bar(t)),
        for (final t in shownLosses)
          row(left: bar(t), right: label(t, onLeft: false)),
        if (shownLosses.isEmpty)
          row(
            left: empty('No realized losses', onLeft: true),
            right: const SizedBox.shrink(),
          ),
      ],
    );
  }
}

// The read ----------------------------------------------------------------------

class _ReadCard extends StatelessWidget {
  final List<String> lines;

  const _ReadCard({required this.lines});

  static IconData _iconFor(String line) {
    final l = line.toLowerCase();
    if (l.contains('spot')) return PhosphorIconsFill.coins;
    if (l.contains('fall') || l.contains('drawdown')) {
      return PhosphorIconsFill.trendDown;
    }
    if (l.contains('bot') || l.contains('person') || l.contains('pattern')) {
      return PhosphorIconsFill.fingerprint;
    }
    if (l.contains('perps') || l.contains('trade') || l.contains('pnl')) {
      return PhosphorIconsFill.chartLineUp;
    }
    return PhosphorIconsFill.sparkle;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return DreamCard(
      padding: EdgeInsets.all(16.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const _CardLabel(title: 'The read'),
          SizedBox(height: 12.h),
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) SizedBox(height: 10.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 1.h),
                  child: Icon(
                    _iconFor(lines[i]),
                    size: 16.sp,
                    color: AppColors.primaryLight.withValues(alpha: 0.9),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    lines[i],
                    style: DreamType.body(
                      13.sp,
                      color: c.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// Shared bits ---------------------------------------------------------------------

/// Small caps title inside a card, with an optional note on the right.
class _CardLabel extends StatelessWidget {
  final String title;
  final String? trailing;

  const _CardLabel({required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Row(
      children: [
        Text(
          title.toUpperCase(),
          style: DreamType.label(11.sp, color: c.muted),
        ),
        if (trailing != null) ...[
          const Spacer(),
          Text(
            trailing!.toUpperCase(),
            style: DreamType.label(
              10.5.sp,
              color: c.muted.withValues(alpha: 0.6),
            ),
          ),
        ],
      ],
    );
  }
}

/// Empty tile shown in place of data while the report loads.
class _Placeholder extends StatelessWidget {
  final double height;

  const _Placeholder({required this.height});

  @override
  Widget build(BuildContext context) {
    return DreamTile(
      padding: EdgeInsets.zero,
      child: SizedBox(height: height, width: double.infinity),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return DreamCard(
      padding: EdgeInsets.all(12.r),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Placeholder(height: 64.h),
          SizedBox(height: 8.r),
          _Placeholder(height: 64.h),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final bool notFound;
  final String message;
  final VoidCallback onRetry;

  const _ErrorState({
    required this.notFound,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          notFound
              ? PhosphorIconsFill.magnifyingGlass
              : PhosphorIconsFill.cloudSlash,
          size: 40.sp,
          color: c.muted.withValues(alpha: 0.6),
        ),
        SizedBox(height: 14.h),
        Text(
          notFound ? 'No record for this wallet' : 'Couldn\'t load this report',
          textAlign: TextAlign.center,
          style: DreamType.title(16.sp, color: c.onSurface),
        ),
        SizedBox(height: 6.h),
        Text(
          message,
          textAlign: TextAlign.center,
          style: DreamType.body(12.5.sp, color: c.muted),
        ),
        SizedBox(height: 18.h),
        IntrinsicWidth(
          child: DreamButton(
            label: 'Try again',
            icon: PhosphorIconsFill.arrowClockwise,
            size: DreamButtonSize.medium,
            tone: DreamButtonTone.raisedHigh,
            expand: false,
            onPressed: onRetry,
          ),
        ),
      ],
    );
  }
}

// Copy bar ------------------------------------------------------------------------

class _CopyBar extends ConsumerWidget {
  final WalletReport report;
  final String name;
  final String? label;
  final bool isBroadcaster;

  const _CopyBar({
    required this.report,
    required this.name,
    required this.label,
    required this.isBroadcaster,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.dreamColors;
    final myWallet = ref.watch(clientAuthProvider).walletAddress;
    if (myWallet != null && myWallet == report.address) {
      return const SizedBox.shrink();
    }
    final following = ref
        .watch(copyTradingProvider)
        .following
        .where((f) => f.leader.address == report.address)
        .firstOrNull;

    final canCopy = report.perps.found;
    final text = !canCopy
        ? 'Nothing to copy yet'
        : following == null
        ? 'Copy $name'
        : following.isPaused
        ? 'Copying paused · Edit'
        : 'Copying · Edit settings';

    return Container(
      color: colors.background,
      padding: EdgeInsets.fromLTRB(
        16.w,
        10.h,
        16.w,
        MediaQuery.paddingOf(context).bottom + 12.h,
      ),
      child: DreamButton(
        label: text,
        icon: PhosphorIconsFill.copy,
        tone: canCopy && following == null
            ? DreamButtonTone.accent
            : DreamButtonTone.raisedHigh,
        onPressed: canCopy ? () => _open(context, ref) : null,
      ),
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    final perps = report.perps;
    final leader = LeaderProfile(
      address: report.address,
      label: label,
      pnl7d: perps.pnl7dUsd ?? 0,
      hasPnlHistory: perps.pnl7dUsd != null,
      winRate: (perps.winRatePct ?? 0) / 100,
      totalTrades: perps.trades30d ?? 0,
      collateral: perps.collateralUsd ?? 0,
      isRegistered: perps.found,
      isBroadcaster: isBroadcaster,
      openPositions: leaderPositionsFromIntel(perps.openPositions),
    );
    openCopySheet(
      context,
      ref,
      leader: leader,
      targets: perps.openPositions.map(CopyCheckTarget.fromIntel).toList(),
    );
  }
}
