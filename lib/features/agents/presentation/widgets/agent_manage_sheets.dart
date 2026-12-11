import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../models/agent_models.dart';
import '../../providers/agents_providers.dart';
import 'agent_avatar.dart';
import 'agent_settings_fields.dart';
import 'agent_widgets.dart';

/// Edit a running agent's limits. Practice or live is fixed for its life.
Future<void> showAgentSettingsSheet(BuildContext context, Agent agent) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => AgentSettingsSheet(agent: agent),
  );
}

class AgentSettingsSheet extends ConsumerStatefulWidget {
  final Agent agent;

  const AgentSettingsSheet({super.key, required this.agent});

  @override
  ConsumerState<AgentSettingsSheet> createState() => _AgentSettingsSheetState();
}

class _AgentSettingsSheetState extends ConsumerState<AgentSettingsSheet> {
  late final TextEditingController _budgetController;
  final _budgetFocus = FocusNode();
  late double? _budget = widget.agent.budgetUsd;
  late int _risk = widget.agent.risk;
  late AgentRunFor _runFor = widget.agent.runFor;
  late bool _confirmTrades = widget.agent.confirmTrades;
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    final b = widget.agent.budgetUsd;
    _budgetController = TextEditingController(
      text: b == null
          ? ''
          : b == b.roundToDouble()
          ? b.toStringAsFixed(0)
          : b.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _budgetController.dispose();
    _budgetFocus.dispose();
    super.dispose();
  }

  bool get _budgetOk => _budget != null && _budget! >= kAgentMinBudgetUsd;

  AgentUpdate get _changes {
    final a = widget.agent;
    return AgentUpdate(
      budgetUsd: _budget != a.budgetUsd ? _budget : null,
      risk: _risk != a.risk ? _risk : null,
      runFor: _runFor != a.runFor ? _runFor : null,
      confirmTrades: _confirmTrades != a.confirmTrades ? _confirmTrades : null,
    );
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final error = await ref
        .read(myAgentsProvider.notifier)
        .updateSettings(widget.agent.id, changes);
    if (!mounted) return;
    if (error == null) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _problem = error.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final agent = widget.agent;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.94,
        ),
        child: AgentSheetSurface(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16.w,
              8.h,
              16.w,
              MediaQuery.viewInsetsOf(context).bottom + 16.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AgentAvatar(kind: agent.kind, size: 40.r),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            agent.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DreamType.title(
                              18.sp,
                              color: c.onSurface,
                              weight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 2.h),
                          Text(
                            'Settings',
                            style: DreamType.body(12.5.sp, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    AgentModeTag(mode: agent.mode),
                  ],
                ),
                SizedBox(height: 22.h),
                const AgentSectionLabel(title: 'Budget'),
                SizedBox(height: 10.h),
                AgentBudgetField(
                  controller: _budgetController,
                  focusNode: _budgetFocus,
                  error: _budget != null && !_budgetOk
                      ? 'Minimum \$${kAgentMinBudgetUsd.toStringAsFixed(0)}.'
                      : null,
                  onChanged: (v) => setState(() => _budget = v),
                ),
                SizedBox(height: 20.h),
                AgentRiskTile(
                  risk: _risk,
                  budgetUsd: _budget,
                  onChanged: (v) => setState(() => _risk = v),
                ),
                SizedBox(height: 20.h),
                const AgentSectionLabel(title: 'Run for'),
                SizedBox(height: 10.h),
                AgentRunForPicker(
                  value: _runFor,
                  onChanged: (v) => setState(() => _runFor = v),
                ),
                SizedBox(height: 16.h),
                DreamTile(
                  padding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 4.h,
                  ),
                  child: AgentSwitchRow(
                    icon: PhosphorIconsFill.handPalm,
                    title: 'Ask before each trade',
                    subtitle: 'You get 10 minutes to approve each one.',
                    value: _confirmTrades,
                    onChanged: (v) => setState(() => _confirmTrades = v),
                  ),
                ),
                if (_problem != null) ...[
                  SizedBox(height: 10.h),
                  Semantics(
                    liveRegion: true,
                    child: AgentInlineNote(
                      icon: PhosphorIconsFill.warningCircle,
                      tint: AppColors.warning,
                      text: _problem!,
                    ),
                  ),
                ],
                SizedBox(height: 22.h),
                DreamButton(
                  label: 'Save',
                  icon: PhosphorIconsBold.check,
                  tone: DreamButtonTone.accent,
                  loading: _busy,
                  onPressed: _budgetOk ? _save : null,
                ),
                SizedBox(height: 10.h),
                const AgentRiskFooter(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks once before stopping for good. Resolves to true to stop.
Future<bool> confirmStopAgent(BuildContext context, Agent agent) async {
  final open = agent.positions.isNotEmpty
      ? agent.positions.length
      : agent.stats.openPositions;
  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (sheetContext) {
      final c = sheetContext.dreamColors;
      return AgentSheetSurface(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Stop ${agent.name}?',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DreamType.title(20.sp, color: c.onSurface),
              ),
              SizedBox(height: 6.h),
              Text(
                open == 0
                    ? 'It stops for good. You can hire it again later.'
                    : 'It closes its $open open ${open == 1 ? 'trade' : 'trades'} at the market price and stops for good.',
                style: DreamType.body(14.sp, color: c.muted),
              ),
              SizedBox(height: 22.h),
              Row(
                children: [
                  Expanded(
                    child: DreamButton(
                      label: 'Keep it',
                      size: DreamButtonSize.medium,
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: DreamButton(
                      label: open == 0 ? 'Stop' : 'Stop and close',
                      icon: PhosphorIconsFill.stop,
                      size: DreamButtonSize.medium,
                      tone: DreamButtonTone.danger,
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return result ?? false;
}
