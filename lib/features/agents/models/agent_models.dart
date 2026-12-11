// Dream Agents data models (11 Dec 2026).
//
// These mirror the dream-server `/v1/agents*` contract in docs/AGENTS.md one
// to one. Amounts are USD numbers; percentages are plain percent (3.1 means
// 3.1%). Parsing is tolerant: a missing or malformed number becomes null and
// is shown as "--", never as a fake 0.

/// The strategy behind an agent. `copy` is Shadow, the copy engine.
enum AgentKind {
  trend('trend'),
  reversion('reversion'),
  scout('scout'),
  carry('carry'),
  copy('copy'),
  unknown('unknown');

  const AgentKind(this.apiValue);

  final String apiValue;

  static AgentKind parse(Object? raw) {
    final s = _str(raw)?.toLowerCase();
    for (final k in values) {
      if (k.apiValue == s) return k;
    }
    return AgentKind.unknown;
  }
}

enum AgentMode {
  live('live'),
  practice('practice');

  const AgentMode(this.apiValue);

  final String apiValue;

  /// Anything that is not plainly "practice" is treated as live, so the app
  /// never tells someone real money is pretend.
  static AgentMode parse(Object? raw) => _str(raw)?.toLowerCase() == 'practice'
      ? AgentMode.practice
      : AgentMode.live;
}

enum AgentStatus {
  running,
  paused,
  stopped,
  ended;

  /// An unknown status is shown as paused: no live dot, no claim it trades.
  static AgentStatus parse(Object? raw) => switch (_str(raw)?.toLowerCase()) {
    'running' => AgentStatus.running,
    'stopped' => AgentStatus.stopped,
    'ended' => AgentStatus.ended,
    _ => AgentStatus.paused,
  };
}

enum AgentPauseReason {
  user('user'),
  dailyLoss('daily_loss'),
  noCredits('no_credits'),
  error('error');

  const AgentPauseReason(this.apiValue);

  final String apiValue;

  static AgentPauseReason? parse(Object? raw) {
    final s = _str(raw)?.toLowerCase();
    for (final r in values) {
      if (r.apiValue == s) return r;
    }
    return null;
  }
}

/// How long an agent runs before it closes its trades and ends.
enum AgentRunFor {
  oneDay('1d', '1 day'),
  threeDays('3d', '3 days'),
  oneWeek('7d', '1 week'),
  open('open', 'Until I stop');

  const AgentRunFor(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static AgentRunFor parse(Object? raw) {
    final s = _str(raw)?.toLowerCase();
    for (final r in values) {
      if (r.apiValue == s) return r;
    }
    return AgentRunFor.open;
  }
}

// ── Risk ─────────────────────────────────────────────────────────────────────

/// One step of the risk slider and what it means (docs/AGENTS.md, "Risk
/// slider"). The server holds the same table; the app uses it only to say
/// what a setting implies before it is saved.
class AgentRiskLevel {
  final int level;
  final String word;
  final double leverage;

  /// Collateral per trade, percent of budget.
  final double collateralPct;

  /// The agent pauses new entries for the UTC day at this loss, percent of
  /// budget.
  final double dailyLossPct;

  const AgentRiskLevel._(
    this.level,
    this.word,
    this.leverage,
    this.collateralPct,
    this.dailyLossPct,
  );

  static const all = [
    AgentRiskLevel._(1, 'Lowest', 1, 10, 5),
    AgentRiskLevel._(2, 'Low', 2, 15, 8),
    AgentRiskLevel._(3, 'Medium', 3, 20, 10),
    AgentRiskLevel._(4, 'High', 4, 25, 15),
    AgentRiskLevel._(5, 'Highest', 5, 33, 20),
  ];

  static const int min = 1;
  static const int max = 5;

  static AgentRiskLevel of(int level) => all[level.clamp(min, max) - 1];

  double collateralFor(double budgetUsd) => budgetUsd * collateralPct / 100;

  double dailyLossFor(double budgetUsd) => budgetUsd * dailyLossPct / 100;
}

// ── Roster ───────────────────────────────────────────────────────────────────

enum AgentRecordSource {
  /// Dream's house practice account, which runs every agent all the time.
  practice,

