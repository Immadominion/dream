import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/phoenix/phoenix_auth_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_animated_icon.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../intelligence/presentation/widgets/credits_widgets.dart';
import '../../../intelligence/providers/copy_trading_provider.dart';
import '../../../intelligence/utils/smart_copy_format.dart';
import '../../models/agent_models.dart';
import '../../providers/agents_providers.dart';
import '../../services/agents_service.dart';
import '../../utils/agent_format.dart';
import 'agent_avatar.dart';
import 'agent_orb.dart';
import 'agent_settings_fields.dart';
import 'agent_sparkline.dart';
import 'agent_widgets.dart';

/// Opens the hire sheet for [roster]. Resolves to the agent once it has
/// started, or null if the sheet was closed.
Future<Agent?> showHireAgentSheet(BuildContext context, RosterAgent roster) {
  return showModalBottomSheet<Agent>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => HireAgentSheet(roster: roster),
  );
}

/// Two steps: who the agent is (its face, its record, how it trades), then
/// how it should run (budget, risk, time, asking first,
/// practice). Practice is on by default for someone's first agent, and
/// locked on for an agent the roster (or the server) says is practice-only.
class HireAgentSheet extends ConsumerStatefulWidget {
  final RosterAgent roster;

  /// Opens straight on the settings step.
  final bool startOnSettings;

  const HireAgentSheet({
    super.key,
    required this.roster,
    this.startOnSettings = false,
  });

  @override
  ConsumerState<HireAgentSheet> createState() => _HireAgentSheetState();
}

