// ═════════════════════════════════════════════════════════════════════════════
// SAMPLE DATA. NOT REAL.
//
// Answers shaped exactly like dream-server's /v1/agents* contract
// (docs/AGENTS.md). The app uses them while the server has no agents API
// (the roster answers 404) or when a review build asks for fixtures, and
// every screen that shows them says "SAMPLE DATA". Nothing here trades.
//
// Prices, lines and most records are invented to look like an ordinary week
// on perps. Rider's return, period, trade count and worst dip are its
// Revision 1 backtest result; the shape of its curve is illustrative.
// ═════════════════════════════════════════════════════════════════════════════

import '../models/agent_models.dart';
import '../services/agents_service.dart';

/// Keeps a small set of agents in memory, so hiring, pausing, approving and
/// stopping all work on sample data.
class SampleAgentsSource implements AgentsSource {
  SampleAgentsSource({
    this.latency = const Duration(milliseconds: 350),
    bool seeded = true,
    DateTime? now,
  }) : _now = now {
    if (seeded) _seed();
  }

  final Duration latency;
  final DateTime? _now;
  final List<Agent> _agents = [];
  final Map<String, List<AgentEvent>> _events = {};
  int _nextId = 100;

  DateTime get _clock => (_now ?? DateTime.now()).toUtc();

  @override
  bool get isSample => true;

  Future<void> _wait() =>
      latency == Duration.zero ? Future.value() : Future.delayed(latency);

  @override
  Future<List<RosterAgent>> fetchRoster() async {
    await _wait();
    return RosterAgent.listFromJson(sampleRosterJson());
  }

  @override
  Future<List<Agent>> fetchAgents() async {
    await _wait();
    return List.unmodifiable(_agents.map(_withLastEvent));
  }

  @override
  Future<Agent> hire(HireRequest request) async {
    await _wait();
    if (request.budgetUsd < kAgentMinBudgetUsd) {
      throw AgentsApiException.of(AgentErrorCode.budgetTooSmall, status: 400);
    }
    if (request.budgetUsd > kAgentMaxBudgetUsd) {
      throw AgentsApiException.of(AgentErrorCode.budgetTooLarge, status: 400);
    }
    if (_agents.where((a) => a.isActive).length >= kMaxActiveAgents) {
      throw AgentsApiException.of(AgentErrorCode.tooManyAgents, status: 409);
    }
    final roster = RosterAgent.listFromJson(sampleRosterJson());
    final row = roster.where((r) => r.kind == request.kind).firstOrNull;
    if (row != null && !row.liveAllowed && request.mode == AgentMode.live) {
      throw AgentsApiException(
        AgentErrorCode.practiceOnly,
        row.liveBlockedReason ??
            AgentsApiException.defaultMessage(AgentErrorCode.practiceOnly),
        status: 409,
      );
    }
    final name = row?.name ?? roster.first.name;
    final id = 'sample-${_nextId++}';
    final now = _clock;
    final agent = Agent(
      id: id,
      kind: request.kind,
      name: name,
      mode: request.mode,
      status: AgentStatus.running,
      risk: request.risk,
      budgetUsd: request.budgetUsd,
      runFor: request.runFor,
      endsAt: _endsAt(now, request.runFor),
      confirmTrades: request.confirmTrades,
      createdAt: now,
    );
    _agents.insert(0, agent);
    _events[id] = [
      _event(id, AgentEventType.started, _startedText(request), at: now),
    ];
    return _withLastEvent(agent);
  }

  @override
  Future<Agent> update(String agentId, AgentUpdate update) async {
    await _wait();
    if (update.budgetUsd != null && update.budgetUsd! < kAgentMinBudgetUsd) {
      throw AgentsApiException.of(AgentErrorCode.budgetTooSmall, status: 400);
    }
    if (update.budgetUsd != null && update.budgetUsd! > kAgentMaxBudgetUsd) {
      throw AgentsApiException.of(AgentErrorCode.budgetTooLarge, status: 400);
    }
    return _replace(
      agentId,
      (a) => a.copyWith(
        budgetUsd: update.budgetUsd,
        risk: update.risk,
        confirmTrades: update.confirmTrades,
        runFor: update.runFor,
      ),
    );
  }

  @override
  Future<Agent> pause(String agentId) async {
    await _wait();
    _post(agentId, AgentEventType.paused, 'Paused. I won\'t open new trades.');
    return _replace(
      agentId,
      (a) => a.copyWith(
        status: AgentStatus.paused,
        pausedReason: AgentPauseReason.user,
      ),
    );
  }