  /// Simulated on past prices.
  backtest,
  unknown;

  static AgentRecordSource parse(Object? raw) =>
      switch (_str(raw)?.toLowerCase()) {
        'practice' => AgentRecordSource.practice,
        'backtest' => AgentRecordSource.backtest,
        _ => AgentRecordSource.unknown,
      };
}

/// An agent's public record, net of fees.
class AgentRecord {
  final AgentRecordSource source;
  final int? days;
  final double? netReturnPct;
  final int? trades;
  final double? winRatePct;
  final double? maxDrawdownPct;

  /// Cumulative return in percent over the record's period, from 0, evenly
  /// spaced (about 60 points). Null when the server sends none.
  final List<double>? curve;

  const AgentRecord({
    required this.source,
    this.days,
    this.netReturnPct,
    this.trades,
    this.winRatePct,
    this.maxDrawdownPct,
    this.curve,
  });

  factory AgentRecord.fromJson(Map<String, dynamic> j) => AgentRecord(
    source: AgentRecordSource.parse(j['source']),
    days: _int(j['days']),
    netReturnPct: _num(j['netReturnPct']),
    trades: _int(j['trades']),
    winRatePct: _num(j['winRatePct']),
    maxDrawdownPct: _num(j['maxDrawdownPct']),
    curve: _curve(j['curve']),
  );

  /// Unreadable points are dropped; an empty list is null.
  static List<double>? _curve(Object? v) {
    if (v is! List) return null;
    final points = v.map(_num).whereType<double>().toList(growable: false);
    return points.isEmpty ? null : points;
  }
}

/// One agent you can hire, from `GET /v1/agents/roster`.
class RosterAgent {
  final AgentKind kind;
  final String name;
  final String tagline;
  final String? description;
  final String? markets;
  final String? holdTime;
  final List<String> howItDecides;

  /// Three short facts for chips, e.g. "Checks once a day",
  /// "Long or short", "Stop on every trade".
  final List<String> traits;

  final AgentRecord? record;

  /// The plain source line for [record], written by the server
  /// (e.g. "Backtest, Feb 2018 to Dec 2026, after fees.").
  final String? recordNote;

  /// False when the agent can only be hired in practice (its record does not
  /// qualify for live money yet). Missing means true.
  final bool liveAllowed;

  /// Why live is blocked, in one plain line; null when [liveAllowed].
  final String? liveBlockedReason;

  const RosterAgent({
    required this.kind,
    required this.name,
    required this.tagline,
    this.description,
    this.markets,
    this.holdTime,
    this.howItDecides = const [],
    this.traits = const [],
    this.record,
    this.recordNote,
    this.liveAllowed = true,
    this.liveBlockedReason,
  });

  bool get isShadow => kind == AgentKind.copy;

  /// True when the agent can only be hired in practice.
  bool get practiceOnly => !liveAllowed;

  factory RosterAgent.fromJson(Map<String, dynamic> j) {
    final kind = AgentKind.parse(j['kind']);
    final record = j['record'];
    return RosterAgent(
      kind: kind,
      name: _str(j['name']) ?? _fallbackName(kind),
      tagline: _str(j['tagline']) ?? '',
      description: _str(j['description']),
      markets: _str(j['markets']),
      holdTime: _str(j['holdTime']),
      howItDecides: _strings(j['howItDecides']),
      traits: _strings(j['traits']),
      record: record is Map
          ? AgentRecord.fromJson(record.cast<String, dynamic>())
          : null,
      recordNote: _str(j['recordNote']),
      liveAllowed: j['liveAllowed'] != false,
      liveBlockedReason: _str(j['liveBlockedReason']),
    );
  }

  /// The roster in the shape the server sends; rows that cannot be used (no
  /// kind the app knows) are dropped.
  static List<RosterAgent> listFromJson(Map<String, dynamic> j) => _list(
    j['agents'],
    RosterAgent.fromJson,
  ).where((a) => a.kind != AgentKind.unknown).toList(growable: false);
}

// ── Agents ───────────────────────────────────────────────────────────────────

class AgentStats {
  final double? pnlUsd;
  final double? pnlTodayUsd;
  final int trades;
  final int wins;
  final int openPositions;

