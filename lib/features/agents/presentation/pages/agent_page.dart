import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_animated_icon.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../../shared/widgets/header_over_body.dart';
import '../../../intelligence/presentation/widgets/credits_widgets.dart';
import '../../../intelligence/utils/smart_copy_format.dart';
import '../../models/agent_models.dart';
import '../../providers/agents_providers.dart';
import '../../services/agents_service.dart';
import '../../utils/agent_format.dart';
import '../widgets/agent_manage_sheets.dart';
import '../widgets/agent_avatar.dart';
import '../widgets/agent_orb.dart';
import '../widgets/agent_widgets.dart';
import '../widgets/hire_agent_sheet.dart';

/// One agent: who it is and how it is doing, its open trades, and what it
/// has done, as a thread of messages grouped by day. Pause, settings and
/// stop sit at the bottom.
class AgentPage extends ConsumerStatefulWidget {
  final String agentId;

  /// What the caller already knows, drawn until the list answers.
  final Agent? initial;

  const AgentPage({super.key, required this.agentId, this.initial});

  static const route = '/agents/:id';
  static String pathFor(String id) => '/agents/${Uri.encodeComponent(id)}';

  @override
  ConsumerState<AgentPage> createState() => _AgentPageState();
}

enum _Action { pause, resume, stop }

class _AgentPageState extends ConsumerState<AgentPage> {
  Timer? _tick;
  _Action? _acting;