  @override
  Future<Agent> resume(String agentId) async {
    await _wait();
    _post(agentId, AgentEventType.resumed, 'Back on.');
    return _replace(
      agentId,
      (a) => a.copyWith(status: AgentStatus.running, clearPausedReason: true),
    );
  }

  @override
  Future<Agent> stop(String agentId) async {
    await _wait();
    final agent = _find(agentId);
    final open = agent.positions.length;
    _post(
      agentId,
      AgentEventType.stopped,
      open == 0
          ? 'Stopped.'
          : 'Stopped. I closed my $open open ${open == 1 ? 'trade' : 'trades'}.',
    );
    return _replace(
      agentId,
      (a) => a.copyWith(
        status: AgentStatus.stopped,
        clearPausedReason: true,
        positions: const [],
        stats: AgentStats(
          pnlUsd: a.stats.pnlUsd,
          pnlTodayUsd: a.stats.pnlTodayUsd,
          trades: a.stats.trades,
          wins: a.stats.wins,
        ),
      ),
    );
  }

  @override
  Future<List<AgentEvent>> fetchEvents(
    String agentId, {
    DateTime? before,
    int limit = 50,
  }) async {
    await _wait();
    _find(agentId);
    final all = _events[agentId] ?? const <AgentEvent>[];
    return all
        .where(
          (e) =>
              before == null ||
              (e.createdAt != null && e.createdAt!.isBefore(before)),
        )
        .take(limit)
        .toList(growable: false);
  }

  @override
  Future<AgentEvent> answerProposal(
    String agentId,
    String eventId, {
    required bool approve,
  }) async {
    await _wait();
    final list = _events[agentId];
    final i = list?.indexWhere((e) => e.id == eventId) ?? -1;
    if (list == null || i < 0) {
      throw AgentsApiException.of(AgentErrorCode.notFound, status: 404);
    }
    final proposal = list[i];
    final expired = !proposal.isPendingAt(_clock);
    final answered = proposal.copyWith(
      data: proposal.data.withProposalStatus(
        expired
            ? ProposalStatus.expired
            : approve
            ? ProposalStatus.approved
            : ProposalStatus.declined,
      ),
    );
    list[i] = answered;
    if (!expired && approve) {
      final d = proposal.data;
      list.insert(
        0,
        AgentEvent(
          id: 'sample-ev-${_nextId++}',
          agentId: agentId,
          createdAt: _clock,
          type: AgentEventType.opened,
          text:
              'Done. I went ${d.side ?? 'long'} on ${d.symbol ?? 'it'} as you approved.',
          data: AgentEventData(
            symbol: d.symbol,
            side: d.side,
            sizeUsd: d.sizeUsd,
            leverage: d.leverage,
            entryPrice: d.entryPrice,
            stopPrice: d.stopPrice,
            takeProfitPrice: d.takeProfitPrice,
          ),
        ),
      );
    }
    return answered;
  }

  // ── Store ──────────────────────────────────────────────────────────────────

  Agent _find(String id) {
    for (final a in _agents) {
      if (a.id == id) return a;
    }
    throw AgentsApiException.of(AgentErrorCode.notFound, status: 404);
  }

  Agent _replace(String id, Agent Function(Agent) change) {
    final i = _agents.indexWhere((a) => a.id == id);
    if (i < 0) {
      throw AgentsApiException.of(AgentErrorCode.notFound, status: 404);
    }
    _agents[i] = change(_agents[i]);
    return _withLastEvent(_agents[i]);
  }

  Agent _withLastEvent(Agent a) {
    final events = _events[a.id];
    return Agent(
      id: a.id,
      kind: a.kind,
      name: a.name,
      mode: a.mode,
      status: a.status,
      pausedReason: a.pausedReason,
      risk: a.risk,
      budgetUsd: a.budgetUsd,
      runFor: a.runFor,
      endsAt: a.endsAt,
      confirmTrades: a.confirmTrades,
      createdAt: a.createdAt,
      stats: a.stats,
      positions: a.positions,
      lastEvent: events == null || events.isEmpty ? null : events.first,
    );
  }

  void _post(String agentId, AgentEventType type, String text) {
    _find(agentId);
    (_events[agentId] ??= []).insert(0, _event(agentId, type, text));
  }

