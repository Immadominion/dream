import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../models/smart_copy_models.dart';
import '../../utils/smart_copy_format.dart';

/// Small building blocks shared by the Smart Copy surfaces. They reuse the
/// type scale, colours and shapes of the existing copy-trading screens.

Color pnlColor(BuildContext context, double? v) {
  if (v == null || v.abs() < 0.005) return context.dreamColors.onSurface;
  return v > 0 ? AppColors.bullish : AppColors.bearish;
}

const _tabular = [FontFeature.tabularFigures()];

// ── Identity ─────────────────────────────────────────────────────────────────

class SmartAvatar extends StatelessWidget {
  final String label;
  final double? size;

  const SmartAvatar({super.key, required this.label, this.size});

  @override
  Widget build(BuildContext context) {
    final s = size ?? 34.r;
    final initial = label.isEmpty ? '?' : label.characters.first.toUpperCase();
    return Container(
      width: s,
      height: s,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.primary.withValues(alpha: 0.14),
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: AppColors.primaryLight,
          fontSize: s * 0.38,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// "Person", "Bot" or "Unclear", always in words, never colour alone.
class KindMarker extends StatelessWidget {
  final TraderKind kind;

  const KindMarker({super.key, required this.kind});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final (icon, label, color) = switch (kind) {
      TraderKind.person => (
        PhosphorIcons.user(PhosphorIconsStyle.bold),
        'Person',
        colors.muted,
      ),
      TraderKind.bot => (
        PhosphorIcons.robot(PhosphorIconsStyle.bold),
        'Bot',
        AppColors.warning,
      ),
      TraderKind.unknown => (
        PhosphorIcons.question(PhosphorIconsStyle.bold),
        'Unclear',
        colors.mutedSecondary,
      ),
    };
    return _Pill(
      icon: icon,
      label: label,
      color: color,
      semantics: switch (kind) {
        TraderKind.person => 'Looks like a person',
        TraderKind.bot => 'Looks like a bot',
        TraderKind.unknown => 'Person or bot unclear',
      },
    );
  }
}

class BroadcasterBadge extends StatelessWidget {
  const BroadcasterBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return _Pill(
      icon: PhosphorIcons.broadcast(PhosphorIconsStyle.fill),
      label: 'Broadcaster',
      color: AppColors.primary,
      filled: true,
    );
  }
}

/// The wallet holds a Seeker Genesis Token.
class SeekerBadge extends StatelessWidget {
  const SeekerBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return const _Pill(
      icon: PhosphorIconsFill.deviceMobile,
      label: 'Seeker',
      color: AppColors.accent,
      semantics: 'Seeker owner',
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool filled;
  final String? semantics;

  const _Pill({
    required this.icon,
    required this.label,
    required this.color,
    this.filled = false,
    this.semantics,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semantics ?? label,
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 3.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: filled ? 0.12 : 0.08),
          borderRadius: BorderRadius.circular(20.r),
          border: filled
              ? null
              : Border.all(color: color.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10.r, color: color),
            SizedBox(width: 4.w),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.sp,
                fontWeight: FontWeight.w700,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `SOL Long 5×` with the side in words and in colour.
class SmartPositionPill extends StatelessWidget {
  final IntelPosition position;

  const SmartPositionPill({super.key, required this.position});

  @override
  Widget build(BuildContext context) {
    final color = position.isLong ? AppColors.bullish : AppColors.bearish;
    final lev = position.leverage == null
        ? ''
        : ' ${scLeverage(position.leverage)}';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 3.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(5.r),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        '${position.symbol} ${position.isLong ? 'Long' : 'Short'}$lev',
        style: TextStyle(
          color: color,
          fontSize: 10.sp,
          fontWeight: FontWeight.w700,
          fontFeatures: _tabular,
        ),
      ),
    );
  }
}

// ── Layout ───────────────────────────────────────────────────────────────────

/// Uppercase label with a hairline, as on the copy-trading tab.
class SmartSectionLabel extends StatelessWidget {
  final String title;
  final String? trailing;

