import '../../intelligence/utils/smart_copy_format.dart';
import '../models/agent_models.dart';

/// Words for agents. Numbers go through the Smart Copy formatters
/// (smart_copy_format.dart) so every surface reads the same.

/// "Running", "Paused", "Stopped", "Ended".
String agentStatusWord(Agent a) => switch (a.status) {
  AgentStatus.running => 'Running',
  AgentStatus.paused => 'Paused',
  AgentStatus.stopped => 'Stopped',
  AgentStatus.ended => 'Ended',
};

/// Why an agent is paused, in a few words; null when it is not paused or
/// the user paused it.
String? agentPauseWords(Agent a) {
  if (!a.isPaused) return null;
  return switch (a.pausedReason) {
    AgentPauseReason.dailyLoss => 'daily limit',
    AgentPauseReason.noCredits => 'no credits',
    AgentPauseReason.error => 'needs a look',
    AgentPauseReason.user || null => null,
  };
}

/// The one line under an agent's orb: "Running · +$4.20 today",
/// "Practice · -$1.10 today", "Paused · daily limit", "Ended".
String agentStatusLine(Agent a) {
  if (a.isRunning) {
    final lead = a.isPractice ? 'Practice' : 'Running';
    final today = a.stats.pnlTodayUsd;
    if (today == null || today.abs() < 0.005) return lead;
    return '$lead · ${scPnl(today)} today';
  }
  if (a.isPaused) {
    final why = agentPauseWords(a);
    return why == null ? 'Paused' : 'Paused · $why';
  }
  return agentStatusWord(a);
}

/// What the pause means, for the agent page.
String? agentPauseExplainer(Agent a) {
  if (!a.isPaused) return null;
  return switch (a.pausedReason) {
    AgentPauseReason.dailyLoss =>
      'Hit its daily loss limit. It starts again at 00:00 UTC.',
    AgentPauseReason.noCredits =>
      'Out of credits. Add credits to let it trade again.',
    AgentPauseReason.error =>
      'Something went wrong. It stopped opening trades.',
    AgentPauseReason.user || null => 'Paused by you.',
  };
}

/// "+3.1% · 30 days · practice", "+1,609.5% · 8.8 years · simulated": the
/// same words as under the record card's number. Always says where the
/// number comes from.
String agentRecordLine(AgentRecord? r) {
  if (r == null || r.netReturnPct == null) return 'New · no record yet';
  return '${agentRecordMove(r.netReturnPct)} · ${agentRecordPeriodLine(r)}';
}

/// A record's return, signed, with thousands grouped: "+1,609.5%", "-1.2%".
String agentRecordMove(double? pct) {
  final move = scMove(pct);
  final m = RegExp(r'^([+-]?)(\d+)(\.\d+)?%$').firstMatch(move);
  if (m == null || m.group(2)!.length < 4) return move;
  final digits = m.group(2)!;
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  return '${m.group(1)}$grouped${m.group(3) ?? ''}%';
}

/// Under the record's return: "8.8 years · simulated", "30 days · practice".
String agentRecordPeriodLine(AgentRecord r) {
  final source = switch (r.source) {
    AgentRecordSource.backtest => 'simulated',
    AgentRecordSource.practice => 'practice',
    AgentRecordSource.unknown => 'unverified',
  };
  final days = r.days;
  if (days == null || days <= 0) return source;
  return '${agentRecordPeriod(days)} · $source';
}

/// "30 days", "1 day"; two years or more in years: "8.8 years", "3 years".
String agentRecordPeriod(int days) {
  if (days < 730) return days == 1 ? '1 day' : '$days days';
  final years = (days / 365.25 * 10).floor() / 10;
  final text = years == years.roundToDouble()
      ? years.toStringAsFixed(0)
      : years.toStringAsFixed(1);
  return '$text years';
}

String _days(int d) => d == 1 ? '1 day' : '$d days';

