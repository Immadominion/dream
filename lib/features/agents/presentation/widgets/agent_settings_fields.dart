import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../intelligence/utils/smart_copy_format.dart';
import '../../models/agent_models.dart';

/// The settings an agent runs with, used by the hire sheet and the edit
/// sheet: budget, risk, how long it runs, and whether it asks first.

/// One-tap budgets under the field, in USDC.
const List<double> kAgentBudgetPresets = [25, 50, 100, 250];

/// Reads a typed budget; null when it is not a number.
double? parseAgentBudget(String text) {
  final v = double.tryParse(text.trim());
  return v == null || !v.isFinite || v < 0 ? null : v;
}

/// The budget in a pressed-in well, with presets under it.
class AgentBudgetField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<double?> onChanged;

  /// Said under the presets in place of the hint (e.g. the minimum).
  final String? error;

  const AgentBudgetField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    this.error,
  });

  void _pick(double usd) {
    FocusManager.instance.primaryFocus?.unfocus();
    final text = usd.toStringAsFixed(0);
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    onChanged(usd);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final numberStyle = DreamType.number(34.sp, color: c.onSurface);

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final current = parseAgentBudget(value.text);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: focusNode.requestFocus,
              child: Container(
                height: 66.h,
                padding: EdgeInsets.symmetric(horizontal: 18.w),
                decoration: ShapeDecoration(
                  shape: dreamShape(20.r),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? [const Color(0xFF09090B), s.inset]
                        : [const Color(0xFFE3E4E8), s.inset],
                  ),
                  shadows: [
                    BoxShadow(
                      color: dark ? const Color(0x14FFFFFF) : Colors.white,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Text('\$', style: DreamType.number(24.sp, color: c.muted)),
                    SizedBox(width: 6.w),
                    Expanded(
                      child: Semantics(
                        label: 'Budget in USDC',
                        child: TextField(
                          controller: controller,
                          focusNode: focusNode,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.]'),
                            ),
                            LengthLimitingTextInputFormatter(9),
                            // The server takes at most $10,000.
                            TextInputFormatter.withFunction(
                              (old, next) =>
                                  (parseAgentBudget(next.text) ?? 0) >
                                      kAgentMaxBudgetUsd
                                  ? old
                                  : next,
                            ),
                          ],
                          onChanged: (v) => onChanged(parseAgentBudget(v)),
                          cursorColor: c.primary,
                          textAlignVertical: TextAlignVertical.center,
                          style: numberStyle,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            filled: false,
                            hintText: '50',
                            hintStyle: numberStyle.copyWith(color: c.muted),
                            focusedBorder: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            errorBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ),
                    Text('USDC', style: DreamType.label(12.sp, color: c.muted)),
                  ],
                ),
              ),
            ),
            SizedBox(height: 10.h),
            Row(
              children: [
                for (var i = 0; i < kAgentBudgetPresets.length; i++) ...[
                  if (i > 0) SizedBox(width: 8.w),
                  Expanded(
                    child: DreamButton(
                      label: '\$${kAgentBudgetPresets[i].toStringAsFixed(0)}',
                      size: DreamButtonSize.small,
                      tone: kAgentBudgetPresets[i] == current
                          ? DreamButtonTone.raisedHigh
                          : DreamButtonTone.raised,
                      onPressed: () => _pick(kAgentBudgetPresets[i]),
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: 8.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.w),
              child: Row(
                children: [
                  if (error != null) ...[
                    Icon(
                      PhosphorIconsFill.warningCircle,
                      size: 14.sp,
                      color: AppColors.warning,
                    ),
                    SizedBox(width: 6.w),
                  ],
                  Expanded(
                    child: Text(
                      error ??
                          'The most it can put into trades. \$10 to \$10,000.',
                      style: DreamType.body(
                        11.5.sp,
                        color: error != null ? AppColors.warning : c.muted,
                        weight: error != null ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Risk 1 to 5 on a snapping slider, with what it means for this budget.
class AgentRiskTile extends StatelessWidget {
  final int risk;
  final double? budgetUsd;
  final ValueChanged<int> onChanged;

  const AgentRiskTile({
    super.key,
    required this.risk,
    required this.budgetUsd,
    required this.onChanged,
  });

  static Color accentFor(int risk) => switch (risk) {
    1 => const Color(0xFF22C55E),
    2 => const Color(0xFF84CC16),
    3 => const Color(0xFFF59E0B),
    4 => const Color(0xFFF97316),
    _ => const Color(0xFFEF4444),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final level = AgentRiskLevel.of(risk);
    final accent = accentFor(level.level);
    final budget = budgetUsd;
    final hasBudget = budget != null && budget >= kAgentMinBudgetUsd;

    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 13.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsFill.gauge, size: 20.sp, color: accent),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  'Risk',
                  style: DreamType.title(
                    14.5.sp,
                    color: c.onSurface,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                level.word,
                style: DreamType.title(
                  17.sp,
                  color: c.onSurface,
                  weight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 8.h),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 6.h,
              activeTrackColor: accent,
              inactiveTrackColor: s.inset,
              thumbColor: Colors.white,
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: _RiskThumb(radius: 11.r, ring: accent),
              activeTickMarkColor: Colors.white.withValues(alpha: 0.6),
              inactiveTickMarkColor: c.muted.withValues(alpha: 0.4),
              tickMarkShape: RoundSliderTickMarkShape(tickMarkRadius: 1.6.r),
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              value: level.level.toDouble(),
              min: AgentRiskLevel.min.toDouble(),
              max: AgentRiskLevel.max.toDouble(),
              divisions: AgentRiskLevel.max - AgentRiskLevel.min,
              semanticFormatterCallback: (v) =>
                  'Risk ${AgentRiskLevel.of(v.round()).word}',
              onChanged: (v) {
                final next = v.round();
                if (next != risk) {
                  HapticFeedback.selectionClick();
                  onChanged(next);
                }
              },
            ),
          ),
          SizedBox(height: 4.h),
          Row(
            children: [
              Text('Low', style: DreamType.body(11.sp, color: c.muted)),
              const Spacer(),
              Text('High', style: DreamType.body(11.sp, color: c.muted)),
            ],
          ),
          SizedBox(height: 12.h),
          _Implied(
            icon: PhosphorIconsFill.arrowsOutLineHorizontal,
            text: 'Up to ${scLeverage(level.leverage)} leverage',
          ),
          _Implied(
            icon: PhosphorIconsFill.coin,
            text: hasBudget
                ? 'About ${scUsd(level.collateralFor(budget))} a trade'
                : '${level.collateralPct.toStringAsFixed(0)}% of the budget a trade',
          ),
          _Implied(
            icon: PhosphorIconsFill.shieldCheck,
            text: hasBudget
                ? 'Stops for the day after -${scUsd(level.dailyLossFor(budget))}'
                : 'Stops for the day after losing ${level.dailyLossPct.toStringAsFixed(0)}%',
          ),
        ],
      ),
    );
  }
}

/// A white knob with a soft shadow and a ring in the risk colour.
class _RiskThumb extends SliderComponentShape {
  final double radius;
  final Color ring;

  const _RiskThumb({required this.radius, required this.ring});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final r = radius * (1 + 0.08 * activationAnimation.value);
    canvas.drawCircle(
      center.translate(0, r * 0.18),
      r,
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.35),
    );
    canvas.drawCircle(center, r, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      r - r * 0.16,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.22
        ..color = ring,
    );
  }
}

class _Implied extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Implied({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Padding(
      padding: EdgeInsets.only(top: 6.h),
      child: Row(
        children: [
          Icon(icon, size: 15.sp, color: c.muted),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              text,
              style: DreamType.body(
                13.sp,
                color: c.onSurface,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 1 day, 3 days, 1 week or until stopped.
class AgentRunForPicker extends StatelessWidget {
  final AgentRunFor value;
  final ValueChanged<AgentRunFor> onChanged;

  const AgentRunForPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget option(AgentRunFor r) => Expanded(
      child: Semantics(
        selected: r == value,
        child: DreamButton(
          label: r.label,
          size: DreamButtonSize.small,
          tone: r == value
              ? DreamButtonTone.raisedHigh
              : DreamButtonTone.raised,
          onPressed: () => onChanged(r),
        ),
      ),
    );

    const all = AgentRunFor.values;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < all.length; row += 2) ...[
          if (row > 0) SizedBox(height: 8.h),
          Row(
            children: [
              option(all[row]),
              SizedBox(width: 8.w),
              if (row + 1 < all.length)
                option(all[row + 1])
              else
                const Spacer(),
            ],
          ),
        ],
      ],
    );
  }
}

/// A setting that is on or off, with one line saying what it does.
class AgentSwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const AgentSwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final enabled = onChanged != null;
    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 10.h),
          child: Row(
            children: [
              Icon(icon, size: 20.sp, color: value ? c.primary : c.muted),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: DreamType.title(
                        14.5.sp,
                        color: enabled ? c.onSurface : c.muted,
                        weight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      subtitle,
                      style: DreamType.body(12.sp, color: c.muted),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 10.w),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: Colors.white,
                activeTrackColor: c.primary,
                inactiveThumbColor: Colors.white,
                inactiveTrackColor: c.muted.withValues(alpha: 0.35),
                trackOutlineColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