  const AgentStats({
    this.pnlUsd,
    this.pnlTodayUsd,
    this.trades = 0,
    this.wins = 0,
    this.openPositions = 0,
  });

  /// Percent of closed trades that made money; null before the first one.
  double? get winRatePct => trades > 0 ? wins / trades * 100 : null;

  factory AgentStats.fromJson(Map<String, dynamic> j) => AgentStats(
    pnlUsd: _num(j['pnlUsd']),
    pnlTodayUsd: _num(j['pnlTodayUsd']),
    trades: _int(j['trades']) ?? 0,
    wins: _int(j['wins']) ?? 0,
    openPositions: _int(j['openPositions']) ?? 0,
  );
}

/// Where an agent's trade is. `opening` is sent but not filled yet;
/// `failed` never opened. A status the app does not know is kept as
/// [unknown] rather than failing the whole agent.
enum AgentPositionStatus {
  open('open'),
  opening('opening'),
  closed('closed'),
  failed('failed'),
  unknown('unknown');

  const AgentPositionStatus(this.apiValue);

  final String apiValue;

  /// No status (older servers) means open.
  static AgentPositionStatus parse(Object? raw) {
    final s = raw?.toString().trim().toLowerCase();
    if (s == null || s.isEmpty) return AgentPositionStatus.open;
    for (final v in values) {
      if (v.apiValue == s) return v;
    }
    return AgentPositionStatus.unknown;
  }
}

class AgentPosition {
  final String symbol;
  final String side; // 'long' | 'short'
  final double? sizeUsd;
  final double? collateralUsd;
  final double? leverage;
  final double? entryPrice;
  final double? stopPrice;
  final double? takeProfitPrice;
  final double? markPrice;
  final double? pnlUsd;
  final DateTime? openedAt;
  final AgentPositionStatus status;

  const AgentPosition({
    required this.symbol,
    required this.side,
    this.status = AgentPositionStatus.open,
    this.sizeUsd,
    this.collateralUsd,
    this.leverage,
    this.entryPrice,
    this.stopPrice,
    this.takeProfitPrice,
    this.markPrice,
    this.pnlUsd,
    this.openedAt,
  });

  bool get isLong => side == 'long';

  bool get isOpening => status == AgentPositionStatus.opening;

  /// Shown under open trades: open, opening, or a status the app does not
  /// know. Failed and closed trades are not open.
  bool get isShown =>
      status != AgentPositionStatus.failed &&
      status != AgentPositionStatus.closed;

  static AgentPosition? fromJson(Map<String, dynamic> j) {
    final symbol = _str(j['symbol']);
    final side = _side(j['side']);
    if (symbol == null || side == null) return null;
    return AgentPosition(
      symbol: _symbol(symbol),
      side: side,
      sizeUsd: _num(j['sizeUsd']),
      collateralUsd: _num(j['collateralUsd']),
      leverage: _num(j['leverage']),
      entryPrice: _num(j['entryPrice']),
      stopPrice: _num(j['stopPrice']),
      takeProfitPrice: _num(j['takeProfitPrice']),
      markPrice: _num(j['markPrice']),
      pnlUsd: _num(j['pnlUsd']),
      openedAt: _date(j['openedAt']),
      status: AgentPositionStatus.parse(j['status']),
    );
  }
}

/// One of your agents, from `GET /v1/agents` and every action that returns
/// an `Agent`.
class Agent {
  final String id;
  final AgentKind kind;
  final String name;
  final AgentMode mode;
  final AgentStatus status;
  final AgentPauseReason? pausedReason;
  final int risk;
  final double? budgetUsd;
  final AgentRunFor runFor;
  final DateTime? endsAt;
  final bool confirmTrades;
  final DateTime? createdAt;
  final AgentStats stats;
  final List<AgentPosition> positions;
  final AgentEvent? lastEvent;

  const Agent({
    required this.id,
    required this.kind,
    required this.name,
    required this.mode,
    required this.status,
    this.pausedReason,
    this.risk = 3,
    this.budgetUsd,
    this.runFor = AgentRunFor.open,
    this.endsAt,
    this.confirmTrades = false,
    this.createdAt,
    this.stats = const AgentStats(),
    this.positions = const [],
    this.lastEvent,
  });