/// "Expires in 8 min", "Expires in under a minute", "Expired".
String proposalExpiryWords(DateTime? expiresAt, {DateTime? now}) {
  if (expiresAt == null) return 'Waiting for you';
  final left = expiresAt.toUtc().difference((now ?? DateTime.now()).toUtc());
  if (left.inSeconds <= 0) return 'Expired';
  if (left.inSeconds < 60) return 'Expires in under a minute';
  final mins = (left.inSeconds / 60).ceil();
  return 'Expires in $mins min';
}

/// "Today", "Yesterday", "Mon 8 Dec", or "8 Dec 2025" for another year.
String agentDayLabel(DateTime at, {DateTime? now}) {
  final local = at.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(n.year, n.month, n.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final m = months[local.month - 1];
  if (local.year != n.year) return '${local.day} $m ${local.year}';
  if (diff > 0 && diff < 7) {
    return '${weekdays[local.weekday - 1]} ${local.day} $m';
  }
  return '${local.day} $m';
}

/// Local clock time: "3:45 pm".
String agentClock(DateTime at) {
  final l = at.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final m = l.minute.toString().padLeft(2, '0');
  return '$h:$m ${l.hour < 12 ? 'am' : 'pm'}';
}

/// The compact chip under a trade message, or null for other events.
/// "Opened · SOL Long · $40 · 3×", "Closed · +$3.20".
String? agentTradeChip(AgentEvent e) {
  final d = e.data;
  switch (e.type) {
    case AgentEventType.opened:
    case AgentEventType.proposal:
      final parts = <String>[
        e.type == AgentEventType.opened ? 'Opened' : 'Proposed',
        if (d.symbol != null)
          '${d.symbol}${d.side == null ? '' : ' ${_side(d.side!)}'}',
        if (d.sizeUsd != null) scUsd(d.sizeUsd),
        if (d.leverage != null) scLeverage(d.leverage),
      ];
      return parts.length > 1 ? parts.join(' · ') : null;
    case AgentEventType.closed:
      final parts = <String>[
        'Closed',
        if (d.symbol != null && d.pnlUsd == null) d.symbol!,
        if (d.pnlUsd != null) scPnl(d.pnlUsd),
      ];
      return parts.join(' · ');
    default:
      return null;
  }
}

/// Why a trade closed, in words. The server sends `time` for every rule
/// exit that is not a stop or target: a time limit, Rider's trend changing,
/// Carry's funding cooling. The message above the chip says which.
String? agentCloseReasonWords(AgentCloseReason? r) => switch (r) {
  AgentCloseReason.takeProfit => 'Target hit',
  AgentCloseReason.stop => 'Stop hit',
  AgentCloseReason.time => 'Planned exit',
  AgentCloseReason.user => 'Closed by you',
  AgentCloseReason.runEnded => 'Run ended',
  AgentCloseReason.dailyLoss => 'Daily limit',
  null => null,
};

String _side(String side) => side == 'short' ? 'Short' : 'Long';

String agentSideWord(String side) => _side(side);

/// "Ends in 2 days", "Ends in 5 h", "Runs until you stop it"; for one
/// that has finished, when it started.
String agentRunWords(Agent a, {DateTime? now}) {
  if (!a.isActive) {
    final started = a.createdAt;
    if (started == null) return agentStatusWord(a);
    final day = agentDayLabel(started, now: now);
    return 'Started ${day == 'Today' || day == 'Yesterday' ? day.toLowerCase() : day}';
  }
  final ends = a.endsAt;
  if (ends == null) return 'Runs until you stop it';
  final left = ends.toUtc().difference((now ?? DateTime.now()).toUtc());
  if (left.inMinutes <= 0) return 'Ending now';
  if (left.inHours < 1) return 'Ends in ${left.inMinutes} min';
  if (left.inHours < 24) return 'Ends in ${left.inHours} h';
  final days = (left.inHours / 24).round();
  return 'Ends in ${_days(days)}';
}