  AgentEvent _event(
    String agentId,
    AgentEventType type,
    String text, {
    DateTime? at,
  }) => AgentEvent(
    id: 'sample-ev-${_nextId++}',
    agentId: agentId,
    createdAt: at ?? _clock,
    type: type,
    text: text,
  );

  /// The server's started line (dream-server-longtail, agents/text.ts).
  static String _startedText(HireRequest r) {
    final money = r.mode == AgentMode.practice
        ? '${_usd(r.budgetUsd)} of practice money'
        : 'a ${_usd(r.budgetUsd)} budget, trading live';
    const risk = ['very low', 'low', 'medium', 'high', 'very high'];
    final run = switch (r.runFor) {
      AgentRunFor.oneDay => 'for 1 day',
      AgentRunFor.threeDays => 'for 3 days',
      AgentRunFor.oneWeek => 'for 1 week',
      AgentRunFor.open => 'until you stop me',
    };
    final checks = switch (r.kind) {
      AgentKind.scout =>
        'the coins that are trending or gaining fast each hour',
      AgentKind.trend => '$_majors once a day',
      _ => '$_majors each hour',
    };
    final ask = r.confirmTrades ? ' I\'ll ask you before each trade.' : '';
    return 'I\'m on with $money at ${risk[r.risk.clamp(1, 5) - 1]} risk, '
        '$run. I check $checks.$ask';
  }

  static const _majors = 'BTC, ETH, SOL and the 3 busiest crypto markets';

  static String _usd(double v) => v == v.roundToDouble()
      ? '\$${v.toStringAsFixed(0)}'
      : '\$${v.toStringAsFixed(2)}';

  static DateTime? _endsAt(DateTime from, AgentRunFor runFor) =>
      switch (runFor) {
        AgentRunFor.oneDay => from.add(const Duration(days: 1)),
        AgentRunFor.threeDays => from.add(const Duration(days: 3)),
        AgentRunFor.oneWeek => from.add(const Duration(days: 7)),
        AgentRunFor.open => null,
      };

