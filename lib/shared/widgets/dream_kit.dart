// Dream UI kit (Dec 2026 pass).
//
// One shape language for the whole app:
// - Soft-raised, chunky buttons with an icon and a label (top-lit rim, soft
//   drop shadow, press = sink + scale 0.97 + haptic).
// - Widget cards: a floating surface with nested tiles, one big number, short
//   labels. Data is shown as bars, meters and rings, not sentences.
// - Squircle corners everywhere (RoundedSuperellipseBorder).
// - Rounded type (DreamType), tabular figures.
//
// References: docs/ui-pass-dec2026/DIRECTION.md

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../core/theme/dream_colors.dart';
import '../../core/theme/dream_type.dart';

// ---------------------------------------------------------------------------
// Surfaces
// ---------------------------------------------------------------------------

/// Colours of the raised surfaces, tuned for each brightness.
class DreamSurfaces {
  final Color card; // widget card face
  final Color cardRim; // 1px top-lit rim of a card
  final Color tile; // nested tile inside a card
  final Color tileRim;
  final Color raisedTop; // button face, top
  final Color raisedBottom; // button face, bottom
  final Color raisedHiTop; // lighter button (primary-in-card), top
  final Color raisedHiBottom;
  final Color rimLight; // highlight at the top edge of a raised face
  final Color inset; // pressed-in fields (search)
  final Color shadow;

  const DreamSurfaces({
    required this.card,
    required this.cardRim,
    required this.tile,
    required this.tileRim,
    required this.raisedTop,
    required this.raisedBottom,
    required this.raisedHiTop,
    required this.raisedHiBottom,
    required this.rimLight,
    required this.inset,
    required this.shadow,
  });

  static const dark = DreamSurfaces(
    card: Color(0xFF141519),
    cardRim: Color(0x14FFFFFF),
    tile: Color(0xFF1C1D22),
    tileRim: Color(0x0DFFFFFF),
    raisedTop: Color(0xFF2F3035),
    raisedBottom: Color(0xFF26272B),
    raisedHiTop: Color(0xFF4A4B51),
    raisedHiBottom: Color(0xFF3D3E43),
    rimLight: Color(0x2EFFFFFF),
    inset: Color(0xFF0E0F12),
    shadow: Color(0xB3000000),
  );

  static const light = DreamSurfaces(
    card: Color(0xFFFFFFFF),
    cardRim: Color(0x0F000000),
    tile: Color(0xFFF3F4F6),
    tileRim: Color(0x0A000000),
    raisedTop: Color(0xFFFFFFFF),
    raisedBottom: Color(0xFFF1F2F4),
    raisedHiTop: Color(0xFF2F3035),
    raisedHiBottom: Color(0xFF232428),
    rimLight: Color(0xFFFFFFFF),
    inset: Color(0xFFEDEEF1),
    shadow: Color(0x24000000),
  );

  static DreamSurfaces of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ShapeBorder dreamShape(double radius) => RoundedSuperellipseBorder(
  borderRadius: BorderRadius.circular(radius),
);

// ---------------------------------------------------------------------------
// Press feedback
// ---------------------------------------------------------------------------

/// Scale-down press with a haptic tick. Wrap anything tappable.
class DreamPress extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;

  const DreamPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    this.haptic = true,
  });

  @override
  State<DreamPress> createState() => _DreamPressState();
}

class _DreamPressState extends State<DreamPress> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: !enabled
          ? null
          : () {
              if (widget.haptic) HapticFeedback.lightImpact();
              widget.onTap?.call();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 220),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

enum DreamButtonTone {
  /// The one main action on a screen: brand colour.
  accent,

  /// Lighter raised grey (the "Hire Me" button).
  raisedHigh,

  /// Darker raised grey (the "Copy Email" button). Default.
  raised,

  /// Red, for destructive or "stop" actions.
  danger,
}

enum DreamButtonSize { large, medium, small }

/// Chunky, soft-raised button with an optional leading icon.
class DreamButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final DreamButtonTone tone;
  final DreamButtonSize size;
  final bool expand;
  final bool loading;
  final Color? accentColor;

  const DreamButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.tone = DreamButtonTone.raised,
    this.size = DreamButtonSize.large,
    this.expand = true,
    this.loading = false,
    this.accentColor,
  });

  @override
  State<DreamButton> createState() => _DreamButtonState();
}

