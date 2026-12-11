import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dream/core/services/logger_service.dart';
import 'package:dream/features/agents/data/agent_fixtures.dart';
import 'package:dream/features/agents/models/agent_models.dart';
import 'package:dream/features/agents/models/agent_push_link.dart';
import 'package:dream/features/agents/providers/agents_providers.dart';
import 'package:dream/features/agents/services/agents_service.dart';
import 'package:dream/features/agents/utils/agent_format.dart';

/// Shapes copied from the contract in docs/AGENTS.md.
const _agentJson = {
  'id': 'ag_1',
  'kind': 'trend',
  'name': 'Rider',
  'mode': 'live',
  'status': 'paused',
  'pausedReason': 'daily_loss',
  'risk': 3,
  'budgetUsd': 200,
  'runFor': '7d',
  'endsAt': '2026-12-18T12:00:00Z',
  'confirmTrades': true,
  'createdAt': '2026-12-11T12:00:00Z',
  'stats': {
    'pnlUsd': 12.4,
    'pnlTodayUsd': -3.1,
    'trades': 8,
    'wins': 5,
    'openPositions': 1,
  },
  'positions': [
    {
      'symbol': 'SOL-PERP',
      'side': 'long',
      'sizeUsd': 120,
      'collateralUsd': 40,
      'leverage': 3,
      'entryPrice': 184.2,
      'stopPrice': 178.6,
      'takeProfitPrice': 192.6,
      'markPrice': 185.1,
      'pnlUsd': 0.58,
      'openedAt': '2026-12-11T10:00:00Z',
    },
  ],
  'lastEvent': {
    'id': 'ev_9',
    'agentId': 'ag_1',
    'createdAt': '2026-12-11T11:00:00Z',
    'type': 'paused',
    'text': 'Down \$20 today. I stopped for the day.',
    'data': {'reason': 'daily_loss'},
  },
};