  void _seed() {
    final now = _clock;
    String ago(Duration d) => now.subtract(d).toIso8601String();
    String ahead(Duration d) => now.add(d).toIso8601String();

    final agents = Agent.listFromJson({
      'agents': [
        {
          'id': 'sample-rider',
          'kind': 'trend',
          'name': 'Rider',
          'mode': 'practice',
          'status': 'running',
          'pausedReason': null,
          'risk': 3,
          'budgetUsd': 200,
          'runFor': 'open',
          'endsAt': null,
          'confirmTrades': false,
          'createdAt': ago(const Duration(days: 9, hours: 2)),
          'stats': {
            'pnlUsd': 12.4,
            'pnlTodayUsd': 4.2,
            'trades': 3,
            'wins': 2,
            'openPositions': 1,
          },
          'positions': [
            {
              'symbol': 'SOL',
              'side': 'long',
              'sizeUsd': 120,
              'collateralUsd': 40,
              'leverage': 3,
              'entryPrice': 184.2,
              'stopPrice': 160.8,
              'takeProfitPrice': null,
              'markPrice': 186.1,
              'pnlUsd': 1.24,
              'openedAt': ago(const Duration(days: 2, hours: 12)),
            },
          ],
          'lastEvent': null,
        },
        {
          'id': 'sample-scout',
          'kind': 'scout',
          'name': 'Scout',
          'mode': 'practice',
          'status': 'running',
          'pausedReason': null,
          'risk': 2,
          'budgetUsd': 100,
          'runFor': '7d',
          'endsAt': ahead(const Duration(days: 5, hours: 4)),
          'confirmTrades': true,
          'createdAt': ago(const Duration(days: 1, hours: 20)),
          'stats': {
            'pnlUsd': -2.1,
            'pnlTodayUsd': 0,
            'trades': 1,
            'wins': 0,
            'openPositions': 0,
          },
          'positions': <Object>[],
          'lastEvent': null,
        },
        {
          'id': 'sample-carry',
          'kind': 'carry',
          'name': 'Carry',
          'mode': 'practice',
          'status': 'paused',
          'pausedReason': 'daily_loss',
          'risk': 4,
          'budgetUsd': 80,
          'runFor': '3d',
          'endsAt': ahead(const Duration(days: 2, hours: 1)),
          'confirmTrades': false,
          'createdAt': ago(const Duration(hours: 23)),
          'stats': {
            'pnlUsd': -9.6,
            'pnlTodayUsd': -12.2,
            'trades': 4,
            'wins': 2,
            'openPositions': 0,
          },
          'positions': <Object>[],
          'lastEvent': null,
        },
      ],
    });
    _agents.addAll(agents);

    // Growable: pauses, answers and new trades are added later.
    List<AgentEvent> events(List<Map<String, dynamic>> rows) => [
      ...AgentEvent.listFromJson({'events': rows}),
    ];

    _events['sample-rider'] = events([
      {
        'id': 'r6',
        'agentId': 'sample-rider',
        'createdAt': ago(const Duration(hours: 12)),
        'type': 'daily_summary',
        'text':
            'Yesterday I closed 1 trade: 1 win and 0 losses, up \$9.80 after fees. I hold 1 open position.',
        'data': <String, Object>{},
      },
      {
        'id': 'r5',
        'agentId': 'sample-rider',
        'createdAt': ago(const Duration(days: 1, hours: 12)),
        'type': 'closed',
        'text':
            'ETH\'s trend changed, so I closed the long at \$3,412.50 for a \$9.80 gain after fees.',
        'data': {
          'symbol': 'ETH',
          'side': 'long',
          'sizeUsd': 120,
          'leverage': 3,
          'exitPrice': 3412.5,
          'pnlUsd': 9.8,
          'reason': 'time',
        },
      },
      {
        'id': 'r4',
        'agentId': 'sample-rider',
        'createdAt': ago(const Duration(days: 2, hours: 12)),
        'type': 'opened',
        'text':
            'SOL has risen over the last 4 weeks and sits above its 50-day average. I went long \$40 at 3×. Stop \$160.80.',
        'data': {
          'symbol': 'SOL',
          'side': 'long',
          'sizeUsd': 40,
          'leverage': 3,
          'entryPrice': 184.2,
          'stopPrice': 160.8,
        },
      },
      {
        'id': 'r3',
        'agentId': 'sample-rider',
        'createdAt': ago(const Duration(days: 4, hours: 12)),
        'type': 'skipped',
        'text':
            'BTC set up a long, but I already hold 3 positions, my limit. I let it go.',
        'data': {'symbol': 'BTC', 'side': 'long'},
      },
      {
        'id': 'r2',
        'agentId': 'sample-rider',
        'createdAt': ago(const Duration(days: 6, hours: 12)),
        'type': 'closed',
        'text':
            'BTC hit my stop at \$94,210.00. I closed the short for a \$1.90 loss after fees.',
        'data': {
          'symbol': 'BTC',
          'side': 'short',
          'sizeUsd': 120,
          'leverage': 3,
          'exitPrice': 94210,
          'pnlUsd': -1.9,
          'reason': 'stop',
        },
      },
      {
        'id': 'r1',
        'agentId': 'sample-rider',
        'createdAt': ago(const Duration(days: 9, hours: 2)),
        'type': 'started',
        'text': _startedText(
          const HireRequest(
            kind: AgentKind.trend,
            mode: AgentMode.practice,
            budgetUsd: 200,
            risk: 3,
            runFor: AgentRunFor.open,
            confirmTrades: false,
          ),
        ),
        'data': <String, Object>{},
      },
    ]);

    _events['sample-scout'] = events([
      {
        'id': 's4',
        'agentId': 'sample-scout',
        'createdAt': ago(const Duration(minutes: 2)),
        'type': 'proposal',
        'text':
            'SUI broke its high of the last day on 2.1× its usual volume. I\'d go long \$15 at 2× with a stop at \$4.1820 and a target at \$4.6140. Approve within 10 minutes?',
        'data': {
          'symbol': 'SUI',
          'side': 'long',
          'sizeUsd': 15,
          'leverage': 2,
          'entryPrice': 4.326,
          'stopPrice': 4.182,
          'takeProfitPrice': 4.614,
          'proposalStatus': 'pending',
          'expiresAt': ahead(const Duration(minutes: 8)),
        },
      },
      {
        'id': 's3',
        'agentId': 'sample-scout',
        'createdAt': ago(const Duration(hours: 7)),
        'type': 'proposal_expired',
        'text':
            'You didn\'t answer within 10 minutes, so I let the WIF long go.',
        'data': {'symbol': 'WIF', 'side': 'long', 'proposalStatus': 'expired'},
      },
      {
        'id': 's2',
        'agentId': 'sample-scout',
        'createdAt': ago(const Duration(hours: 20)),
        'type': 'closed',
        'text':
            'JUP hit my stop at \$0.8812. I closed the long for a \$2.10 loss after fees.',
        'data': {
          'symbol': 'JUP',
          'side': 'long',
          'sizeUsd': 30,
          'leverage': 2,
          'exitPrice': 0.8812,
          'pnlUsd': -2.1,
          'reason': 'stop',
        },
      },
      {
        'id': 's1',
        'agentId': 'sample-scout',
        'createdAt': ago(const Duration(days: 1, hours: 20)),
        'type': 'started',
        'text': _startedText(
          const HireRequest(
            kind: AgentKind.scout,
            mode: AgentMode.practice,
            budgetUsd: 100,
            risk: 2,
            runFor: AgentRunFor.oneWeek,
            confirmTrades: true,
          ),
        ),
        'data': <String, Object>{},
      },
    ]);

    _events['sample-carry'] = events([
      {
        'id': 'c3',
        'agentId': 'sample-carry',
        'createdAt': ago(const Duration(hours: 3)),
        'type': 'paused',
        'text':
            'I\'m \$12.20 down today, at my \$12 daily loss limit. I\'ll stop opening trades until 00:00 UTC.',
        'data': {'reason': 'daily_loss'},
      },
      {
        'id': 'c2',
        'agentId': 'sample-carry',
        'createdAt': ago(const Duration(hours: 4)),
        'type': 'closed',
        'text':
            'ETH hit my stop at \$3,388.40. I closed the short for an \$8.40 loss after fees.',
        'data': {
          'symbol': 'ETH',
          'side': 'short',
          'sizeUsd': 80,
          'leverage': 4,
          'exitPrice': 3388.4,
          'pnlUsd': -8.4,
          'reason': 'stop',
        },
      },
      {
        'id': 'c1',
        'agentId': 'sample-carry',
        'createdAt': ago(const Duration(hours: 23)),
        'type': 'started',
        'text': _startedText(
          const HireRequest(
            kind: AgentKind.carry,
            mode: AgentMode.practice,
            budgetUsd: 80,
            risk: 4,
            runFor: AgentRunFor.threeDays,
            confirmTrades: false,
          ),
        ),
        'data': <String, Object>{},
      },
    ]);
  }
}