class _HireAgentSheetState extends ConsumerState<HireAgentSheet>
    with SingleTickerProviderStateMixin {
  late int _step = widget.startOnSettings ? 1 : 0;

  final _budgetController = TextEditingController(text: '50');
  final _budgetFocus = FocusNode();
  double? _budget = 50;
  int _risk = 2;
  AgentRunFor _runFor = AgentRunFor.threeDays;
  bool _confirmTrades = false;
  late bool _practice;

  /// Why live can't be chosen; non-null locks Practice on.
  String? _liveBlockedReason;

  /// The lock came from the server's answer, not the roster, so it is
  /// announced.
  bool _blockedByServer = false;

  bool _busy = false;
  String? _problem;
  HireNextStep? _nextStep;

  /// The agent that just started: the sheet shows it for a beat, then
  /// closes with it.
  Agent? _started;
  AnimationController? _startedHold;

  @override
  void initState() {
    super.initState();
    final agents = ref.read(myAgentsProvider).agents;
    final external = ref.read(phoenixAuthProvider).isExternalWallet;
    final roster = widget.roster;
    if (!roster.liveAllowed) {
      _liveBlockedReason =
          roster.liveBlockedReason ??
          AgentsApiException.defaultMessage(AgentErrorCode.practiceOnly);
    }
    // Practice-only agent, first agent, or a wallet that cannot trade live.
    _practice = _liveBlocked || external || agents == null || agents.isEmpty;
  }

  bool get _liveBlocked => _liveBlockedReason != null;

  @override
  void dispose() {
    _startedHold?.dispose();
    _budgetController.dispose();
    _budgetFocus.dispose();
    super.dispose();
  }

  bool get _budgetOk => agentBudgetOk(_budget);

  void _goToSettings() {
    HapticFeedback.selectionClick();
    setState(() => _step = 1);
  }

  void _clearProblem() {
    if (_problem != null || _nextStep != null) {
      _problem = null;
      _nextStep = null;
    }
  }

  Future<void> _start() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_budgetOk) {
      setState(() => _nextStep = HireNextStep.fixBudget);
      return;
    }
    if (!_practice) {
      final copy = ref.read(copyTradingProvider);
      final block = liveHireBlock(
        isExternalWallet: ref.read(phoenixAuthProvider).isExternalWallet,
        creditsKnown: copy.pointsLoaded,
        credits: copy.points,
      );
      if (block != null) {
        setState(() {
          _nextStep = block;
          _problem = _blockMessage(block);
        });
        return;
      }
    }

    setState(() {
      _busy = true;
      _clearProblem();
    });
    final outcome = await ref
        .read(myAgentsProvider.notifier)
        .hire(
          HireRequest(
            kind: widget.roster.kind,
            mode: _practice ? AgentMode.practice : AgentMode.live,
            budgetUsd: _budget!,
            risk: _risk,
            runFor: _runFor,
            confirmTrades: _confirmTrades,
          ),
        );
    if (!mounted) return;
    if (outcome.ok) {
      HapticFeedback.mediumImpact();
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _busy = false;
        _started = outcome.agent;
        _step = 2;
      });
      _startedHold =
          AnimationController(
              vsync: this,
              duration: const Duration(milliseconds: 1500),
            )
            ..addStatusListener((status) {
              if (status == AnimationStatus.completed && mounted) {
                Navigator.of(context).pop(_started);
              }
            })
            ..forward();
      return;
    }
    if (outcome.nextStep == HireNextStep.practiceOnly) {
      // The roster was out of date: lock Practice on, with the server's
      // reason, the same as a practice-only roster row.
      setState(() {
        _busy = false;
        _practice = true;
        _liveBlockedReason = outcome.error!.message;
        _blockedByServer = true;
        _clearProblem();
      });
      return;
    }
    setState(() {
      _busy = false;
      _nextStep = outcome.nextStep;
      _problem = outcome.error?.message;
    });
  }

  static String _blockMessage(HireNextStep step) => switch (step) {
    HireNextStep.useDreamWallet =>
      'Live agents need a Dream wallet. Practice works with any wallet.',
    HireNextStep.buyCredits => AgentsApiException.defaultMessage(
      AgentErrorCode.noCredits,
    ),
    _ => AgentsApiException.defaultMessage(AgentErrorCode.unknown),
  };

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.94;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: AgentSheetSurface(
          child: AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0.04, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: switch (_step) {
                0 => _AboutStep(
                  key: const ValueKey('about'),
                  roster: widget.roster,
                  onNext: _goToSettings,
                ),
                1 => _settingsStep(context),
                _ => _StartedStep(
                  key: const ValueKey('started'),
                  roster: widget.roster,
                  practice: _practice,
                ),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _settingsStep(BuildContext context) {
    final c = context.dreamColors;
    final roster = widget.roster;
    final copy = ref.watch(copyTradingProvider);
    final external = ref.watch(phoenixAuthProvider).isExternalWallet;
    final isSample = ref.watch(agentsRosterProvider).isSample;
    // The server's reason (too small, too large, more than you have)
    // wins; otherwise what the app can tell from the number itself.
    final budgetError = _nextStep == HireNextStep.fixBudget
        ? (_problem ?? agentBudgetProblem(_budget) ?? 'Minimum \$10.')
        : agentBudgetProblem(_budget);

    return SingleChildScrollView(
      key: const ValueKey('settings'),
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
              if (!widget.startOnSettings) ...[
                DreamIconButton(
                  icon: PhosphorIconsBold.arrowLeft,
                  size: 38.r,
                  iconSize: 18.sp,
                  tooltip: 'Back',
                  onPressed: () => setState(() => _step = 0),
                ),
                SizedBox(width: 12.w),
              ],
              AgentAvatar(kind: roster.kind, size: 40.r),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      roster.name,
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
                      'Set its limits',
                      style: DreamType.body(12.5.sp, color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 22.h),
          const AgentSectionLabel(title: 'Budget'),
          SizedBox(height: 10.h),
          AgentBudgetField(
            controller: _budgetController,
            focusNode: _budgetFocus,
            error: budgetError,
            onChanged: (v) => setState(() {
              _budget = v;
              if (_nextStep == HireNextStep.fixBudget) _clearProblem();
            }),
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
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 4.h),
            child: Column(
              children: [
                AgentSwitchRow(
                  icon: PhosphorIconsFill.handPalm,
                  title: 'Ask before each trade',
                  subtitle: 'You get 10 minutes to approve each one.',
                  value: _confirmTrades,
                  onChanged: (v) => setState(() => _confirmTrades = v),
                ),
                Divider(height: 1, color: c.stroke.withValues(alpha: 0.5)),
                AgentSwitchRow(
                  icon: PhosphorIconsFill.graduationCap,
                  title: 'Practice with fake money',
                  subtitle: 'Free. Real prices, no real trades.',
                  value: _practice,
                  onChanged: external || _liveBlocked
                      ? null
                      : (v) => setState(() {
                          _practice = v;
                          _clearProblem();
                        }),
                ),
                if (_liveBlocked)
                  _LiveBlockedLine(
                    reason: _liveBlockedReason!,
                    announce: _blockedByServer,
                  ),
              ],
            ),
          ),
          // A practice-only agent needs no wallet note: the line under the
          // switch says why live is off.
          if (external && !_liveBlocked) ...[
            SizedBox(height: 10.h),
            const AgentInlineNote(
              icon: PhosphorIconsFill.lock,
              text:
                  'Live agents need a Dream wallet. Practice works with any wallet.',
            ),
          ] else if (!_practice) ...[
            SizedBox(height: 10.h),
            _LiveNote(
              credits: copy.points,
              creditsKnown: copy.pointsLoaded,
              onGetCredits: () => showCreditsSheet(context, ref),
            ),
          ],
          if (_problem != null && _nextStep != HireNextStep.fixBudget) ...[
            SizedBox(height: 10.h),
            _Problem(
              message: _problem!,
              step: _nextStep,
              onGetCredits: () => showCreditsSheet(context, ref),
              onRetry: _start,
              onUsePractice: () => setState(() {
                _practice = true;
                _clearProblem();
              }),
              onSeeAgents: () => Navigator.of(context).pop(),
            ),
          ],
          SizedBox(height: 22.h),
          DreamButton(
            label: _practice ? 'Start practice' : 'Start agent',
            icon: PhosphorIconsFill.play,
            tone: DreamButtonTone.accent,
            loading: _busy,
            onPressed: _budgetOk ? _start : null,
          ),
          SizedBox(height: 10.h),
          const AgentRiskFooter(),
          if (isSample) ...[
            SizedBox(height: 8.h),
            const Center(child: SampleDataTag()),
          ],
        ],
      ),
    );
  }
}