  @override
  void initState() {
    super.initState();
    // Opening shows what is known at once and fetches again, quietly, when
    // it is old.
    Future.microtask(() {
      if (!mounted) return;
      ref.read(myAgentsProvider.notifier).refreshIfStale();
    });
    // Proposal countdowns move on their own.
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      final events = ref.read(agentEventsProvider(widget.agentId)).events;
      final now = ref.read(agentsClockProvider)();
      if (mounted && (events?.any((e) => e.isPendingAt(now)) ?? false)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String get _id => widget.agentId;

  Future<void> _refresh() => Future.wait([
    ref.read(myAgentsProvider.notifier).load(),
    ref.read(agentEventsProvider(_id).notifier).load(),
  ]);

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: context.dreamColors.surfaceVariant,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _run(_Action action, Agent agent) async {
    final notifier = ref.read(myAgentsProvider.notifier);
    if (action == _Action.stop && !await confirmStopAgent(context, agent)) {
      return;
    }
    if (!mounted) return;
    setState(() => _acting = action);
    final error = await switch (action) {
      _Action.pause => notifier.pause(_id),
      _Action.resume => notifier.resume(_id),
      _Action.stop => notifier.stop(_id),
    };
    if (!mounted) return;
    setState(() => _acting = null);
    if (error == null) {
      HapticFeedback.mediumImpact();
      ref.read(agentEventsProvider(_id).notifier).load(silent: true);
      return;
    }
    if (error.code == AgentErrorCode.noCredits) {
      showCreditsSheet(context, ref);
    }
    _say(error.message);
  }

  Future<void> _answer(AgentEvent event, {required bool approve}) async {
    final error = await ref
        .read(agentEventsProvider(_id).notifier)
        .answer(event.id, approve: approve);
    if (!mounted) return;
    if (error == null) {
      HapticFeedback.mediumImpact();
      return;
    }
    if (error.code == AgentErrorCode.noCredits) showCreditsSheet(context, ref);
    _say(error.message);
  }

  Future<void> _hireAgain(Agent agent) async {
    final roster = ref.read(agentsRosterProvider).roster;
    RosterAgent? entry;
    for (final r in roster ?? const <RosterAgent>[]) {
      if (r.kind == agent.kind) entry = r;
    }
    entry ??= RosterAgent(kind: agent.kind, name: agent.name, tagline: '');
    await showHireAgentSheet(context, entry);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final mine = ref.watch(myAgentsProvider);
    final events = ref.watch(agentEventsProvider(_id));
    final now = ref.watch(agentsClockProvider)();
    final agent = mine.byId(_id) ?? widget.initial;
    final gone = agent == null && mine.agents != null && !mine.isLoading;
    final busy = mine.busy.contains(_id);

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: HeaderOverBody(
                header: _Header(agent: agent, now: now),
                body: RefreshIndicator(
                  color: AppColors.primary,
                  backgroundColor: c.surfaceVariant,
                  onRefresh: _refresh,
                  child: agent == null
                      ? _Missing(gone: gone)
                      : _Body(
                          agent: agent,
                          events: events,
                          now: now,
                          isSample: mine.isSample,
                          onAnswer: _answer,
                          onLoadMore: () => ref
                              .read(agentEventsProvider(_id).notifier)
                              .loadMore(),
                          onRetryEvents: () => ref
                              .read(agentEventsProvider(_id).notifier)
                              .load(),
                          onGetCredits: () => showCreditsSheet(context, ref),
                        ),
                ),
              ),
            ),
            if (agent != null)
              _ActionBar(
                agent: agent,
                acting: busy ? _acting : null,
                busy: busy,
                onPause: () => _run(_Action.pause, agent),
                onResume: () => _run(_Action.resume, agent),
                onStop: () => _run(_Action.stop, agent),
                onSettings: () => showAgentSettingsSheet(context, agent),
                onHireAgain: () => _hireAgain(agent),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Header ───────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final Agent? agent;
  final DateTime now;

  const _Header({required this.agent, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final a = agent;
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 4.h),
      child: Row(
        children: [
          DreamIconButton(
            icon: PhosphorIconsFill.arrowLeft,
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          if (a != null) ...[
            SizedBox(width: 12.w),
            AgentAvatar(
              kind: a.kind,
              size: 40.r,
              live: a.isRunning,
              dimmed: !a.isActive,
              semanticLabel: a.name,
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DreamType.title(
                        20.sp,
                        color: c.onSurface,
                        weight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    agentRunWords(a, now: now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DreamType.body(12.5.sp, color: c.muted),
                  ),
                ],
              ),
            ),
            SizedBox(width: 8.w),
            AgentModeTag(mode: a.mode),
          ],
        ],
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  final bool gone;

  const _Missing({required this.gone});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16.w, 20.h, 16.w, 24.h),
      children: [
        if (gone)
          Padding(
            padding: EdgeInsets.only(top: 40.h),
            child: Column(
              children: [
                Icon(PhosphorIconsFill.ghost, size: 36.sp, color: c.muted),
                SizedBox(height: 12.h),
                Text(
                  'This agent isn\'t in your list anymore.',
                  textAlign: TextAlign.center,
                  style: DreamType.body(14.sp, color: c.muted),
                ),
              ],
            ),
          )
        else ...[
          Row(
            children: [
              AgentSkeleton(width: 120.w, height: 28.h),
              const Spacer(),
              AgentSkeleton(width: 70.w, height: 22.h),
            ],
          ),
          SizedBox(height: 16.h),
          AgentSkeleton(width: double.infinity, height: 96.h),
          SizedBox(height: 22.h),
          AgentSkeleton(width: double.infinity, height: 72.h),
          SizedBox(height: 10.h),
          AgentSkeleton(width: double.infinity, height: 72.h),
        ],
      ],
    );
  }
}

// ── Body ─────────────────────────────────────────────────────────────────────

class _Body extends StatelessWidget {
  final Agent agent;
  final AgentEventsState events;
  final DateTime now;
  final bool isSample;
  final Future<void> Function(AgentEvent, {required bool approve}) onAnswer;
  final VoidCallback onLoadMore;
  final VoidCallback onRetryEvents;
  final VoidCallback onGetCredits;

  const _Body({
    required this.agent,
    required this.events,
    required this.now,
    required this.isSample,
    required this.onAnswer,
    required this.onLoadMore,
    required this.onRetryEvents,
    required this.onGetCredits,
  });

  @override
  Widget build(BuildContext context) {
    final explainer = agentPauseExplainer(agent);
    final list = events.events;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 24.h),
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: AgentStatusPill(agent: agent),
              ),
            ),
            if (isSample) ...[SizedBox(width: 8.w), const SampleDataTag()],
          ],
        ),
        if (explainer != null) ...[
          SizedBox(height: 10.h),
          AgentInlineNote(
            icon: agent.pausedReason == AgentPauseReason.user
                ? PhosphorIconsFill.pause
                : PhosphorIconsFill.warningCircle,
            tint: agent.pausedReason == AgentPauseReason.user
                ? null
                : AppColors.warning,
            text: explainer,
            actionLabel: agent.pausedReason == AgentPauseReason.noCredits
                ? 'Get credits'
                : null,
            onAction: agent.pausedReason == AgentPauseReason.noCredits
                ? onGetCredits
                : null,
          ),
        ],
        SizedBox(height: 14.h),
        _StatsCard(agent: agent),
        SizedBox(height: 24.h),
        AgentSectionLabel(
          title: 'Open trades',
          trailing: [
            if (agent.shownPositions.isNotEmpty)
              DreamChip(
                text: '${agent.shownPositions.length}',
                color: context.dreamColors.muted,
              ),
          ],
        ),
        SizedBox(height: 10.h),
        if (agent.shownPositions.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: Row(
              children: [
                // A running agent is still looking; a stopped one is not.
                if (agent.isActive) ...[
                  DreamAnimatedIcon(
                    asset: DreamAnimations.search,
                    size: 32.r,
                    line: context.dreamColors.onSurface,
                    fill: context.dreamColors.accent,
                  ),
                  SizedBox(width: 8.w),
                ],
                Expanded(
                  child: Text(
                    agent.isActive
                        ? 'No open trades right now.'
                        : 'No open trades.',
                    style: DreamType.body(
                      13.sp,
                      color: context.dreamColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          for (final p in agent.shownPositions) ...[
            _PositionCard(position: p),
            SizedBox(height: 10.h),
          ],
        SizedBox(height: 24.h),
        const AgentSectionLabel(title: 'Activity'),
        SizedBox(height: 6.h),
        if (list == null && events.isLoading)
          for (var i = 0; i < 3; i++) const _MessageSkeleton()
        else if (list == null && events.error != null)
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: AgentInlineNote(
              icon: PhosphorIconsBold.wifiSlash,
              text: 'Couldn\'t load what it has done.',
              actionLabel: 'Retry',
              onAction: onRetryEvents,
            ),
          )
        else if (list != null && list.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 6.h, 4.w, 0),
            child: Text(
              'Nothing yet. It posts here when it opens, skips or closes a trade.',
              style: DreamType.body(13.sp, color: context.dreamColors.muted),
            ),
          )
        else if (list != null)
          ..._thread(context, list),
        if (list != null && list.isNotEmpty && events.hasMore) ...[
          SizedBox(height: 8.h),
          Center(
            child: DreamButton(
              label: 'Show earlier',
              size: DreamButtonSize.small,
              expand: false,
              loading: events.isLoadingMore,
              onPressed: events.isLoadingMore ? null : onLoadMore,
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _thread(BuildContext context, List<AgentEvent> list) {
    final out = <Widget>[];
    String? day;
    for (final e in list) {
      final at = e.createdAt;
      final label = at == null ? null : agentDayLabel(at, now: now);
      if (label != null && label != day) {
        day = label;
        out.add(_DayLabel(label: label));
      }
      out.add(
        _EventMessage(
          agent: agent,
          event: e,
          now: now,
          answering: events.answering.contains(e.id),
          onAnswer: onAnswer,
        ),
      );
    }
    return out;
  }
}

class _StatsCard extends StatelessWidget {
  final Agent agent;

  const _StatsCard({required this.agent});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final s = agent.stats;
    final level = AgentRiskLevel.of(agent.risk);
    final setup = [
      if (agent.budgetUsd != null) '${scUsd(agent.budgetUsd)} budget',
      '${level.word} risk',
      if (agent.confirmTrades) 'asks first',
    ].join(' · ');

    return DreamCard(
      padding: EdgeInsets.fromLTRB(14.w, 14.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: DreamStat(
                  label: 'Total P&L',
                  value: scPnl(s.pnlUsd),
                  valueColor: pnlColor(context, s.pnlUsd),
                  valueSize: 20.sp,
                ),
              ),
              Expanded(
                flex: 4,
                child: DreamStat(
                  label: 'Today',
                  value: scPnl(s.pnlTodayUsd),
                  valueColor: pnlColor(context, s.pnlTodayUsd),
                  valueSize: 16.sp,
                ),
              ),
              Expanded(
                flex: 3,
                child: DreamStat(
                  label: 'Trades',
                  value: scCount(s.trades),
                  valueSize: 16.sp,
                ),
              ),
              Expanded(
                flex: 3,
                child: DreamStat(
                  label: 'Won',
                  value: scPct(s.winRatePct),
                  valueSize: 16.sp,
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Divider(height: 1, color: c.stroke.withValues(alpha: 0.5)),
          SizedBox(height: 10.h),
          Row(
            children: [
              Icon(PhosphorIconsFill.sliders, size: 14.sp, color: c.muted),
              SizedBox(width: 6.w),
              Expanded(
                child: Text(
                  setup,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DreamType.body(
                    12.sp,
                    color: c.muted,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PositionCard extends StatelessWidget {
  final AgentPosition position;

  const _PositionCard({required this.position});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final p = position;
    final long = p.side != 'short';
    final sideColor = long ? AppColors.bullish : AppColors.bearish;

    return DreamTile(
      padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                p.symbol,
                style: DreamType.title(
                  16.sp,
                  color: c.onSurface,
                  weight: FontWeight.w800,
                ),
              ),
              SizedBox(width: 8.w),
              DreamChip(
                text:
                    '${agentSideWord(p.side).toUpperCase()}${p.leverage == null ? '' : ' ${scLeverage(p.leverage)}'}',
                color: sideColor,
                icon: long
                    ? PhosphorIconsFill.arrowUpRight
                    : PhosphorIconsFill.arrowDownRight,
              ),
              const Spacer(),
              // Not filled yet: no profit or loss to show.
              if (p.isOpening)
                DreamChip(
                  text: 'OPENING',
                  color: c.muted,
                  icon: PhosphorIconsFill.hourglass,
                )
              else
                Text(
                  scPnl(p.pnlUsd),
                  style: DreamType.number(
                    17.sp,
                    color: pnlColor(context, p.pnlUsd),
                  ),
                ),
            ],
          ),
          SizedBox(height: 10.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DreamStat(
                  label: 'Size',
                  value: scUsd(p.sizeUsd),
                  valueSize: 13.5.sp,
                ),
              ),
              Expanded(
                child: DreamStat(
                  label: 'Entry',
                  value: scPrice(p.entryPrice),
                  valueSize: 13.5.sp,
                ),
              ),
              Expanded(
                child: DreamStat(
                  label: 'Stop',
                  value: scPrice(p.stopPrice),
                  valueSize: 13.5.sp,
                ),
              ),
              Expanded(
                child: DreamStat(
                  label: 'Target',
                  value: scPrice(p.takeProfitPrice),
                  valueSize: 13.5.sp,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Thread ───────────────────────────────────────────────────────────────────

class _DayLabel extends StatelessWidget {
  final String label;

  const _DayLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    final s = DreamSurfaces.of(context);
    return Padding(
      padding: EdgeInsets.only(top: 14.h, bottom: 10.h),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: s.tile,
          ),
          child: Semantics(
            header: true,
            child: Text(
              label,
              style: DreamType.label(10.5.sp, color: context.dreamColors.muted),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lifecycle events (started, paused, resumed, stopped, ended) read as a
/// quiet centred line; everything else is a message from the agent.
bool _isSystemLine(AgentEventType t) => switch (t) {
  AgentEventType.started ||
  AgentEventType.paused ||
  AgentEventType.resumed ||
  AgentEventType.stopped ||
  AgentEventType.ended => true,
  _ => false,
};

class _EventMessage extends StatelessWidget {
  final Agent agent;
  final AgentEvent event;
  final DateTime now;
  final bool answering;
  final Future<void> Function(AgentEvent, {required bool approve}) onAnswer;

  const _EventMessage({
    required this.agent,
    required this.event,
    required this.now,
    required this.answering,
    required this.onAnswer,
  });

  @override
  Widget build(BuildContext context) {
    if (_isSystemLine(event.type)) {
      return _SystemLine(event: event);
    }
    final c = context.dreamColors;
    final s = DreamSurfaces.of(context);
    final at = event.createdAt;
    final quiet =
        event.type == AgentEventType.skipped ||
        event.type == AgentEventType.proposalExpired;
    final isProposal = event.type == AgentEventType.proposal;
    final isError = event.type == AgentEventType.error;
    final pending = isProposal && event.isPendingAt(now);
    final palette = AgentOrbPalette.of(agent.kind);

    final bubble = Container(
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 11.h),
      decoration: ShapeDecoration(
        color: quiet ? Colors.transparent : s.card,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(6.r),
            topRight: Radius.circular(18.r),
            bottomLeft: Radius.circular(18.r),
            bottomRight: Radius.circular(18.r),
          ),
          side: BorderSide(
            color: pending
                ? palette.base.withValues(alpha: 0.7)
                : isError
                ? AppColors.warning.withValues(alpha: 0.6)
                : quiet
                ? c.stroke
                : s.cardRim,
            width: pending ? 1.4 : 1,
          ),
        ),
        shadows: quiet
            ? null
            : [
                BoxShadow(
                  color: s.shadow,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isError || event.type == AgentEventType.dailySummary) ...[
            Row(
              children: [
                Icon(
                  isError
                      ? PhosphorIconsFill.warningCircle
                      : PhosphorIconsFill.calendarCheck,
                  size: 14.sp,
                  color: isError ? AppColors.warning : c.muted,
                ),
                SizedBox(width: 5.w),
                Text(
                  isError ? 'Problem' : 'Day summary',
                  style: DreamType.label(
                    10.5.sp,
                    color: isError ? AppColors.warning : c.muted,
                  ),
                ),
              ],
            ),
            SizedBox(height: 5.h),
          ],
          Text(
            event.text.isEmpty ? _fallbackText(event) : event.text,
            style: DreamType.body(
              13.5.sp,
              color: quiet ? c.muted : c.onSurface,
            ).copyWith(height: 1.38),
          ),
          if (agentTradeChip(event) != null) ...[
            SizedBox(height: 9.h),
            AgentTradeChip(event: event),
          ],
          if (event.type == AgentEventType.dailySummary &&
              event.data.pnlUsd != null) ...[
            SizedBox(height: 8.h),
            Text(
              '${scPnl(event.data.pnlUsd)} today',
              style: DreamType.title(
                13.sp,
                color: pnlColor(context, event.data.pnlUsd),
                weight: FontWeight.w800,
              ),
            ),
          ],
          if (isProposal) ...[
            SizedBox(height: 10.h),
            _ProposalFooter(
              event: event,
              now: now,
              pending: pending,
              answering: answering,
              onAnswer: onAnswer,
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 2.h),
              child: AgentAvatar(kind: agent.kind, size: 28.r),
            ),
            SizedBox(width: 8.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.only(left: 2.w, bottom: 4.h),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            agent.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DreamType.title(
                              12.5.sp,
                              color: c.onSurface,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (at != null) ...[
                          SizedBox(width: 6.w),
                          Text(
                            agentClock(at),
                            style: DreamType.body(11.sp, color: c.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  bubble,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fallbackText(AgentEvent e) => switch (e.type) {
    AgentEventType.opened => 'Opened a trade.',
    AgentEventType.closed => 'Closed a trade.',
    AgentEventType.skipped => 'Looked, and passed.',
    AgentEventType.proposal => 'Wants to open a trade.',
    AgentEventType.proposalExpired => 'The trade idea expired.',
    AgentEventType.dailySummary => 'Here is the day.',
    AgentEventType.error => 'Something went wrong.',
    _ => '',
  };
}

class _ProposalFooter extends StatelessWidget {
  final AgentEvent event;
  final DateTime now;
  final bool pending;
  final bool answering;
  final Future<void> Function(AgentEvent, {required bool approve}) onAnswer;

  const _ProposalFooter({
    required this.event,
    required this.now,
    required this.pending,
    required this.answering,
    required this.onAnswer,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    if (!pending) {
      final (
        String word,
        IconData icon,
        Color color,
      ) = switch (event.data.proposalStatus) {
        ProposalStatus.approved => (
          'Approved',
          PhosphorIconsFill.checkCircle,
          AppColors.success,
        ),
        ProposalStatus.declined => (
          'Declined',
          PhosphorIconsFill.xCircle,
          c.muted,
        ),
        _ => ('Expired', PhosphorIconsFill.clockCountdown, c.muted),
      };
      return Row(
        children: [
          Icon(icon, size: 15.sp, color: color),
          SizedBox(width: 5.w),
          Text(
            word,
            style: DreamType.title(
              12.5.sp,
              color: color,
              weight: FontWeight.w700,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(
              PhosphorIconsFill.timer,
              size: 14.sp,
              color: AppColors.warning,
            ),
            SizedBox(width: 5.w),
            Text(
              proposalExpiryWords(event.data.expiresAt, now: now),
              style: DreamType.body(
                12.sp,
                color: c.onSurface,
                weight: FontWeight.w600,
              ),
            ),
          ],
        ),
        SizedBox(height: 10.h),
        Row(
          children: [
            Expanded(
              child: DreamButton(
                label: 'Decline',
                size: DreamButtonSize.small,
                onPressed: answering
                    ? null
                    : () => onAnswer(event, approve: false),
              ),
            ),
            SizedBox(width: 8.w),
            Expanded(
              child: DreamButton(
                label: 'Approve',
                icon: PhosphorIconsBold.check,
                size: DreamButtonSize.small,
                tone: DreamButtonTone.accent,
                loading: answering,
                onPressed: answering
                    ? null
                    : () => onAnswer(event, approve: true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SystemLine extends StatelessWidget {
  final AgentEvent event;

  const _SystemLine({required this.event});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final icon = switch (event.type) {
      AgentEventType.started => PhosphorIconsFill.play,
      AgentEventType.paused => PhosphorIconsFill.pause,
      AgentEventType.resumed => PhosphorIconsFill.play,
      AgentEventType.stopped => PhosphorIconsFill.stop,
      _ => PhosphorIconsFill.flagCheckered,
    };
    final at = event.createdAt;
    final text = event.text.isNotEmpty
        ? event.text
        : switch (event.type) {
            AgentEventType.started => 'Started.',
            AgentEventType.paused => 'Paused.',
            AgentEventType.resumed => 'Running again.',
            AgentEventType.stopped => 'Stopped.',
            _ => 'Run ended.',
          };
    final style = DreamType.body(
      12.sp,
      color: c.muted,
      weight: FontWeight.w600,
    ).copyWith(height: 1.35);
    final iconGap = 5.w;
    final span = TextSpan(
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.only(right: iconGap),
            child: Icon(icon, size: 12.sp, color: c.muted),
          ),
        ),
        TextSpan(text: text),
        // Non-breaking spaces: the time stays with the last word and never
        // splits from its "am"/"pm".
        if (at != null)
          TextSpan(
            text: '\u00A0\u00A0${agentClock(at).replaceAll(' ', '\u00A0')}',
            style: style.copyWith(color: c.mutedSecondary),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(24.w, 2.h, 24.w, 14.h),
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: SizedBox(
            width: _balancedWidth(
              context,
              span,
              style,
              Size(12.sp + iconGap, 12.sp),
              constraints.maxWidth,
            ),
            child: Text.rich(span, textAlign: TextAlign.center, style: style),
          ),
        ),
      ),
    );
  }

  /// The narrowest width that keeps the same number of lines, so a long
  /// line wraps into even lines instead of leaving one word alone on the
  /// last.
  static double _balancedWidth(
    BuildContext context,
    InlineSpan span,
    TextStyle style,
    Size icon,
    double maxWidth,
  ) {
    if (!maxWidth.isFinite) return maxWidth;
    final scaler = MediaQuery.textScalerOf(context);
    final fontSize = style.fontSize ?? 14;
    final iconScale = scaler.scale(fontSize) / fontSize;
    final painter = TextPainter(
      text: TextSpan(
        style: DefaultTextStyle.of(context).style.merge(style),
        children: [span],
      ),
      textAlign: TextAlign.center,
      textDirection: Directionality.of(context),
      textScaler: scaler,
    );
    try {
      painter.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: icon * iconScale,
          alignment: PlaceholderAlignment.middle,
        ),
      ]);
      painter.layout(maxWidth: maxWidth);
      final lines = painter.computeLineMetrics().length;
      if (lines <= 1) return maxWidth;
      var fits = maxWidth;
      var tooNarrow = maxWidth / lines;
      for (var i = 0; i < 10 && fits - tooNarrow > 1; i++) {
        final mid = (fits + tooNarrow) / 2;
        painter.layout(maxWidth: mid);
        if (painter.computeLineMetrics().length > lines) {
          tooNarrow = mid;
        } else {
          fits = mid;
        }
      }
      // A little slack, so rounding never adds a line.
      return (fits.ceilToDouble() + 2).clamp(0, maxWidth).toDouble();
    } finally {
      painter.dispose();
    }
  }
}

class _MessageSkeleton extends StatelessWidget {
  const _MessageSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 8.h, bottom: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AgentSkeleton(width: 28.r, height: 28.r, circle: true),
          SizedBox(width: 8.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AgentSkeleton(width: 80.w, height: 10.h),
                SizedBox(height: 8.h),
                AgentSkeleton(width: double.infinity, height: 58.h),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Actions ──────────────────────────────────────────────────────────────────

class _ActionBar extends StatelessWidget {
  final Agent agent;
  final _Action? acting;
  final bool busy;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onStop;
  final VoidCallback onSettings;
  final VoidCallback onHireAgain;

  const _ActionBar({
    required this.agent,
    required this.acting,
    required this.busy,
    required this.onPause,
    required this.onResume,
    required this.onStop,
    required this.onSettings,
    required this.onHireAgain,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final paused = agent.isPaused;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.background,
        border: Border(top: BorderSide(color: c.stroke.withValues(alpha: 0.5))),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, bottom + 10.h),
        child: agent.isActive
            ? Row(
                children: [
                  Expanded(
                    child: DreamButton(
                      label: paused ? 'Resume' : 'Pause',
                      size: DreamButtonSize.medium,
                      tone: DreamButtonTone.raisedHigh,
                      loading:
                          acting == _Action.pause || acting == _Action.resume,
                      onPressed: busy ? null : (paused ? onResume : onPause),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: DreamButton(
                      label: 'Settings',
                      size: DreamButtonSize.medium,
                      onPressed: busy ? null : onSettings,
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: DreamButton(
                      label: 'Stop',
                      size: DreamButtonSize.medium,
                      tone: DreamButtonTone.danger,
                      loading: acting == _Action.stop,
                      onPressed: busy ? null : onStop,
                    ),
                  ),
                ],
              )
            : DreamButton(
                label: 'Hire ${agent.name} again',
                icon: PhosphorIconsFill.arrowClockwise,
                size: DreamButtonSize.medium,
                tone: DreamButtonTone.raisedHigh,
                onPressed: onHireAgain,
              ),
      ),
    );
  }
}