/// The roster as `GET /v1/agents/roster` sends it. Snap (`reversion`) left
/// the roster in Revision 1; Scout and Carry are practice-only until their
/// records qualify.
Map<String, dynamic> sampleRosterJson() => {
  'agents': [
    {
      'kind': 'trend',
      'name': 'Rider',
      'tagline': 'Rides strong trends on the big coins',
      'description':
          'Rider follows the trend on the biggest coins. It checks once a day and holds while the trend lasts, with a stop set the moment it enters.',
      'markets': 'BTC, ETH, SOL and the 3 busiest crypto markets',
      'holdTime': 'Days to weeks',
      'howItDecides': [
        'Checks once a day.',
        'Goes long when a coin has risen over the last 4 weeks and sits above its 50-day average. Shorts the mirror image.',
        'Holds until that changes.',
        'Every trade has a stop at 3× the coin\'s usual daily move.',
      ],
      'traits': ['Checks once a day', 'Long or short', 'Stop on every trade'],
      'record': {
        'source': 'backtest',
        'days': 3235,
        'netReturnPct': 1609.5,
        'trades': 611,
        'winRatePct': null,
        'maxDrawdownPct': 33.8,
        'curve': _riderCurve,
      },
      'recordNote':
          'Backtest on BTC, ETH and SOL, Feb 2018 to Dec 2026, net of fees.',
      'liveAllowed': true,
      'liveBlockedReason': null,
    },
    {
      'kind': 'scout',
      'name': 'Scout',
      'tagline': 'Catches coins that are heating up',
      'description':
          'Scout watches the coins that are trending or gaining fast, and trades them only when price breaks out on real volume.',
      'markets': 'Coins that are trending or gaining fast',
      'holdTime': 'Up to a day',
      'howItDecides': [
        'Watches the coins that are trending or gaining fast right now.',
        'Goes long when one breaks its high of the last day on at least 1.5× its usual volume. Never shorts.',
        'Every trade has a stop at 1.5× the coin\'s usual hourly move and a target at 3×.',
        'Closes any trade still open after 24 hours.',
      ],
      'traits': ['Checks every hour', 'Long only', 'Stop and target'],
      'record': {
        'source': 'practice',
        'days': 12,
        'netReturnPct': 2.4,
        'trades': 9,
        'winRatePct': 44,
        'maxDrawdownPct': 6.1,
        'curve': _scoutCurve,
      },
      'recordNote':
          'Dream\'s house practice account, \$1,000 at medium risk, over the last 12 days, net of fees.',
      'liveAllowed': false,
      'liveBlockedReason':
          'Practice only until its record is positive after fees.',
    },
    {
      'kind': 'carry',
      'name': 'Carry',
      'tagline': 'Gets paid funding when the crowd leans too far',
      'description':
          'When one side of a market pays the other a high funding rate, Carry takes the side that gets paid, unless price is running hard against it.',
      'markets': 'BTC, ETH, SOL and the 3 busiest crypto markets',
      'holdTime': 'Up to a day',
      'howItDecides': [
        'When one side pays the other 0.01% an hour or more in funding, takes the side that gets paid.',
        'Skips it when price is already running hard against that side.',
        'Every trade has a stop at 2.5× the coin\'s usual hourly move and a target at 2×.',
        'Closes after 24 hours, or sooner once the payments drop below 0.005% an hour.',
      ],
      'traits': ['Checks every hour', 'Earns funding', 'Stop and target'],
      'record': null,
      'recordNote': 'New · practice record builds from today',
      'liveAllowed': false,
      'liveBlockedReason':
          'Practice only until its record is positive after fees.',
    },
    {
      'kind': 'copy',
      'name': 'Shadow',
      'tagline': 'Copies a trader you pick',
      'description':
          'Shadow mirrors a trader you choose in Smart Copy, at the size and stop you set.',
      'markets': 'Whatever the leader trades',
      'holdTime': 'As long as the leader holds',
      'howItDecides': [
        'You pick a trader in Smart Copy.',
        'When they open or close a trade, Shadow does the same at your copy size.',
        'Your stop-loss applies to every copied trade.',
      ],
      'traits': ['Copies a trader', 'Your size', 'Your stop-loss'],
      'record': null,
      'recordNote': 'Depends on the trader you copy.',
      'liveAllowed': true,
      'liveBlockedReason': null,
    },
  ],
};