// ── Started ──────────────────────────────────────────────────────────────────

/// A beat after the agent starts: its face with a check drawn on, then the
/// sheet closes onto the agent's page.
class _StartedStep extends StatelessWidget {
  final RosterAgent roster;
  final bool practice;

  const _StartedStep({super.key, required this.roster, required this.practice});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 36.h, 16.w, 44.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 112.r,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: AgentAvatar(kind: roster.kind, size: 96.r),
                ),
                Positioned(
                  right: -6.r,
                  bottom: -6.r,
                  child: DreamAnimatedIcon(
                    asset: DreamAnimations.check,
                    size: 48.r,
                    // Plumpy's tick breaks out of the circle: a dark line
                    // keeps that part visible on the sheet.
                    line: c.onSurface,
                    fill: c.success,
                    repeat: false,
                    end: DreamAnimations.checkWhole,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 16.h),
          Text(
            '${roster.name} is on',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DreamType.title(
              22.sp,
              color: c.onSurface,
              weight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            practice ? 'Practice money' : 'Live',
            style: DreamType.body(13.5.sp, color: c.muted),
          ),
        ],
      ),
    );
  }
}

// ── Step 1: who it is ────────────────────────────────────────────────────────

/// Who the agent is, shown more than told: its face, its record as a
/// number and a curve, three trait chips, and the rules folded away.
class _AboutStep extends StatefulWidget {
  final RosterAgent roster;
  final VoidCallback onNext;

  const _AboutStep({super.key, required this.roster, required this.onNext});

  @override
  State<_AboutStep> createState() => _AboutStepState();
}

class _AboutStepState extends State<_AboutStep> {
  bool _decidesOpen = false;

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final roster = widget.roster;
    final hasRules =
        roster.howItDecides.isNotEmpty ||
        roster.markets != null ||
        roster.holdTime != null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 16.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.86, end: 1),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutBack,
              builder: (context, t, child) =>
                  Transform.scale(scale: t, child: child),
              child: AgentAvatar(kind: roster.kind, size: 96.r),
            ),
          ),
          SizedBox(height: 12.h),
          Text(
            roster.name,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DreamType.title(
              22.sp,
              color: c.onSurface,
              weight: FontWeight.w800,
            ),
          ),
          if (roster.tagline.isNotEmpty) ...[
            SizedBox(height: 4.h),
            Text(
              roster.tagline,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DreamType.body(13.5.sp, color: c.muted),
            ),
          ],
          SizedBox(height: 16.h),
          AgentRecordCard(record: roster.record, note: roster.recordNote),
          if (roster.traits.isNotEmpty) ...[
            SizedBox(height: 10.h),
            AgentTraitChips(traits: roster.traits, kind: roster.kind),
          ],
          if (hasRules) ...[
            SizedBox(height: 10.h),
            _HowItDecides(
              roster: roster,
              open: _decidesOpen,
              onToggle: () {
                HapticFeedback.selectionClick();
                setState(() => _decidesOpen = !_decidesOpen);
              },
            ),
          ],
          SizedBox(height: 18.h),
          DreamButton(
            label: 'Get started',
            icon: PhosphorIconsBold.arrowRight,
            tone: DreamButtonTone.accent,
            onPressed: widget.onNext,
          ),
          SizedBox(height: 10.h),
          const AgentRiskFooter(),
        ],
      ),
    );
  }
}