class _DreamButtonState extends State<DreamButton> {
  bool _down = false;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  void _set(bool v) {
    if (!_enabled) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final (double h, double r, double font, double iconSize, double padX) =
        switch (widget.size) {
          DreamButtonSize.large => (54.h, 18.r, 16.sp, 20.sp, 22.w),
          DreamButtonSize.medium => (44.h, 15.r, 14.5.sp, 18.sp, 18.w),
          DreamButtonSize.small => (34.h, 12.r, 13.sp, 15.sp, 13.w),
        };

    final accent = widget.accentColor ?? c.primary;
    final (Color top, Color bottom, Color fg) = switch (widget.tone) {
      DreamButtonTone.accent => (
        Color.lerp(accent, Colors.white, 0.14)!,
        Color.lerp(accent, Colors.black, 0.10)!,
        Colors.white,
      ),
      DreamButtonTone.danger => (
        const Color(0xFFF05252),
        const Color(0xFFD63B3B),
        Colors.white,
      ),
      DreamButtonTone.raisedHigh => (
        s.raisedHiTop,
        s.raisedHiBottom,
        dark ? Colors.white : Colors.white,
      ),
      DreamButtonTone.raised => (
        s.raisedTop,
        s.raisedBottom,
        dark ? Colors.white : c.onSurface,
      ),
    };

    final pressedTop = Color.lerp(top, Colors.black, 0.10)!;
    final pressedBottom = Color.lerp(bottom, Colors.black, 0.06)!;

    final label = Text(
      widget.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DreamType.title(font, color: fg, weight: FontWeight.w600),
    );

    final content = widget.loading
        ? SizedBox(
            width: iconSize,
            height: iconSize,
            child: CircularProgressIndicator(strokeWidth: 2.2, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: iconSize, color: fg),
                SizedBox(width: 8.w),
              ],
              // Flexible only when the button has a bounded width; an inline
              // button (expand: false) inside a Row sizes to its label.
              if (widget.expand)
                Flexible(child: label)
              else
                label,
            ],
          );

    final rimTop = widget.tone == DreamButtonTone.raised && !dark
        ? Colors.white
        : s.rimLight;

    final face = AnimatedContainer(
      duration: Duration(milliseconds: _down ? 70 : 160),
      curve: Curves.easeOut,
      height: h,
      padding: EdgeInsets.symmetric(horizontal: padX),
      decoration: ShapeDecoration(
        shape: dreamShape(r),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _down ? [pressedTop, pressedBottom] : [top, bottom],
        ),
        shadows: _down
            ? [
                BoxShadow(
                  color: s.shadow.withValues(alpha: 0.35),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ]
            : [
                BoxShadow(
                  color: s.shadow.withValues(alpha: dark ? 0.55 : 0.18),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: s.shadow.withValues(alpha: dark ? 0.6 : 0.12),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ],
      ),
      alignment: Alignment.center,
      child: content,
    );

    // Top-lit rim: a 1px gradient ring behind the face.
    final rimmed = Container(
      padding: const EdgeInsets.all(1),
      decoration: ShapeDecoration(
        shape: dreamShape(r + 1),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.45, 1],
          colors: [
            rimTop.withValues(alpha: _down ? 0.05 : rimTop.a),
            rimTop.withValues(alpha: 0),
            Colors.black.withValues(alpha: dark ? 0.25 : 0.04),
          ],
        ),
      ),
      child: face,
    );

    return Semantics(
      button: true,
      enabled: _enabled,
      child: Opacity(
        opacity: _enabled || widget.loading ? 1 : 0.45,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onTap: _enabled
              ? () {
                  HapticFeedback.lightImpact();
                  widget.onPressed!();
                }
              : null,
          child: AnimatedScale(
            scale: _down ? 0.97 : 1,
            duration: Duration(milliseconds: _down ? 90 : 220),
            curve: _down ? Curves.easeOut : Curves.easeOutBack,
            child: widget.expand
                ? SizedBox(width: double.infinity, child: rimmed)
                : rimmed,
          ),
        ),
      ),
    );
  }
}

/// Round soft-raised icon button (history, bell, bookmark, close).
class DreamIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double? size;
  final double? iconSize;
  final Color? iconColor;
  final Widget? badge;
  final String? tooltip;

  const DreamIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.size,
    this.iconSize,
    this.iconColor,
    this.badge,
    this.tooltip,
  });

  @override
  State<DreamIconButton> createState() => _DreamIconButtonState();
}