  /// The trades to show as open (open or still opening).
  List<AgentPosition> get shownPositions =>
      positions.where((p) => p.isShown).toList(growable: false);

  bool get isRunning => status == AgentStatus.running;
  bool get isPaused => status == AgentStatus.paused;

  /// Running or paused: it still holds a budget and can trade again.
  bool get isActive => isRunning || isPaused;
  bool get isPractice => mode == AgentMode.practice;

  static Agent? fromJson(Map<String, dynamic> j) {
    final id = _str(j['id']);
    if (id == null) return null;
    final kind = AgentKind.parse(j['kind']);
    final stats = j['stats'];
    final last = j['lastEvent'];
    return Agent(
      id: id,
      kind: kind,
      name: _str(j['name']) ?? _fallbackName(kind),
      mode: AgentMode.parse(j['mode']),
      status: AgentStatus.parse(j['status']),
      pausedReason: AgentPauseReason.parse(j['pausedReason']),
      risk: (_int(j['risk']) ?? 3).clamp(
        AgentRiskLevel.min,
        AgentRiskLevel.max,
      ),
      budgetUsd: _num(j['budgetUsd']),
      runFor: AgentRunFor.parse(j['runFor']),
      endsAt: _date(j['endsAt']),
      confirmTrades: j['confirmTrades'] == true,
      createdAt: _date(j['createdAt']),
      stats: stats is Map
          ? AgentStats.fromJson(stats.cast<String, dynamic>())
          : const AgentStats(),
      positions: (j['positions'] is List ? j['positions'] as List : const [])
          .whereType<Map>()
          .map((m) => AgentPosition.fromJson(m.cast<String, dynamic>()))
          .whereType<AgentPosition>()
          .toList(growable: false),
      lastEvent: last is Map
          ? AgentEvent.fromJson(last.cast<String, dynamic>())
          : null,
    );
  }

  /// `{ agents: [...] }`; rows without an id are dropped.
  static List<Agent> listFromJson(Map<String, dynamic> j) =>
      (j['agents'] is List ? j['agents'] as List : const [])
          .whereType<Map>()
          .map((m) => Agent.fromJson(m.cast<String, dynamic>()))
          .whereType<Agent>()
          .toList(growable: false);

  Agent copyWith({
    AgentStatus? status,
    AgentPauseReason? pausedReason,
    bool clearPausedReason = false,
    int? risk,
    double? budgetUsd,
    AgentRunFor? runFor,
    bool? confirmTrades,
    AgentStats? stats,
    List<AgentPosition>? positions,
  }) => Agent(
    id: id,
    kind: kind,
    name: name,
    mode: mode,
    status: status ?? this.status,
    pausedReason: clearPausedReason
        ? null
        : (pausedReason ?? this.pausedReason),
    risk: risk ?? this.risk,
    budgetUsd: budgetUsd ?? this.budgetUsd,
    runFor: runFor ?? this.runFor,
    endsAt: endsAt,
    confirmTrades: confirmTrades ?? this.confirmTrades,
    createdAt: createdAt,
    stats: stats ?? this.stats,
    positions: positions ?? this.positions,
    lastEvent: lastEvent,
  );
}

// ── Events ───────────────────────────────────────────────────────────────────

enum AgentEventType {
  started('started'),
  opened('opened'),
  closed('closed'),
  skipped('skipped'),
  proposal('proposal'),
  proposalExpired('proposal_expired'),
  paused('paused'),
  resumed('resumed'),
  stopped('stopped'),
  ended('ended'),
  error('error'),
  dailySummary('daily_summary'),

  /// A type this build does not know yet: its text is still shown.
  other('other');

  const AgentEventType(this.apiValue);

  final String apiValue;

  static AgentEventType parse(Object? raw) {
    final s = _str(raw)?.toLowerCase();
    for (final t in values) {
      if (t.apiValue == s) return t;
    }
    return AgentEventType.other;
  }
}

enum AgentCloseReason {
  takeProfit('take_profit'),
  stop('stop'),
  time('time'),
  user('user'),
  runEnded('run_ended'),
  dailyLoss('daily_loss');