/// Three short facts as icon chips in one row.
class AgentTraitChips extends StatelessWidget {
  final List<String> traits;
  final AgentKind kind;

  const AgentTraitChips({super.key, required this.traits, required this.kind});

  /// An icon for a trait, by its words.
  static IconData iconFor(String trait) {
    final t = trait.toLowerCase();
    if (t.contains('funding') || t.contains('paid')) {
      return PhosphorIconsBold.coins;
    }
    if (t.contains('trader') || t.contains('cop')) {
      return PhosphorIconsBold.user;
    }
    if (t.contains('stop')) return PhosphorIconsBold.shieldCheck;
    if (t.contains('short')) return PhosphorIconsBold.arrowsDownUp;
    if (t.contains('long')) return PhosphorIconsBold.trendUp;
    if (t.contains('day') || t.contains('week')) {
      return PhosphorIconsBold.calendar;
    }
    if (t.contains('check') || t.contains('hour') || t.contains('minute')) {
      return PhosphorIconsBold.clock;
    }
    if (t.contains('size') || t.contains('budget')) {
      return PhosphorIconsBold.slidersHorizontal;
    }
    return PhosphorIconsBold.sparkle;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final tint = AgentOrbPalette.of(kind).base;
    final shown = traits.take(3).toList();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) SizedBox(width: 8.w),
            Expanded(
              child: DreamTile(
                padding: EdgeInsets.fromLTRB(8.w, 10.h, 8.w, 10.h),
                radius: 16.r,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(iconFor(shown[i]), size: 18.sp, color: tint),
                    SizedBox(height: 6.h),
                    Text(
                      shown[i],
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DreamType.body(
                        11.5.sp,
                        color: c.onSurface,
                        weight: FontWeight.w600,
                      ).copyWith(height: 1.2),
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

/// The rules, folded behind one row; markets and hold time go inside.
class _HowItDecides extends StatelessWidget {
  final RosterAgent roster;
  final bool open;
  final VoidCallback onToggle;

  const _HowItDecides({
    required this.roster,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return DreamTile(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Padding(
                padding: EdgeInsets.fromLTRB(14.w, 12.h, 12.w, 12.h),
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsBold.listBullets,
                      size: 17.sp,
                      color: c.muted,
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        'How it decides',
                        style: DreamType.title(
                          14.sp,
                          color: c.onSurface,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        PhosphorIconsBold.caretDown,
                        size: 16.sp,
                        color: c.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ClipRect(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: open
                  ? Padding(
                      padding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 14.h),
                      child: _Rules(roster: roster),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ),
        ],
      ),
    );
  }
}

class _Rules extends StatelessWidget {
  final RosterAgent roster;

  const _Rules({required this.roster});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final line in roster.howItDecides)
          Padding(
            padding: EdgeInsets.only(bottom: 8.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: EdgeInsets.only(top: 7.h, right: 10.w),
                  width: 5.r,
                  height: 5.r,
                  decoration: BoxDecoration(
                    color: AgentOrbPalette.of(roster.kind).base,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: DreamType.body(
                      13.sp,
                      color: c.onSurface,
                    ).copyWith(height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        if (roster.markets != null || roster.holdTime != null) ...[
          if (roster.howItDecides.isNotEmpty) SizedBox(height: 4.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (roster.markets != null)
                Expanded(
                  flex: 3,
                  child: _Fact(label: 'Markets', value: roster.markets!),
                ),
              if (roster.markets != null && roster.holdTime != null)
                SizedBox(width: 12.w),
              if (roster.holdTime != null)
                Expanded(
                  flex: 2,
                  child: _Fact(label: 'Holds', value: roster.holdTime!),
                ),
            ],
          ),
        ],
        if (roster.recordNote != null && roster.recordNote!.isNotEmpty) ...[
          SizedBox(height: 12.h),
          _Fact(
            label: 'About the record',
            value: roster.recordNote!,
            light: true,
          ),
        ],
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;
  final bool light;

  const _Fact({required this.label, required this.value, this.light = false});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: DreamType.label(10.sp, color: c.muted),
        ),
        SizedBox(height: 4.h),
        Text(
          value,
          style: light
              ? DreamType.body(12.sp, color: c.muted).copyWith(height: 1.4)
              : DreamType.title(
                  13.sp,
                  color: c.onSurface,
                  weight: FontWeight.w600,
                ),
        ),
      ],
    );
  }
}

/// The record as a picture: the return large, its period and source small,
/// the curve, and two stat chips. The server's full note lives under
/// "How it decides". With no record, one line: the [note] when it is short,
/// otherwise a plain "new" line.
class AgentRecordCard extends StatelessWidget {
  final AgentRecord? record;
  final String? note;

  const AgentRecordCard({super.key, required this.record, this.note});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final r = record;
    if (r == null || r.netReturnPct == null) {
      return DreamTile(
        padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
        child: Row(
          children: [
            Icon(PhosphorIconsFill.hourglass, size: 18.sp, color: c.muted),
            SizedBox(width: 10.w),
            Expanded(
              child: Text(
                (note != null && note!.length <= 40)
                    ? note!
                    : 'New · practice record builds from today',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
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

    final curve = r.curve;
    final dip = r.maxDrawdownPct;
    final trades = r.trades;
    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 14.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                agentRecordMove(r.netReturnPct),
                style: DreamType.number(
                  30.sp,
                  color: pnlColor(context, r.netReturnPct),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  agentRecordPeriodLine(r),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DreamType.body(
                    12.5.sp,
                    color: c.muted,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (curve != null && curve.length >= 2) ...[
            SizedBox(height: 10.h),
            AgentSparkline(curve: curve, height: 68.h),
          ],
          if (dip != null || trades != null) ...[
            SizedBox(height: 10.h),
            Wrap(
              spacing: 8.w,
              runSpacing: 6.h,
              children: [
                if (dip != null)
                  _StatChip(
                    icon: PhosphorIconsBold.trendDown,
                    text: 'Worst dip -${scPct(dip.abs(), decimals: 1)}',
                  ),
                if (trades != null)
                  _StatChip(
                    icon: PhosphorIconsBold.arrowsLeftRight,
                    text: trades == 1 ? '1 trade' : '${scCount(trades)} trades',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _StatChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: c.onSurface.withValues(alpha: 0.06),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.sp, color: c.muted),
          SizedBox(width: 5.w),
          Text(
            text,
            style: DreamType.body(
              12.sp,
              color: c.onSurface,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Step 2 notes ─────────────────────────────────────────────────────────────

/// One muted line under the locked Practice switch: why live is off.
class _LiveBlockedLine extends StatelessWidget {
  final String reason;
  final bool announce;

  const _LiveBlockedLine({required this.reason, required this.announce});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return Semantics(
      liveRegion: announce,
      label: reason,
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.only(bottom: 12.h),
        child: Row(
          children: [
            // Sits in the switch row's icon column.
            SizedBox(
              width: 20.sp,
              child: Icon(PhosphorIconsFill.lock, size: 13.sp, color: c.muted),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                reason,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DreamType.body(12.sp, color: c.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveNote extends StatelessWidget {
  final int credits;
  final bool creditsKnown;
  final VoidCallback onGetCredits;

  const _LiveNote({
    required this.credits,
    required this.creditsKnown,
    required this.onGetCredits,
  });

  @override
  Widget build(BuildContext context) {
    final none = creditsKnown && credits <= 0;
    final text = !creditsKnown
        ? 'Trades from your Dream wallet. Each live trade uses 1 credit.'
        : none
        ? 'Each live trade uses 1 credit. You have none.'
        : 'Each live trade uses 1 credit. You have ${scCount(credits)}.';
    return AgentInlineNote(
      icon: PhosphorIconsFill.lightning,
      tint: none ? AppColors.warning : null,
      text: text,
      actionLabel: none ? 'Get credits' : null,
      onAction: none ? onGetCredits : null,
    );
  }
}

class _Problem extends StatelessWidget {
  final String message;
  final HireNextStep? step;
  final VoidCallback onGetCredits;
  final VoidCallback onRetry;
  final VoidCallback onUsePractice;
  final VoidCallback onSeeAgents;

  const _Problem({
    required this.message,
    required this.step,
    required this.onGetCredits,
    required this.onRetry,
    required this.onUsePractice,
    required this.onSeeAgents,
  });

  @override
  Widget build(BuildContext context) {
    final (String? label, VoidCallback? action) = switch (step) {
      HireNextStep.buyCredits => ('Get credits', onGetCredits),
      HireNextStep.delegate => ('Try again', onRetry),
      HireNextStep.useDreamWallet => ('Use practice', onUsePractice),
      HireNextStep.stopAnAgent => ('Your agents', onSeeAgents),
      _ => (null, null),
    };
    return Semantics(
      liveRegion: true,
      child: AgentInlineNote(
        icon: PhosphorIconsFill.warningCircle,
        tint: AppColors.warning,
        text: message,
        actionLabel: label,
        onAction: action,
      ),
    );
  }
}