class _DreamIconButtonState extends State<DreamIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final d = widget.size ?? 42.r;

    Widget btn = AnimatedContainer(
      duration: Duration(milliseconds: _down ? 70 : 160),
      width: d,
      height: d,
      padding: const EdgeInsets.all(1),
      decoration: ShapeDecoration(
        shape: const CircleBorder(),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [s.rimLight, s.rimLight.withValues(alpha: 0)],
        ),
        shadows: _down
            ? const []
            : [
                BoxShadow(
                  color: s.shadow.withValues(alpha: dark ? 0.5 : 0.15),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _down
                ? [s.raisedBottom, s.raisedBottom]
                : [s.raisedTop, s.raisedBottom],
          ),
        ),
        child: Center(
          child: Icon(
            widget.icon,
            size: widget.iconSize ?? 21.sp,
            color: widget.iconColor ?? c.onSurface,
          ),
        ),
      ),
    );

    if (widget.badge != null) {
      btn = Stack(
        clipBehavior: Clip.none,
        children: [
          btn,
          Positioned(top: -2, right: -2, child: widget.badge!),
        ],
      );
    }

    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onPressed == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onPressed!();
            },
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: Duration(milliseconds: _down ? 90 : 220),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: btn,
      ),
    );
    return widget.tooltip == null
        ? tappable
        : Semantics(label: widget.tooltip, button: true, child: tappable);
  }
}

// ---------------------------------------------------------------------------
// Cards and tiles
// ---------------------------------------------------------------------------

/// Floating widget card. Optional [header] sits in its own top strip, the way
/// the reference cards put identity above the data.
class DreamCard extends StatelessWidget {
  final Widget child;
  final Widget? header;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final double? radius;
  final Color? color;

  const DreamCard({
    super.key,
    required this.child,
    this.header,
    this.padding,
    this.onTap,
    this.radius,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = radius ?? 26.r;

    final body = Container(
      padding: const EdgeInsets.all(1),
      decoration: ShapeDecoration(
        shape: dreamShape(r + 1),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [s.cardRim, s.cardRim.withValues(alpha: 0)],
        ),
        shadows: [
          BoxShadow(
            color: s.shadow.withValues(alpha: dark ? 0.45 : 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: dreamShape(r),
          color: color ?? s.card,
        ),
        child: Padding(
          padding: padding ?? EdgeInsets.all(8.r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (header != null) ...[header!, SizedBox(height: 8.r)],
              child,
            ],
          ),
        ),
      ),
    );
    return onTap == null ? body : DreamPress(onTap: onTap, scale: 0.985, child: body);
  }
}

/// Nested tile inside a card.
class DreamTile extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final double? radius;
  final Gradient? gradient;

  const DreamTile({
    super.key,
    required this.child,
    this.padding,
    this.color,
    this.radius,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    return Container(
      padding: padding ?? EdgeInsets.all(14.r),
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius ?? 19.r),
          side: BorderSide(color: s.tileRim),
        ),
        color: gradient == null ? (color ?? s.tile) : null,
        gradient: gradient,
      ),
      child: child,
    );
  }
}

/// Label + big value, the basic data unit ("PUBLIC FUNDS / $21,573").
class DreamStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final Widget? trailing;
  final double? valueSize;
  final String? sub;

  const DreamStat({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.trailing,
    this.valueSize,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DreamType.label(10.5.sp, color: c.muted),
        ),
        SizedBox(height: 6.h),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: DreamType.number(
                    valueSize ?? 21.sp,
                    color: valueColor ?? c.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (trailing != null) ...[SizedBox(width: 6.w), trailing!],
          ],
        ),
        if (sub != null) ...[
          SizedBox(height: 4.h),
          Text(
            sub!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DreamType.body(11.5.sp, color: c.muted),
          ),
        ],
      ],
    );
  }
}

/// Small tinted pill ("EXCELLENT", "BOT", "Delivered").
class DreamChip extends StatelessWidget {
  final String text;
  final Color? color;
  final IconData? icon;
  final bool solid;