  const SmartSectionLabel({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Row(
      children: [
        Text(
          title.toUpperCase(),
          style: TextStyle(
            color: colors.mutedSecondary,
            fontSize: 11.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
        ),
        SizedBox(width: 10.w),
        Expanded(
          child: Container(
            height: 1,
            color: colors.stroke.withValues(alpha: 0.4),
          ),
        ),
        if (trailing != null) ...[
          SizedBox(width: 10.w),
          Text(
            trailing!.toUpperCase(),
            style: TextStyle(
              color: colors.mutedSecondary,
              fontSize: 9.sp,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ],
    );
  }
}

/// Value over label, like the stat rows on broadcaster cards.
class SmartStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final CrossAxisAlignment align;

  const SmartStat({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.align = CrossAxisAlignment.start,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              color: valueColor ?? colors.onSurface,
              fontSize: 13.sp,
              fontWeight: FontWeight.w800,
              fontFeatures: _tabular,
            ),
          ),
        ),
        SizedBox(height: 2.h),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.mutedSecondary,
            fontSize: 10.sp,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// A row of [SmartStat]s that share the width evenly; the last one aligns
/// right, matching the broadcaster card.
class SmartStatRow extends StatelessWidget {
  final List<SmartStat> stats;

  const SmartStatRow({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stats.length; i++)
          Expanded(
            child: SmartStat(
              label: stats[i].label,
              value: stats[i].value,
              valueColor: stats[i].valueColor,
              align: i == stats.length - 1 && stats.length > 1
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
            ),
          ),
      ],
    );
  }
}

/// Label on the left, value on the right; for the market check.
class SmartLineItem extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final String? caption;

  const SmartLineItem({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: colors.muted,
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SizedBox(width: 12.w),
          // Values hug the right edge, so short and long values line up.
          Flexible(
            child: Align(
              alignment: Alignment.topRight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: valueColor ?? colors.onSurface,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      fontFeatures: _tabular,
                    ),
                  ),
                  if (caption != null) ...[
                    SizedBox(height: 2.h),
                    Text(
                      caption!,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: colors.mutedSecondary,
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A line of plain-language reading, with a quiet marker.
class SmartReadLine extends StatelessWidget {
  final String text;

  const SmartReadLine({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: EdgeInsets.only(top: 6.h, right: 10.w),
            width: 4.r,
            height: 4.r,
            decoration: BoxDecoration(
              color: colors.muted,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: colors.onSurface.withValues(alpha: 0.9),
                fontSize: 13.sp,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Attribution ──────────────────────────────────────────────────────────────

/// "Data by CoinGecko API", shown on every surface that shows Smart Copy
/// data. The data keeps itself fresh (it is fetched again when a screen opens,
/// when the app comes back to the front, and on pull), so the footer never
/// counts how old it is. It speaks up only when a refresh has failed.
class SmartDataFooter extends StatelessWidget {
  final String attribution;
  final bool refreshFailed;
  final bool isSample;

  const SmartDataFooter({
    super.key,
    this.attribution = kCoinGeckoAttribution,
    this.refreshFailed = false,
    this.isSample = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    final textStyle = TextStyle(
      color: colors.mutedSecondary,
      fontSize: 10.sp,
      fontWeight: FontWeight.w600,
    );

    final source = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8.w,
      runSpacing: 4.h,
      children: [
        Text(
          attribution.isEmpty ? kCoinGeckoAttribution : attribution,
          maxLines: 1,
          style: textStyle,
        ),
        if (isSample) ...[
          Container(
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4.r),
              border: Border.all(color: colors.stroke),
            ),
            child: Text(
              'SAMPLE DATA',
              style: textStyle.copyWith(fontSize: 8.sp, letterSpacing: 0.6),
            ),
          ),
        ],
      ],
    );

    if (!refreshFailed) return source;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(
              PhosphorIcons.wifiSlash(PhosphorIconsStyle.bold),
              size: 12.r,
              color: AppColors.warning,
            ),
            SizedBox(width: 5.w),
            Expanded(
              child: Text(
                'Couldn\'t refresh. Pull down to try again.',
                style: textStyle.copyWith(
                  color: AppColors.warning,
                  fontSize: 11.sp,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 6.h),
        source,
      ],
    );
  }
}

// ── States ───────────────────────────────────────────────────────────────────

class SmartMessageState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;

  const SmartMessageState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    this.isError = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 36.r,
          color: isError
              ? AppColors.error.withValues(alpha: 0.7)
              : colors.mutedSecondary.withValues(alpha: 0.5),
        ),
        SizedBox(height: 14.h),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.muted,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (body != null) ...[
          SizedBox(height: 6.h),
          Text(
            body!,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.mutedSecondary,
              fontSize: 12.sp,
              height: 1.5,
            ),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          SizedBox(height: 16.h),
          GestureDetector(
            onTap: onAction,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 9.h),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(100),
                border: Border.all(color: AppColors.primary),
              ),
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Grey placeholder blocks while a card loads.
class SmartSkeletonCard extends StatelessWidget {
  final double height;

  const SmartSkeletonCard({super.key, this.height = 132});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: colors.stroke.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(4.r),
      ),
    );
    return Container(
      height: height.h,
      padding: EdgeInsets.all(14.r),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: colors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34.r,
                height: 34.r,
                decoration: BoxDecoration(
                  color: colors.stroke.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 12.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(110.w, 11.h),
                  SizedBox(height: 6.h),
                  bar(64.w, 9.h),
                ],
              ),
            ],
          ),
          const Spacer(),
          Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                bar(48.w, 12.h),
                if (i < 3) const Spacer(),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