void main() {
  group('Agent.fromJson', () {
    test('reads every contract field', () {
      final a = Agent.fromJson(_agentJson)!;
      expect(a.id, 'ag_1');
      expect(a.kind, AgentKind.trend);
      expect(a.mode, AgentMode.live);
      expect(a.status, AgentStatus.paused);
      expect(a.pausedReason, AgentPauseReason.dailyLoss);
      expect(a.risk, 3);
      expect(a.budgetUsd, 200);
      expect(a.runFor, AgentRunFor.oneWeek);
      expect(a.endsAt, DateTime.utc(2026, 12, 18, 12));
      expect(a.confirmTrades, isTrue);
      expect(a.stats.pnlUsd, 12.4);
      expect(a.stats.pnlTodayUsd, -3.1);
      expect(a.stats.trades, 8);
      expect(a.stats.winRatePct, closeTo(62.5, 0.001));
      expect(a.positions, hasLength(1));
      final p = a.positions.single;
      expect(p.symbol, 'SOL');
      expect(p.side, 'long');
      expect(p.leverage, 3);
      expect(p.stopPrice, 178.6);
      expect(p.takeProfitPrice, 192.6);
      expect(a.lastEvent?.type, AgentEventType.paused);
      expect(a.isPaused, isTrue);
      expect(a.isActive, isTrue);
      expect(a.isPractice, isFalse);
    });

    test('survives nulls and missing fields', () {
      final a = Agent.fromJson({
        'id': 'ag_2',
        'kind': 'reversion',
        'name': null,
        'mode': 'practice',
        'status': 'running',
        'pausedReason': null,
        'risk': null,
        'budgetUsd': null,
        'runFor': 'open',
        'endsAt': null,
        'confirmTrades': null,
        'stats': null,
        'positions': null,
        'lastEvent': null,
      })!;
      expect(a.name, isNotEmpty);
      expect(a.mode, AgentMode.practice);
      expect(a.pausedReason, isNull);
      expect(a.risk, inInclusiveRange(1, 5));
      expect(a.budgetUsd, isNull);
      expect(a.runFor, AgentRunFor.open);
      expect(a.endsAt, isNull);
      expect(a.confirmTrades, isFalse);
      expect(a.stats.trades, 0);
      expect(a.stats.winRatePct, isNull);
      expect(a.positions, isEmpty);
      expect(a.lastEvent, isNull);
    });

    test('drops agents without an id and clamps risk', () {
      expect(Agent.fromJson({'kind': 'trend'}), isNull);
      expect(Agent.fromJson({'id': 'x', 'risk': 9})!.risk, 5);
      expect(Agent.fromJson({'id': 'x', 'risk': -2})!.risk, 1);
      final list = Agent.listFromJson({
        'agents': [
          _agentJson,
          {'name': 'no id'},
          'junk',
        ],
      });
      expect(list.map((a) => a.id), ['ag_1']);
    });

    test('unknown status and kind fall back safely', () {
      final a = Agent.fromJson({
        'id': 'x',
        'kind': 'moon',
        'status': 'sleeping',
      })!;
      expect(a.kind, AgentKind.unknown);
      expect(a.status, AgentStatus.paused);
    });
  });

  group('roster', () {
    test('reads records and keeps their source', () {
      final roster = RosterAgent.listFromJson({
        'agents': [
          {
            'kind': 'trend',
            'name': 'Rider',
            'tagline': 'Rides strong trends',
            'description': null,
            'markets': 'BTC, ETH, SOL',
            'holdTime': 'Hours to days',
            'howItDecides': ['One', 'Two', null, '  '],
            'record': {
              'source': 'practice',
              'days': 30,
              'netReturnPct': 3.1,
              'trades': 22,
              'winRatePct': 41,
              'maxDrawdownPct': 9.2,
            },
          },
          {
            'kind': 'reversion',
            'name': 'Snap',
            'tagline': 'Buys sharp dips',
            'howItDecides': null,
            'record': {'source': 'backtest', 'days': 90, 'netReturnPct': -1.2},
          },
          {
            'kind': 'copy',
            'name': 'Shadow',
            'tagline': 'Copies',
            'record': null,
          },
          {'kind': 'future_kind', 'name': 'New'},
        ],
      });
      expect(roster.map((r) => r.name), ['Rider', 'Snap', 'Shadow']);
      expect(roster[0].howItDecides, ['One', 'Two']);
      expect(roster[0].record!.source, AgentRecordSource.practice);
      expect(roster[1].howItDecides, isEmpty);
      expect(roster[1].record!.source, AgentRecordSource.backtest);
      expect(roster[2].isShadow, isTrue);
      expect(roster[2].record, isNull);

      // Before Revision 1 the fields are absent: live allowed, no notes.
      for (final r in roster) {
        expect(r.liveAllowed, isTrue);
        expect(r.practiceOnly, isFalse);
        expect(r.liveBlockedReason, isNull);
        expect(r.recordNote, isNull);
      }

      expect(agentRecordLine(roster[0].record), '+3.1% · 30 days · practice');
      expect(agentRecordLine(roster[1].record), '-1.2% · 90 days · simulated');
      expect(agentRecordLine(null), 'New · no record yet');
    });
  });

  group('roster, Revision 1', () {
    test('reads recordNote, liveAllowed and liveBlockedReason', () {
      final roster = RosterAgent.listFromJson({
        'agents': [
          {
            'kind': 'trend',
            'name': 'Rider',
            'tagline': 'Rides trends',
            'record': {
              'source': 'backtest',
              'days': 3230,
              'netReturnPct': 12.5,
            },
            'recordNote': 'Backtest, Feb 2018 to Dec 2026, net of fees.',
            'liveAllowed': true,
            'liveBlockedReason': null,
          },
          {
            'kind': 'scout',
            'name': 'Scout',
            'tagline': 'Heating up',
            'record': null,
            'recordNote': '  ',
            'liveAllowed': false,
            'liveBlockedReason':
                'Practice only until its record is positive after fees.',
          },
          {
            'kind': 'carry',
            'name': 'Carry',
            'tagline': 'Funding',
            // Blocked without a reason, and a value that isn't a bool.
            'liveAllowed': false,
          },
          {'kind': 'copy', 'name': 'Shadow', 'liveAllowed': 'yes'},
        ],
      });
      final [rider, scout, carry, shadow] = roster;
      expect(rider.recordNote, 'Backtest, Feb 2018 to Dec 2026, net of fees.');
      expect(rider.liveAllowed, isTrue);
      expect(rider.liveBlockedReason, isNull);
      expect(agentRecordLine(rider.record), '+12.5% · 8.8 years · simulated');

      expect(scout.recordNote, isNull);
      expect(scout.liveAllowed, isFalse);
      expect(scout.practiceOnly, isTrue);
      expect(
        scout.liveBlockedReason,
        'Practice only until its record is positive after fees.',
      );

      expect(carry.practiceOnly, isTrue);
      expect(carry.liveBlockedReason, isNull);
      // Only an explicit false blocks live.
      expect(shadow.liveAllowed, isTrue);
    });

    test('a removed or unknown kind does not break the roster', () {
      final roster = RosterAgent.listFromJson({
        'agents': [
          {'kind': 'reversion', 'name': 'Snap', 'liveAllowed': false},
          {'kind': 'retired_kind', 'name': 'Gone'},
          {'kind': 'trend', 'name': 'Rider'},
        ],
      });
      expect(roster.map((r) => r.name), ['Snap', 'Rider']);
      expect(RosterAgent.listFromJson(sampleRosterJson()).map((r) => r.kind), [
        AgentKind.trend,
        AgentKind.scout,
        AgentKind.carry,
        AgentKind.copy,
      ]);
    });

    test('reads traits and the record curve', () {
      final [withAll, without, junk] = RosterAgent.listFromJson({
        'agents': [
          {
            'kind': 'trend',
            'name': 'Rider',
            'traits': ['Checks once a day', null, ' ', 'Long or short'],
            'record': {
              'source': 'backtest',
              'days': 3235,
              'netReturnPct': 1609.5,
              'curve': [0, 18.1, '41.5', 1609.5],
            },
          },
          {
            'kind': 'scout',
            'name': 'Scout',
            'record': {'source': 'practice', 'netReturnPct': 2.4},
          },
          {
            'kind': 'carry',
            'name': 'Carry',
            'traits': 'not a list',
            'record': {
              'source': 'practice',
              'netReturnPct': 1,
              'curve': ['x', null],
            },
          },
        ],
      });
      expect(withAll.traits, ['Checks once a day', 'Long or short']);
      expect(withAll.record!.curve, [0, 18.1, 41.5, 1609.5]);
      expect(without.traits, isEmpty);
      expect(without.record!.curve, isNull);
      expect(junk.traits, isEmpty);
      expect(junk.record!.curve, isNull);

      // The sample roster carries both, and Rider's real result.
      final rider = RosterAgent.listFromJson(sampleRosterJson()).first;
      expect(rider.traits, hasLength(3));
      expect(rider.record!.curve, hasLength(60));
      expect(rider.record!.curve!.first, 0);
      expect(rider.record!.curve!.last, 1609.5);
      expect(rider.record!.netReturnPct, 1609.5);
      expect(rider.record!.days, 3235);
      expect(rider.record!.trades, 611);
      expect(rider.record!.maxDrawdownPct, 33.8);
    });

    test('big returns group their thousands', () {
      expect(agentRecordMove(1609.5), '+1,609.5%');
      expect(agentRecordMove(-1.2), '-1.2%');
      expect(agentRecordMove(12345.6), '+12,345.6%');
      expect(agentRecordMove(999.9), '+999.9%');
      expect(
        agentRecordPeriodLine(
          const AgentRecord(source: AgentRecordSource.backtest, days: 3235),
        ),
        '8.8 years · simulated',
      );
      expect(
        agentRecordPeriodLine(
          const AgentRecord(source: AgentRecordSource.practice, days: 30),
        ),
        '30 days · practice',
      );
    });

    test('record periods read in days, then years', () {
      expect(agentRecordPeriod(1), '1 day');
      expect(agentRecordPeriod(30), '30 days');
      expect(agentRecordPeriod(729), '729 days');
      expect(agentRecordPeriod(731), '2 years');
      expect(agentRecordPeriod(3230), '8.8 years');
    });
  });

  group('events', () {
    test('reads proposals, closes and unknown types', () {
      final events = AgentEvent.listFromJson({
        'events': [
          {
            'id': 'e3',
            'agentId': 'ag_1',
            'createdAt': '2026-12-11T12:00:00Z',
            'type': 'proposal',
            'text': 'Go long?',
            'data': {
              'symbol': 'BTC',
              'side': 'long',
              'sizeUsd': 15,
              'leverage': 2,
              'proposalStatus': 'pending',
              'expiresAt': '2026-12-11T12:10:00Z',
            },
          },
          {
            'id': 'e2',
            'agentId': 'ag_1',
            'createdAt': '2026-12-11T11:00:00Z',
            'type': 'closed',
            'text': 'Closed.',
            'data': {
              'symbol': 'ETH',
              'pnlUsd': 3.2,
              'reason': 'take_profit',
              'txSignature': 'abc',
            },
          },
          {
            'id': 'e1',
            'agentId': 'ag_1',
            'createdAt': null,
            'type': 'something_new',
            'text': null,
            'data': null,
          },
          {'type': 'opened'},
        ],
      });
      expect(events.map((e) => e.id), ['e3', 'e2', 'e1']);
      final proposal = events[0];
      expect(proposal.type, AgentEventType.proposal);
      expect(proposal.data.proposalStatus, ProposalStatus.pending);
      expect(proposal.isPendingAt(DateTime.utc(2026, 12, 11, 12, 5)), isTrue);
      expect(proposal.isPendingAt(DateTime.utc(2026, 12, 11, 12, 11)), isFalse);
      expect(agentTradeChip(proposal), 'Proposed · BTC Long · \$15.00 · 2×');

      final closed = events[1];
      expect(closed.data.reason, AgentCloseReason.takeProfit);
      expect(agentTradeChip(closed), 'Closed · +\$3.20');
      expect(agentCloseReasonWords(closed.data.reason), 'Target hit');

      final unknown = events[2];
      expect(unknown.type, AgentEventType.other);
      expect(unknown.text, '');
      expect(unknown.createdAt, isNull);
      expect(agentTradeChip(unknown), isNull);
    });

    test('a pending proposal past its expiry is not pending', () {
      final e = AgentEvent.fromJson({
        'id': 'e',
        'type': 'proposal',
        'data': {
          'proposalStatus': 'pending',
          'expiresAt': '2026-12-11T12:00:00Z',
        },
      })!;
      expect(e.isPendingAt(DateTime.utc(2026, 12, 11, 12, 1)), isFalse);
      expect(
        proposalExpiryWords(
          DateTime.utc(2026, 12, 11, 12, 10),
          now: DateTime.utc(2026, 12, 11, 12, 1, 30),
        ),
        'Expires in 9 min',
      );
      expect(
        proposalExpiryWords(
          DateTime.utc(2026, 12, 11, 12, 10),
          now: DateTime.utc(2026, 12, 11, 12, 9, 30),
        ),
        'Expires in under a minute',
      );
    });
  });

  group('requests', () {
    test('hire sends the contract body', () {
      final body = const HireRequest(
        kind: AgentKind.scout,
        mode: AgentMode.practice,
        budgetUsd: 50,
        risk: 2,
        runFor: AgentRunFor.open,
        confirmTrades: true,
      ).toJson();
      expect(body, {
        'kind': 'scout',
        'mode': 'practice',
        'budgetUsd': 50.0,
        'risk': 2,
        'runFor': 'open',
        'confirmTrades': true,
      });
    });

    test('an update sends only what changed', () {
      expect(const AgentUpdate(risk: 4).toJson(), {'risk': 4});
      expect(const AgentUpdate().isEmpty, isTrue);
      expect(
        const AgentUpdate(runFor: AgentRunFor.oneDay, budgetUsd: 30).toJson(),
        {'budgetUsd': 30.0, 'runFor': '1d'},
      );
    });

    test('risk levels match the table', () {
      final low = AgentRiskLevel.of(1);
      final high = AgentRiskLevel.of(5);
      expect(low.leverage, 1);
      expect(high.leverage, 5);
      expect(AgentRiskLevel.of(3).collateralFor(100), closeTo(20, 0.001));
      expect(AgentRiskLevel.of(2).dailyLossFor(50), closeTo(4, 0.001));
      expect(AgentRiskLevel.of(9).level, 5);
    });
  });

  group('status words', () {
    test('one line under the orb', () {
      final running = Agent.fromJson({
        'id': 'a',
        'status': 'running',
        'mode': 'live',
        'stats': {'pnlTodayUsd': 4.2},
      })!;
      expect(agentStatusLine(running), 'Running · +\$4.20 today');
      expect(
        agentStatusLine(running.copyWith(status: AgentStatus.ended)),
        'Ended',
      );
      final paused = Agent.fromJson(_agentJson)!;
      expect(agentStatusLine(paused), 'Paused · daily limit');
      final practice = Agent.fromJson({
        'id': 'b',
        'status': 'running',
        'mode': 'practice',
      })!;
      expect(agentStatusLine(practice), 'Practice');
    });
  });

  group('push link', () {
    test('reads agent pushes and round-trips the local payload', () {
      final link = AgentPushLink.fromData({
        'route': 'agent',
        'agentId': 'ag_1',
        'eventId': 'ev_2',
      })!;
      expect(link.agentId, 'ag_1');
      expect(link.eventId, 'ev_2');
      final back = AgentPushLink.fromPayload(link.toPayload())!;
      expect(back.agentId, 'ag_1');
      expect(back.eventId, 'ev_2');
      expect(
        AgentPushLink.fromData({'route': 'agent', 'agent_id': 'x'})?.agentId,
        'x',
      );
    });

    test('ignores other pushes and unsafe ids', () {
      expect(AgentPushLink.fromData({'symbol': 'SOL'}), isNull);
      expect(AgentPushLink.fromData({'route': 'agent'}), isNull);
      expect(
        AgentPushLink.fromData({'route': 'agent', 'agentId': '../x'}),
        isNull,
      );
      expect(AgentPushLink.fromPayload('SOL-PERP'), isNull);
      expect(AgentPushLink.fromPayload(null), isNull);
    });
  });

  group('HttpAgentsSource errors', () {
    Future<AgentsApiException> failWith(
      int status,
      Object? body, {
      String method = 'POST',
    }) async {
      final dio = Dio(BaseOptions(baseUrl: 'http://agents.test'))
        ..httpClientAdapter = _Reply(status, body);
      final source = HttpAgentsSource(
        logger: LoggerService(),
        authHeaders: () async => {'x-test': '1'},
        dio: dio,
      );
      try {
        await source.hire(
          const HireRequest(
            kind: AgentKind.trend,
            mode: AgentMode.live,
            budgetUsd: 50,
            risk: 3,
            runFor: AgentRunFor.threeDays,
            confirmTrades: false,
          ),
        );
      } on AgentsApiException catch (e) {
        return e;
      }
      fail('expected an error');
    }

    test('named codes win over the status', () async {
      expect(
        (await failWith(409, {
          'error': 'needs_delegation',
          'message': 'x',
        })).code,
        AgentErrorCode.needsDelegation,
      );
      expect(
        (await failWith(402, {'error': 'no_credits'})).code,
        AgentErrorCode.noCredits,
      );
      expect(
        (await failWith(400, {'error': 'budget_too_small'})).code,
        AgentErrorCode.budgetTooSmall,
      );
      expect(
        (await failWith(409, {'error': 'too_many_agents'})).code,
        AgentErrorCode.tooManyAgents,
      );
    });

    test('practice_only keeps the server\'s reason', () async {
      final e = await failWith(409, {
        'error': 'practice_only',
        'message': 'Practice only until its record is positive after fees.',
      });
      expect(e.code, AgentErrorCode.practiceOnly);
      expect(
        e.message,
        'Practice only until its record is positive after fees.',
      );
      expect(hireNextStepFor(e.code), HireNextStep.practiceOnly);

      final bare = await failWith(409, {'error': 'practice_only'});
      expect(bare.code, AgentErrorCode.practiceOnly);
      expect(
        bare.message,
        AgentsApiException.defaultMessage(AgentErrorCode.practiceOnly),
      );
    });

    test('bare statuses map to codes', () async {
      expect((await failWith(404, null)).code, AgentErrorCode.notFound);
      expect((await failWith(401, null)).code, AgentErrorCode.unauthorized);
      expect((await failWith(503, 'oops')).code, AgentErrorCode.server);
    });

    test('a good answer parses', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://agents.test'))
        ..httpClientAdapter = _Reply(200, _agentJson);
      final source = HttpAgentsSource(
        logger: LoggerService(),
        authHeaders: () async => const {},
        dio: dio,
      );
      final a = await source.pause('ag_1');
      expect(a.id, 'ag_1');
    });
  });
}

/// Answers every request with [status] and [body].
class _Reply implements HttpClientAdapter {
  _Reply(this.status, this.body);

  final int status;
  final Object? body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final text = body == null
        ? ''
        : body is String
        ? body as String
        : jsonEncode(body);
    return ResponseBody.fromString(
      text,
      status,
      headers: {
        Headers.contentTypeHeader: [
          body is Map ? Headers.jsonContentType : 'text/plain',
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