  const DreamChip({
    super.key,
    required this.text,
    this.color,
    this.icon,
    this.solid = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final tint = color ?? c.muted;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.5.h),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: solid ? tint : tint.withValues(alpha: 0.16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.sp, color: solid ? Colors.white : tint),
            SizedBox(width: 4.w),
          ],
          Text(
            text,
            style: DreamType.label(
              10.sp,
              color: solid ? Colors.white : tint,
            ).copyWith(letterSpacing: 0.4),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Data shapes
// ---------------------------------------------------------------------------

class DreamSegment {
  final String label;
  final double value;
  final Color color;
  const DreamSegment(this.label, this.value, this.color);
}

/// Zap-style stacked bar with a dot legend under it.
class DreamSegmentBar extends StatelessWidget {
  final List<DreamSegment> segments;
  final double? height;
  final bool legend;
  final int legendColumns;

  const DreamSegmentBar({
    super.key,
    required this.segments,
    this.height,
    this.legend = true,
    this.legendColumns = 2,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final total = segments.fold<double>(0, (a, s) => a + s.value.abs());
    final h = height ?? 12.h;
    final visible = segments.where((s) => s.value.abs() > 0).toList();

    final bar = ClipRSuperellipse(
      borderRadius: BorderRadius.circular(h / 2),
      child: SizedBox(
        height: h,
        child: total <= 0
            ? ColoredBox(color: c.subtle)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < visible.length; i++) ...[
                    if (i > 0) SizedBox(width: 2.w),
                    Expanded(
                      flex: math.max(1, (visible[i].value.abs() / total * 1000).round()),
                      child: ColoredBox(color: visible[i].color),
                    ),
                  ],
                ],
              ),
      ),
    );
    if (!legend || total <= 0) return bar;

    final items = [
      for (final s in visible)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8.r,
              height: 8.r,
              decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
            ),
            SizedBox(width: 6.w),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: s.label,
                      style: DreamType.body(12.sp, color: c.onSurface, weight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: '  ${(s.value.abs() / total * 100).round()}%',
                      style: DreamType.body(12.sp, color: c.muted),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        SizedBox(height: 12.h),
        LayoutBuilder(
          builder: (context, box) {
            final w = (box.maxWidth - 12.w * (legendColumns - 1)) / legendColumns;
            return Wrap(
              spacing: 12.w,
              runSpacing: 8.h,
              children: [for (final it in items) SizedBox(width: w, child: it)],
            );
          },
        ),
      ],
    );
  }
}

class DreamMeterZone {
  final double from; // 0..1
  final double to;
  final Color color;
  const DreamMeterZone(this.from, this.to, this.color);
}

/// Horizontal gauge: coloured zones on a track and a knob at [value] (0..1).
/// Optional [mark] draws a thin tick (e.g. where a stop sits).
class DreamMeter extends StatelessWidget {
  final double value;
  final List<DreamMeterZone> zones;
  final String? leftLabel;
  final String? rightLabel;
  final double? mark;
  final Color? knobColor;