  const AgentCloseReason(this.apiValue);

  final String apiValue;

  static AgentCloseReason? parse(Object? raw) {
    final s = _str(raw)?.toLowerCase();
    for (final r in values) {
      if (r.apiValue == s) return r;
    }
    return null;
  }
}

enum ProposalStatus {
  pending('pending'),
  approved('approved'),
  declined('declined'),
  expired('expired');

  const ProposalStatus(this.apiValue);

  final String apiValue;

  static ProposalStatus? parse(Object? raw) {
    final s = _str(raw)?.toLowerCase();
    for (final p in values) {
      if (p.apiValue == s) return p;
    }
    return null;
  }
}

class AgentEventData {
  final String? symbol;
  final String? side;
  final double? sizeUsd;
  final double? leverage;
  final double? entryPrice;
  final double? exitPrice;
  final double? stopPrice;
  final double? takeProfitPrice;
  final double? pnlUsd;
  final String? txSignature;
  final AgentCloseReason? reason;
  final ProposalStatus? proposalStatus;
  final DateTime? expiresAt;

  const AgentEventData({
    this.symbol,
    this.side,
    this.sizeUsd,
    this.leverage,
    this.entryPrice,
    this.exitPrice,
    this.stopPrice,
    this.takeProfitPrice,
    this.pnlUsd,
    this.txSignature,
    this.reason,
    this.proposalStatus,
    this.expiresAt,
  });

  factory AgentEventData.fromJson(Map<String, dynamic> j) {
    final symbol = _str(j['symbol']);
    return AgentEventData(
      symbol: symbol == null ? null : _symbol(symbol),
      side: _side(j['side']),
      sizeUsd: _num(j['sizeUsd']),
      leverage: _num(j['leverage']),
      entryPrice: _num(j['entryPrice']),
      exitPrice: _num(j['exitPrice']),
      stopPrice: _num(j['stopPrice']),
      takeProfitPrice: _num(j['takeProfitPrice']),
      pnlUsd: _num(j['pnlUsd']),
      txSignature: _str(j['txSignature']),
      reason: AgentCloseReason.parse(j['reason']),
      proposalStatus: ProposalStatus.parse(j['proposalStatus']),
      expiresAt: _date(j['expiresAt']),
    );
  }

  AgentEventData withProposalStatus(ProposalStatus status) => AgentEventData(
    symbol: symbol,
    side: side,
    sizeUsd: sizeUsd,
    leverage: leverage,
    entryPrice: entryPrice,
    exitPrice: exitPrice,
    stopPrice: stopPrice,
    takeProfitPrice: takeProfitPrice,
    pnlUsd: pnlUsd,
    txSignature: txSignature,
    reason: reason,
    proposalStatus: status,
    expiresAt: expiresAt,
  );
}

/// One line in an agent's feed, in the agent's voice.
class AgentEvent {
  final String id;
  final String agentId;
  final DateTime? createdAt;
  final AgentEventType type;
  final String text;
  final AgentEventData data;

  const AgentEvent({
    required this.id,
    required this.agentId,
    required this.type,
    required this.text,
    this.createdAt,
    this.data = const AgentEventData(),
  });

  /// A proposal still waiting for an answer, judged against [now] so an
  /// expiry the server has not posted yet still counts.
  bool isPendingAt(DateTime now) {
    if (type != AgentEventType.proposal) return false;
    if (data.proposalStatus != null &&
        data.proposalStatus != ProposalStatus.pending) {
      return false;
    }
    final expires = data.expiresAt;
    return expires == null || expires.isAfter(now.toUtc());
  }

  static AgentEvent? fromJson(Map<String, dynamic> j) {
    final id = _str(j['id']);
    if (id == null) return null;
    final data = j['data'];
    return AgentEvent(
      id: id,
      agentId: _str(j['agentId']) ?? '',
      createdAt: _date(j['createdAt']),
      type: AgentEventType.parse(j['type']),
      text: _str(j['text']) ?? '',
      data: data is Map
          ? AgentEventData.fromJson(data.cast<String, dynamic>())
          : const AgentEventData(),
    );
  }

