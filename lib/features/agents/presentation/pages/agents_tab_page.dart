import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/providers/solana/wallet_name_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/dream_colors.dart';
import '../../../../core/theme/dream_type.dart';
import '../../../../shared/widgets/dream_animated_icon.dart';
import '../../../../shared/widgets/dream_kit.dart';
import '../../../../shared/widgets/header_over_body.dart';
import '../../../intelligence/models/intelligence_models.dart';
import '../../../intelligence/presentation/widgets/credits_widgets.dart';
import '../../../intelligence/providers/copy_trading_provider.dart';
import '../../../intelligence/utils/smart_copy_format.dart';
import '../../models/agent_models.dart';
import '../../providers/agents_providers.dart';
import '../../utils/agent_format.dart';
import '../widgets/agent_avatar.dart';
import '../widgets/agent_widgets.dart';
import '../widgets/hire_agent_sheet.dart';
import '../widgets/shadow_manage_sheet.dart';
import 'agent_page.dart';
import 'shadow_page.dart';

/// The Agents tab: the agents you run (your copies included, as Shadow),
/// then the roster to hire from.
class AgentsTabPage extends ConsumerWidget {
  const AgentsTabPage({super.key});

  Future<void> _refresh(WidgetRef ref) => Future.wait([
    ref.read(myAgentsProvider.notifier).load(),
    ref.read(agentsRosterProvider.notifier).load(),
    ref.read(copyTradingProvider.notifier).refreshFollowed(),
  ]);

