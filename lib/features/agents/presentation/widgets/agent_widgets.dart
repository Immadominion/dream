import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../intelligence/presentation/widgets/smart_copy_widgets.dart'
    show pnlColor;
import '../../models/agent_models.dart';
import '../../utils/agent_format.dart';

export '../../../intelligence/presentation/widgets/smart_copy_widgets.dart'
    show pnlColor;

/// Small caps label with optional widgets on the right, as on the copy tab.
class AgentSectionLabel extends StatelessWidget {
  final String title;
  final List<Widget> trailing;

  const AgentSectionLabel({
    super.key,
    required this.title,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DreamType.label(11.sp, color: context.dreamColors.muted),
              ),
            ),
          ),
          for (var i = 0; i < trailing.length; i++) ...[
            SizedBox(width: 6.w),
            trailing[i],
          ],
        ],
      ),
    );
  }
}

/// "SAMPLE DATA", the same outlined tag Smart Copy uses.
class SampleDataTag extends StatelessWidget {
  const SampleDataTag({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.dreamColors;
    return Semantics(
      label: 'Sample data, not from the server',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4.r),
          border: Border.all(color: colors.stroke),
        ),
        child: Text(
          'SAMPLE DATA',
          style: TextStyle(
            color: colors.mutedSecondary,
            fontSize: 8.sp,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}

/// Status in words with a dot: "Running", "Paused · daily limit".
class AgentStatusPill extends StatelessWidget {
  final Agent agent;

  const AgentStatusPill({super.key, required this.agent});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final color = switch (agent.status) {
      AgentStatus.running => AppColors.success,
      AgentStatus.paused => AppColors.warning,
      AgentStatus.stopped || AgentStatus.ended => c.muted,
    };
    final why = agentPauseWords(agent);
    final text = why == null
        ? agentStatusWord(agent)
        : '${agentStatusWord(agent)} · $why';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: color.withValues(alpha: 0.14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7.r,
            height: 7.r,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: 6.w),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DreamType.title(
                12.5.sp,
                color: c.onSurface,
                weight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "PRACTICE" or "LIVE": always in words.
class AgentModeTag extends StatelessWidget {
  final AgentMode mode;

  const AgentModeTag({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    final practice = mode == AgentMode.practice;
    return DreamChip(
      text: practice ? 'PRACTICE' : 'LIVE',
      color: practice ? AppColors.info : AppColors.primaryLight,
      icon: practice
          ? PhosphorIconsFill.graduationCap
          : PhosphorIconsFill.lightning,
    );
  }
}

/// The compact pill under a trade message: "Opened · SOL Long · $40.00 · 3×".
class AgentTradeChip extends StatelessWidget {
  final AgentEvent event;

  const AgentTradeChip({super.key, required this.event});

  @override
  Widget build(BuildContext context) {
    final text = agentTradeChip(event);
    if (text == null) return const SizedBox.shrink();
    final c = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final d = event.data;

    final (IconData icon, Color tint) = switch (event.type) {
      AgentEventType.closed => (
        (d.pnlUsd ?? 0) >= 0
            ? PhosphorIconsFill.checkCircle
            : PhosphorIconsFill.minusCircle,
        pnlColor(context, d.pnlUsd),
      ),
      _ => (
        d.side == 'short'
            ? PhosphorIconsFill.arrowCircleDownRight
            : PhosphorIconsFill.arrowCircleUpRight,
        d.side == 'short' ? AppColors.bearish : AppColors.bullish,
      ),
    };
    final reason = event.type == AgentEventType.closed
        ? agentCloseReasonWords(d.reason)
        : null;

    return Container(
      padding: EdgeInsets.fromLTRB(8.w, 6.h, 12.w, 6.h),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: s.tile),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16.sp, color: tint),
          SizedBox(width: 6.w),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DreamType.title(
                12.5.sp,
                color: c.onSurface,
                weight: FontWeight.w700,
              ),
            ),
          ),
          if (reason != null) ...[
            SizedBox(width: 6.w),
            Text(reason, style: DreamType.body(11.5.sp, color: c.muted)),
          ],
        ],
      ),
    );
  }
}

/// A quiet line for a failed load, with an optional retry.
class AgentInlineNote extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? tint;

  const AgentInlineNote({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final color = tint ?? c.muted;
    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 12.h, 10.w, 12.h),
      child: Row(
        children: [
          Icon(icon, size: 18.sp, color: color),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              text,
              style: DreamType.body(12.5.sp, color: c.onSurface),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            SizedBox(width: 8.w),
            DreamButton(
              label: actionLabel!,
              size: DreamButtonSize.small,
              tone: DreamButtonTone.raisedHigh,
              expand: false,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// Grey blocks in the shape of what is loading. Shown only when there is
/// nothing on screen yet.
class AgentSkeleton extends StatelessWidget {
  final double width;
  final double height;
  final bool circle;

  const AgentSkeleton({
    super.key,
    required this.width,
    required this.height,
    this.circle = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        decoration: circle
            ? BoxDecoration(color: s.tile, shape: BoxShape.circle)
            : ShapeDecoration(color: s.tile, shape: dreamShape(6.r)),
      ),
    );
  }
}

/// The drag handle at the top of every agents sheet.
class AgentSheetHandle extends StatelessWidget {
  const AgentSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40.w,
        height: 5.h,
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: context.dreamColors.stroke,
        ),
      ),
    );
  }
}

/// The face every agents sheet sits on: rounded top, the drag handle
/// pinned above the content, and content clipped to the curve.
class AgentSheetSurface extends StatelessWidget {
  final Widget child;

  const AgentSheetSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(30.r)),
    );
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: context.dreamColors.surface,
          shape: shape,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: 10.h),
              const AgentSheetHandle(),
              SizedBox(height: 6.h),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Agents can lose money. Markets are risky." under every start button.
class AgentRiskFooter extends StatelessWidget {
  const AgentRiskFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      'Agents can lose money. Markets are risky.',
      textAlign: TextAlign.center,
      style: DreamType.body(11.5.sp, color: context.dreamColors.muted),
    );
  }
}