  const DreamMeter({
    super.key,
    required this.value,
    required this.zones,
    this.leftLabel,
    this.rightLabel,
    this.mark,
    this.knobColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final v = value.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 20.h,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final knob = 18.r;
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(5.r),
                    child: SizedBox(
                      height: 8.h,
                      width: w,
                      child: Stack(
                        children: [
                          Positioned.fill(child: ColoredBox(color: c.subtle)),
                          for (final z in zones)
                            Positioned(
                              left: w * z.from,
                              width: w * (z.to - z.from),
                              top: 0,
                              bottom: 0,
                              child: ColoredBox(color: z.color.withValues(alpha: 0.85)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (mark != null)
                    Positioned(
                      left: (w * mark!.clamp(0.0, 1.0)) - 1,
                      top: 0,
                      bottom: 0,
                      child: Container(width: 2, color: c.onSurface.withValues(alpha: 0.7)),
                    ),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: v),
                    duration: const Duration(milliseconds: 650),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => Positioned(
                      left: (w - knob) * t,
                      child: Container(
                        width: knob,
                        height: knob,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                          border: Border.all(
                            color: knobColor ?? c.onSurface,
                            width: 4,
                          ),
                          boxShadow: const [
                            BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (leftLabel != null || rightLabel != null) ...[
          SizedBox(height: 6.h),
          Row(
            children: [
              if (leftLabel != null)
                Text(leftLabel!, style: DreamType.body(11.sp, color: c.muted)),
              const Spacer(),
              if (rightLabel != null)
                Text(rightLabel!, style: DreamType.body(11.sp, color: c.muted)),
            ],
          ),
        ],
      ],
    );
  }
}

/// Progress ring (0..1) around a centre widget. Zap uses these around budget
/// icons; we use them for win rate and similar ratios.
class DreamRing extends StatelessWidget {
  final double value;
  final double? size;
  final double? stroke;
  final Color color;
  final Widget? child;

  const DreamRing({
    super.key,
    required this.value,
    required this.color,
    this.size,
    this.stroke,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final d = size ?? 44.r;
    return SizedBox(
      width: d,
      height: d,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => CustomPaint(
          painter: _RingPainter(t, color, c.subtle, stroke ?? 4.r),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double t;
  final Color color;
  final Color track;
  final double stroke;
  _RingPainter(this.t, this.color, this.track, this.stroke);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(r, 0, math.pi * 2, false, base);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * t, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.t != t || o.color != color || o.track != track || o.stroke != stroke;
}

/// Mini bar chart (Zap Insights). Positive bars use [up], negative [down].
class DreamBars extends StatelessWidget {
  final List<double> values;
  final double? height;
  final Color? up;
  final Color? down;
  final int? highlight;

  const DreamBars({
    super.key,
    required this.values,
    this.height,
    this.up,
    this.down,
    this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final h = height ?? 56.h;
    if (values.isEmpty) return SizedBox(height: h);
    final maxAbs = values.map((v) => v.abs()).fold<double>(0, math.max);
    final hasNeg = values.any((v) => v < 0);
    final upC = up ?? c.success;
    final downC = down ?? c.error;

    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (context, box) {
          final n = values.length;
          final gap = n > 24 ? 2.0 : 4.w;
          final bw = ((box.maxWidth - gap * (n - 1)) / n).clamp(2.0, 18.0);
          final mid = hasNeg ? h / 2 : h;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < n; i++)
                SizedBox(
                  width: bw,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 450 + i * 18),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) {
                      final v = values[i];
                      final frac = maxAbs <= 0 ? 0.0 : v.abs() / maxAbs;
                      final bh = math.max(3.0, (hasNeg ? mid : h) * frac * t);
                      final col = (v >= 0 ? upC : downC).withValues(
                        alpha: highlight == null || highlight == i ? 1 : 0.45,
                      );
                      return Stack(
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: v >= 0 ? mid - bh : mid,
                            height: bh,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: RoundedSuperellipseBorder(
                                  borderRadius: BorderRadius.circular(math.min(bw / 2, 5)),
                                ),
                                color: col,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Soft abstract art for hero tiles (the flowing gradient behind the big
/// score in the reference cards). Blurred blobs, no images.
class DreamArt extends StatelessWidget {
  final List<Color> colors;
  final Widget child;
  final double? radius;
  final EdgeInsetsGeometry? padding;
  final int seed;

  const DreamArt({
    super.key,
    required this.colors,
    required this.child,
    this.radius,
    this.padding,
    this.seed = 1,
  });

  @override
  Widget build(BuildContext context) {
    final r = radius ?? 20.r;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(r),
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: const Color(0xFF0C0C0E))),
          Positioned.fill(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: CustomPaint(painter: _ArtPainter(colors, seed)),
            ),
          ),
          Padding(padding: padding ?? EdgeInsets.all(16.r), child: child),
        ],
      ),
    );
  }
}

class _ArtPainter extends CustomPainter {
  final List<Color> colors;
  final int seed;
  _ArtPainter(this.colors, this.seed);

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final n = colors.length;
    for (var i = 0; i < n * 2; i++) {
      final col = colors[i % n];
      final cx = size.width * (0.35 + rnd.nextDouble() * 0.75);
      final cy = size.height * (rnd.nextDouble() * 1.1);
      final rx = size.width * (0.22 + rnd.nextDouble() * 0.28);
      final ry = size.height * (0.25 + rnd.nextDouble() * 0.45);
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(rnd.nextDouble() * math.pi);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        Paint()..color = col.withValues(alpha: 0.75 - (i / (n * 2)) * 0.35),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ArtPainter o) => o.colors != colors || o.seed != seed;
}

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

/// Pressed-in search field that pairs with the raised buttons.
class DreamSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final IconData searchIcon;
  final IconData clearIcon;
  final FocusNode? focusNode;
  final double? height;
  final bool showClear;

  const DreamSearchField({
    super.key,
    this.controller,
    required this.hint,
    this.onChanged,
    this.onClear,
    required this.searchIcon,
    required this.clearIcon,
    this.focusNode,
    this.height,
    this.showClear = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    final c = context.dreamColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final h = height ?? 44.h;
    return Container(
      height: h,
      decoration: ShapeDecoration(
        shape: dreamShape(15.r),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // darker at the top = pressed into the surface
          colors: dark
              ? [const Color(0xFF09090B), s.inset]
              : [const Color(0xFFE3E4E8), s.inset],
        ),
        shadows: [
          // bottom lip catches light, like an inset well
          BoxShadow(
            color: dark ? const Color(0x14FFFFFF) : Colors.white,
            offset: const Offset(0, 1),
            blurRadius: 0,
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      child: Row(
        children: [
          Icon(searchIcon, size: 19.sp, color: c.muted),
          SizedBox(width: 8.w),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              cursorColor: c.primary,
              style: DreamType.body(14.5.sp, color: c.onSurface, weight: FontWeight.w600),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: hint,
                hintStyle: DreamType.body(14.5.sp, color: c.muted, weight: FontWeight.w500),
              ),
            ),
          ),
          if (showClear)
            GestureDetector(
              onTap: onClear,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.only(left: 8.w),
                child: Icon(clearIcon, size: 18.sp, color: c.muted),
              ),
            ),
        ],
      ),
    );
  }
}