  Future<void> _hire(
    BuildContext context,
    WidgetRef ref,
    RosterAgent roster,
  ) async {
    if (roster.isShadow) {
      context.push(ShadowPage.route);
      return;
    }
    final agent = await showHireAgentSheet(context, roster);
    if (agent == null || !context.mounted) return;
    context.push(AgentPage.pathFor(agent.id), extra: agent);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dreamColors;
    final mine = ref.watch(myAgentsProvider);
    final roster = ref.watch(agentsRosterProvider);
    final following = ref.watch(copyTradingProvider.select((s) => s.following));
    final isSample = roster.isSample || mine.isSample;

    return Scaffold(
      backgroundColor: c.background,
      body: AgentAvatarPrecache(
        child: SafeArea(
          bottom: false,
          child: HeaderOverBody(
            header: Padding(
              padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 6.h),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Agents',
                        style: DreamType.title(
                          24.sp,
                          color: c.onSurface,
                          weight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const CreditsPill(),
                ],
              ),
            ),
            body: RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: c.surfaceVariant,
              onRefresh: () => _refresh(ref),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  0,
                  12.h,
                  0,
                  MediaQuery.paddingOf(context).bottom + 104.h,
                ),
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w),
                    child: AgentSectionLabel(
                      title: 'Your agents',
                      trailing: [if (isSample) const SampleDataTag()],
                    ),
                  ),
                  SizedBox(height: 6.h),
                  _YourAgents(
                    state: mine,
                    following: following,
                    onOpenAgent: (a) =>
                        context.push(AgentPage.pathFor(a.id), extra: a),
                    onOpenShadow: (f) => showShadowManageSheet(context, f),
                    onRetry: () => ref.read(myAgentsProvider.notifier).load(),
                  ),
                  SizedBox(height: 22.h),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w),
                    child: const AgentSectionLabel(title: 'Hire an agent'),
                  ),
                  SizedBox(height: 10.h),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w),
                    child: _Roster(
                      state: roster,
                      onHire: (r) => _hire(context, ref, r),
                      onRetry: () =>
                          ref.read(agentsRosterProvider.notifier).load(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Your agents ──────────────────────────────────────────────────────────────

class _YourAgents extends StatelessWidget {
  final MyAgentsState state;
  final List<FollowedLeader> following;
  final ValueChanged<Agent> onOpenAgent;
  final ValueChanged<FollowedLeader> onOpenShadow;
  final VoidCallback onRetry;

  const _YourAgents({
    required this.state,
    required this.following,
    required this.onOpenAgent,
    required this.onOpenShadow,
    required this.onRetry,
  });

  /// Running first, then paused, then the ones that have finished.
  static List<Agent> _ordered(List<Agent> agents) {
    int rank(Agent a) => switch (a.status) {
      AgentStatus.running => 0,
      AgentStatus.paused => 1,
      AgentStatus.stopped || AgentStatus.ended => 2,
    };
    final indexed = agents.asMap().entries.toList()
      ..sort((x, y) {
        final r = rank(x.value).compareTo(rank(y.value));
        return r != 0 ? r : x.key.compareTo(y.key);
      });
    return [for (final e in indexed) e.value];
  }

  @override
  Widget build(BuildContext context) {
    final agents = state.agents;
    final loadingFirst = agents == null && state.isLoading;
    final failed = agents == null && !state.isLoading && state.error != null;
    final ordered = _ordered(agents ?? const []);
    final hasAny = ordered.isNotEmpty || following.isNotEmpty;

    final tiles = <Widget>[
      for (final a in ordered.where((a) => a.isActive))
        _AgentTile(agent: a, onTap: () => onOpenAgent(a)),
      for (final f in following)
        _ShadowTile(followed: f, onTap: () => onOpenShadow(f)),
      for (final a in ordered.where((a) => !a.isActive))
        _AgentTile(agent: a, onTap: () => onOpenAgent(a)),
      if (loadingFirst)
        for (var i = 0; i < (following.isEmpty ? 3 : 1); i++)
          const _TileSkeleton(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (tiles.isNotEmpty)
          SizedBox(
            height: 132.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              // Room around the orbs so their shadows are not cut.
              padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 4.h),
              itemCount: tiles.length,
              separatorBuilder: (_, _) => SizedBox(width: 4.w),
              itemBuilder: (_, i) => tiles[i],
            ),
          ),
        if (failed)
          Padding(
            padding: EdgeInsets.fromLTRB(
              16.w,
              tiles.isEmpty ? 6.h : 4.h,
              16.w,
              0,
            ),
            child: AgentInlineNote(
              icon: PhosphorIconsBold.wifiSlash,
              text: 'Couldn\'t load your agents.',
              actionLabel: 'Retry',
              onAction: onRetry,
            ),
          )
        else if (!hasAny && !loadingFirst)
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 6.h, 20.w, 2.h),
            child: Row(
              children: [
                DreamAnimatedIcon(
                  asset: DreamAnimations.sparkles,
                  size: 40.r,
                  line: context.dreamColors.onSurface,
                  fill: context.dreamColors.accent,
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    'No agents yet. Hire one below to trade while you\'re away.',
                    style: DreamType.body(
                      13.5.sp,
                      color: context.dreamColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Orb, name, and the status under it. "Running · +\$4.20 today" is drawn
/// as two short lines, split at the dot, so neither half breaks apart.
class _OrbTile extends StatelessWidget {
  final Widget orb;
  final String name;
  final String status;
  final Color? statusColor;

  /// Colour of the part after the dot (a P&L), when it differs.
  final Color? detailColor;
  final String semantics;
  final VoidCallback onTap;

  const _OrbTile({
    required this.orb,
    required this.name,
    required this.status,
    required this.semantics,
    required this.onTap,
    this.statusColor,
    this.detailColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final cut = status.indexOf(' · ');
    final lead = cut < 0 ? status : status.substring(0, cut);
    final detail = cut < 0 ? null : status.substring(cut + 3);
    TextStyle style(Color color) => DreamType.body(
      11.sp,
      color: color,
      weight: FontWeight.w600,
    ).copyWith(height: 1.25);

    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: DreamPress(
        onTap: onTap,
        scale: 0.95,
        child: SizedBox(
          width: 92.w,
          child: Column(
            children: [
              orb,
              SizedBox(height: 8.h),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: DreamType.title(
                  13.5.sp,
                  color: c.onSurface,
                  weight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                lead,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: style(statusColor ?? c.muted),
              ),
              if (detail != null)
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: style(detailColor ?? statusColor ?? c.muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AgentTile extends StatelessWidget {
  final Agent agent;
  final VoidCallback onTap;

  const _AgentTile({required this.agent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final status = agentStatusLine(agent);
    final mode = agent.isPractice ? 'practice' : 'live';
    return _OrbTile(
      orb: AgentAvatar(
        kind: agent.kind,
        size: 60.r,
        live: agent.isRunning,
        dimmed: !agent.isActive,
      ),
      name: agent.name,
      status: status,
      statusColor: agent.isPaused ? AppColors.warning : null,
      detailColor: agent.isRunning
          ? pnlColor(context, agent.stats.pnlTodayUsd)
          : null,
      semantics: '${agent.name}, $mode agent. $status',
      onTap: onTap,
    );
  }
}

class _ShadowTile extends ConsumerWidget {
  final FollowedLeader followed;
  final VoidCallback onTap;

  const _ShadowTile({required this.followed, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leader = followed.leader;
    final domain = ref.watch(walletNameProvider(leader.address)).asData?.value;
    final who = leader.label ?? domain ?? scShortAddress(leader.address);
    final status = followed.isPaused ? 'Paused · $who' : 'Copying · $who';
    return _OrbTile(
      orb: AgentAvatar(
        kind: AgentKind.copy,
        size: 60.r,
        live: !followed.isPaused,
      ),
      name: 'Shadow',
      status: status,
      statusColor: followed.isPaused ? AppColors.warning : null,
      semantics: 'Shadow, copy agent. $status',
      onTap: onTap,
    );
  }
}

class _TileSkeleton extends StatelessWidget {
  const _TileSkeleton();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 92.w,
      child: Column(
        children: [
          AgentSkeleton(width: 60.r, height: 60.r, circle: true),
          SizedBox(height: 10.h),
          AgentSkeleton(width: 52.w, height: 11.h),
          SizedBox(height: 6.h),
          AgentSkeleton(width: 70.w, height: 9.h),
        ],
      ),
    );
  }
}

// ── Roster ───────────────────────────────────────────────────────────────────

class _Roster extends StatelessWidget {
  final AgentsRosterState state;
  final ValueChanged<RosterAgent> onHire;
  final VoidCallback onRetry;

  const _Roster({
    required this.state,
    required this.onHire,
    required this.onRetry,
  });

  /// Shadow is always offered: copying works without the agents API.
  static const _shadow = RosterAgent(
    kind: AgentKind.copy,
    name: 'Shadow',
    tagline: 'Copies a trader you pick',
  );

  @override
  Widget build(BuildContext context) {
    final roster = state.roster;
    final cards = <RosterAgent>[
      ...?roster?.where((r) => !r.isShadow),
      roster?.firstWhere((r) => r.isShadow, orElse: () => _shadow) ?? _shadow,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (roster == null && state.isLoading)
          for (var i = 0; i < 3; i++) ...[
            const _RosterSkeleton(),
            SizedBox(height: 10.h),
          ]
        else if (roster == null && state.error != null) ...[
          AgentInlineNote(
            icon: PhosphorIconsBold.wifiSlash,
            text: 'Couldn\'t load the agents you can hire.',
            actionLabel: 'Retry',
            onAction: onRetry,
          ),
          SizedBox(height: 10.h),
        ],
        for (final r in cards) ...[
          _RosterCard(agent: r, onTap: () => onHire(r)),
          SizedBox(height: 10.h),
        ],
      ],
    );
  }
}

class _RosterCard extends StatelessWidget {
  final RosterAgent agent;
  final VoidCallback onTap;

  const _RosterCard({required this.agent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final record = agent.record;
    final recordLine = agent.isShadow
        ? 'Pick from ranked traders'
        : agentRecordLine(record);
    final pct = record?.netReturnPct;
    final practiceOnly = agent.practiceOnly && !agent.isShadow;

    return Semantics(
      button: true,
      label:
          '${agent.name}. ${agent.tagline}. $recordLine'
          '${practiceOnly ? '. Practice only' : ''}',
      excludeSemantics: true,
      child: DreamCard(
        onTap: onTap,
        padding: EdgeInsets.fromLTRB(14.w, 14.h, 12.w, 14.h),
        child: Row(
          children: [
            AgentAvatar(kind: agent.kind, size: 52.r),
            SizedBox(width: 14.w),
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
                      16.sp,
                      color: c.onSurface,
                      weight: FontWeight.w800,
                    ),
                  ),
                  if (agent.tagline.isNotEmpty) ...[
                    SizedBox(height: 2.h),
                    Text(
                      agent.tagline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DreamType.body(12.5.sp, color: c.muted),
                    ),
                  ],
                  SizedBox(height: 6.h),
                  // The tag sits beside the record line, or under it when
                  // the line is long.
                  Wrap(
                    spacing: 6.w,
                    runSpacing: 4.h,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _RecordLine(
                        text: recordLine,
                        pct: agent.isShadow ? null : pct,
                      ),
                      if (practiceOnly)
                        const DreamChip(
                          text: 'PRACTICE ONLY',
                          color: AppColors.info,
                          icon: PhosphorIconsFill.lock,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: 8.w),
            Icon(PhosphorIconsBold.caretRight, size: 16.sp, color: c.muted),
          ],
        ),
      ),
    );
  }
}

/// The record line, with its number coloured and signed.
class _RecordLine extends StatelessWidget {
  final String text;
  final double? pct;

  const _RecordLine({required this.text, required this.pct});

  @override
  Widget build(BuildContext context) {
    final c = context.dreamColors;
    final style = DreamType.body(
      12.sp,
      color: c.mutedSecondary,
      weight: FontWeight.w600,
    );
    final move = pct == null ? null : agentRecordMove(pct);
    if (move == null || !text.startsWith(move)) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: move,
            style: style.copyWith(
              color: pnlColor(context, pct),
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(text: text.substring(move.length)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

class _RosterSkeleton extends StatelessWidget {
  const _RosterSkeleton();

  @override
  Widget build(BuildContext context) {
    return DreamCard(
      padding: EdgeInsets.fromLTRB(14.w, 14.h, 12.w, 14.h),
      child: Row(
        children: [
          AgentSkeleton(width: 52.r, height: 52.r, circle: true),
          SizedBox(width: 14.w),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AgentSkeleton(width: 70.w, height: 13.h),
              SizedBox(height: 8.h),
              AgentSkeleton(width: 170.w, height: 10.h),
              SizedBox(height: 8.h),
              AgentSkeleton(width: 120.w, height: 9.h),
            ],
          ),
        ],
      ),
    );
  }
}