/// Cumulative % at 60 even steps over Rider's backtest. Ends at its real
/// result; the path between is illustrative.
const _riderCurve = <double>[
  0.0,
  18.1,
  41.5,
  49.8,
  47.1,
  40.2,
  47.9,
  41.9,
  31.1,
  40.4,
  49.5,
  65.2,
  60.0,
  68.4,
  76.1,
  61.7,
  78.6,
  93.3,
  152.1,
  170.1,
  180.4,
  229.5,
  252.9,
  302.8,
  310.0,
  339.8,
  407.2,
  468.0,
  504.4,
  476.8,
  531.5,
  568.8,
  650.6,
  705.0,
  642.4,
  568.3,
  520.1,
  484.9,
  432.9,
  440.6,
  443.6,
  583.4,
  612.8,
  695.1,
  784.3,
  806.9,
  729.7,
  851.8,
  865.1,
  982.9,
  912.8,
  924.1,
  1106.2,
  1343.2,
  1250.1,
  1159.5,
  1219.5,
  1382.0,
  1481.5,
  1609.5,
];

/// Cumulative % over Scout's 12 practice days (invented).
const _scoutCurve = <double>[
  0.0,
  -0.8,
  0.2,
  -0.8,
  -0.2,
  -1.6,
  -0.6,
  -0.7,
  1.1,
  2.2,
  2.3,
  2.0,
  2.6,
  2.6,
  1.6,
  2.4,
  -0.5,
  -0.6,
  2.0,
  2.7,
  1.1,
  2.5,
  2.7,
  2.0,
  1.4,
  1.6,
  2.6,
  2.6,
  4.8,
  3.8,
  2.4,
  1.5,
  0.8,
  -0.4,
  -1.6,
  0.7,
  0.4,
  0.8,
  -0.6,
  -0.5,
  0.2,
  -0.2,
  1.1,
  2.9,
  3.7,
  3.7,
  3.6,
  4.4,
  3.2,
  4.5,
  3.9,
  4.3,
  3.0,
  2.0,
  1.1,
  1.8,
  1.9,
  2.1,
  3.4,
  2.4,
];