  /// `{ events: [...] }`, newest first as the server sends them.
  static List<AgentEvent> listFromJson(Map<String, dynamic> j) =>
      (j['events'] is List ? j['events'] as List : const [])
          .whereType<Map>()
          .map((m) => AgentEvent.fromJson(m.cast<String, dynamic>()))
          .whereType<AgentEvent>()
          .toList(growable: false);

  AgentEvent copyWith({AgentEventData? data}) => AgentEvent(
    id: id,
    agentId: agentId,
    createdAt: createdAt,
    type: type,
    text: text,
    data: data ?? this.data,
  );
}

// ── Requests ─────────────────────────────────────────────────────────────────

/// `POST /v1/agents`.
class HireRequest {
  final AgentKind kind;
  final AgentMode mode;
  final double budgetUsd;
  final int risk;
  final AgentRunFor runFor;
  final bool confirmTrades;

  const HireRequest({
    required this.kind,
    required this.mode,
    required this.budgetUsd,
    required this.risk,
    required this.runFor,
    required this.confirmTrades,
  });

  Map<String, dynamic> toJson() => {
    'kind': kind.apiValue,
    'mode': mode.apiValue,
    'budgetUsd': budgetUsd,
    'risk': risk,
    'runFor': runFor.apiValue,
    'confirmTrades': confirmTrades,
  };
}

/// `PATCH /v1/agents/:id`; only the fields that changed are sent.
class AgentUpdate {
  final double? budgetUsd;
  final int? risk;
  final bool? confirmTrades;
  final AgentRunFor? runFor;

  const AgentUpdate({
    this.budgetUsd,
    this.risk,
    this.confirmTrades,
    this.runFor,
  });

  bool get isEmpty =>
      budgetUsd == null &&
      risk == null &&
      confirmTrades == null &&
      runFor == null;

  Map<String, dynamic> toJson() => {
    'budgetUsd': ?budgetUsd,
    'risk': ?risk,
    'confirmTrades': ?confirmTrades,
    if (runFor != null) 'runFor': runFor!.apiValue,
  };
}

/// The smallest budget the server accepts.
const double kAgentMinBudgetUsd = 10;

/// The largest budget the server accepts.
const double kAgentMaxBudgetUsd = 10000;

/// Why [budgetUsd] cannot be used, or null when it can (or nothing is typed).
String? agentBudgetProblem(double? budgetUsd) {
  if (budgetUsd == null) return null;
  if (budgetUsd < kAgentMinBudgetUsd) return 'Minimum \$10.';
  if (budgetUsd > kAgentMaxBudgetUsd) return 'Maximum \$10,000.';
  return null;
}

bool agentBudgetOk(double? budgetUsd) =>
    budgetUsd != null && agentBudgetProblem(budgetUsd) == null;

/// The most agents that can be running or paused at once.
const int kMaxActiveAgents = 5;

// ── Parsing helpers ──────────────────────────────────────────────────────────

String _fallbackName(AgentKind kind) => switch (kind) {
  AgentKind.trend => 'Rider',
  AgentKind.reversion => 'Snap',
  AgentKind.scout => 'Scout',
  AgentKind.carry => 'Carry',
  AgentKind.copy => 'Shadow',
  AgentKind.unknown => 'Agent',
};

String _symbol(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'-PERP$'), '');

String? _side(Object? raw) => switch (_str(raw)?.toLowerCase()) {
  'long' || 'buy' => 'long',
  'short' || 'sell' => 'short',
  _ => null,
};

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

double? _num(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : null;
  if (v is String) {
    final parsed = double.tryParse(v.trim());
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

int? _int(Object? v) => _num(v)?.round();

DateTime? _date(Object? v) {
  final s = _str(v);
  return s == null ? null : DateTime.tryParse(s)?.toUtc();
}

List<String> _strings(Object? v) => (v is List ? v : const [])
    .map(_str)
    .whereType<String>()
    .toList(growable: false);

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) parse) =>
    (v is List ? v : const [])
        .whereType<Map>()
        .map((m) => parse(m.cast<String, dynamic>()))
        .toList(growable: false);
