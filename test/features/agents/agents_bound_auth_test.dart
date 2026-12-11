import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dream/core/services/logger_service.dart';
import 'package:dream/core/services/wallet/wallet_auth.dart';
import 'package:dream/features/agents/models/agent_models.dart';
import 'package:dream/features/agents/providers/agents_providers.dart';
import 'package:dream/features/agents/services/agents_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agents_harness.dart';

Map<String, dynamic> _agent(String id, String mode, {List<Map>? positions}) => {
  'id': id,
  'kind': 'trend',
  'mode': mode,
  'status': 'running',
  'risk': 3,
  'budgetUsd': 100,
  'positions': ?positions,
};

Map<String, dynamic> _event(String id) => {
  'id': id,
  'agentId': 'ag_live',
  'type': 'proposal',
  'at': '2026-12-11T12:00:00Z',
};

const _hire = HireRequest(
  kind: AgentKind.trend,
  mode: AgentMode.live,
  budgetUsd: 50,
  risk: 3,
  runFor: AgentRunFor.threeDays,
  confirmTrades: false,
);

/// Which signature each request carried.
class _Auth {
  final log = <String>[];

  Future<Map<String, String>> legacy() async {
    log.add('legacy');
    return {'x-auth': 'legacy'};
  }

  /// The body bytes each v1 signature covered.
  final signedBodies = <List<int>?>[];

  Future<Map<String, String>> bound(
    String method,
    String path,
    List<int>? body,
  ) async {
    log.add('v1 $method $path');
    signedBodies.add(body);
    // A new value each time, like a real single-use signature.
    return {
      'x-auth': 'v1',
      kWalletAuthHeaderScheme: kWalletAuthV1,
      kWalletAuthHeaderSignature: 'sig${signedBodies.length}',
    };
  }
}

void main() {
  late _Auth auth;
  late _Server server;
  late HttpAgentsSource source;

  setUp(() {
    auth = _Auth();
    server = _Server((o) {
      final path = o.path;
      if (o.method == 'GET' && path == '/v1/agents') {
        return (
          200,
          {
            'agents': [
              _agent('ag_live', 'live'),
              _agent('ag_practice', 'practice'),
            ],
          },
        );
      }
      if (path.contains('/proposals/')) return (200, _event('ev_1'));
      if (path.startsWith('/v1/agents/ag_practice')) {
        return (200, _agent('ag_practice', 'practice'));
      }
      return (200, _agent('ag_live', 'live'));
    });
    source = HttpAgentsSource(
      logger: LoggerService(),
      authHeaders: auth.legacy,
      boundAuthHeaders: auth.bound,
      dio: Dio(BaseOptions(baseUrl: 'https://dream.test'))
        ..httpClientAdapter = server,
    );
  });

  test('hiring a live agent is signed with v1 over POST /v1/agents', () async {
    await source.hire(_hire);
    expect(auth.log, ['v1 POST /v1/agents']);
    expect(server.requests.single.headers['x-auth'], 'v1');
  });

  test('v1 covers the exact body bytes sent', () async {
    await source.hire(_hire);
    final sentBody = server.bodies.single;
    expect(auth.signedBodies.single, sentBody);
    expect(jsonDecode(utf8.decode(sentBody)), _hire.toJson());
    expect(
      server.requests.single.contentType,
      startsWith(Headers.jsonContentType),
    );
  });

  test('a v1 retry signs anew over the same bytes', () async {
    server.reply = (o) => o.headers[kWalletAuthHeaderSignature] == 'sig2'
        ? (200, _agent('ag_live', 'live'))
        : (401, {'error': 'fresh_signature_required'});
    await source.hire(_hire);
    expect(auth.log, ['v1 POST /v1/agents', 'v1 POST /v1/agents']);
    expect(server.requests.map((r) => r.headers[kWalletAuthHeaderSignature]), [
      'sig1',
      'sig2',
    ]);
    expect(server.bodies[1], server.bodies[0]);
    expect(auth.signedBodies[1], server.bodies[1]);
  });

  test('hiring a practice agent keeps the legacy signature', () async {
    server.reply = (o) => (200, _agent('ag_p', 'practice'));
    await source.hire(
      const HireRequest(
        kind: AgentKind.trend,
        mode: AgentMode.practice,
        budgetUsd: 50,
        risk: 3,
        runFor: AgentRunFor.threeDays,
        confirmTrades: false,
      ),
    );
    expect(auth.log, ['legacy']);
  });

  test('a live agent\'s money actions are v1; the rest stay legacy', () async {
    await source.fetchAgents();
    auth.log.clear();

    await source.update('ag_live', const AgentUpdate(budgetUsd: 150));
    await source.resume('ag_live');
    await source.answerProposal('ag_live', 'ev_1', approve: true);
    await source.answerProposal('ag_live', 'ev_1', approve: false);
    await source.pause('ag_live');
    await source.update('ag_practice', const AgentUpdate(risk: 2));

    expect(auth.log, [
      'v1 PATCH /v1/agents/ag_live',
      'v1 POST /v1/agents/ag_live/resume',
      'v1 POST /v1/agents/ag_live/proposals/ev_1/approve',
      'legacy',
      'legacy',
      'legacy',
    ]);
  });

  test('fresh_signature_required is signed again with v1, once', () async {
    // Not seen yet, so the app cannot know the agent is live.
    server.reply = (o) => o.headers['x-auth'] == 'v1'
        ? (200, _agent('ag_new', 'live'))
        : (401, {'error': 'fresh_signature_required'});
    await source.resume('ag_new');
    expect(auth.log, ['legacy', 'v1 POST /v1/agents/ag_new/resume']);
    expect(server.requests, hasLength(2));
  });

  test('a second refusal reaches the caller, without a loop', () async {
    server.reply = (o) => (401, {'error': 'fresh_signature_required'});
    await expectLater(
      source.resume('ag_new'),
      throwsA(
        isA<AgentsApiException>().having(
          (e) => e.code,
          'code',
          AgentErrorCode.freshSignatureRequired,
        ),
      ),
    );
    expect(server.requests, hasLength(2));
  });

  group('new server errors', () {
    Future<AgentsApiException> hireFails(int status, Object body) async {
      server.reply = (o) => (status, body);
      try {
        await source.hire(_hire);
      } on AgentsApiException catch (e) {
        return e;
      }
      fail('expected an error');
    }

    test('budget_too_large keeps the server\'s words', () async {
      final e = await hireFails(400, {
        'error': 'budget_too_large',
        'message': 'The largest budget is \$10,000.',
      });
      expect(e.code, AgentErrorCode.budgetTooLarge);
      expect(e.message, 'The largest budget is \$10,000.');
      expect(hireNextStepFor(e.code), HireNextStep.fixBudget);
    });

    test('insufficient_funds shows the amounts the server sends', () async {
      final e = await hireFails(409, {
        'error': 'insufficient_funds',
        'message': 'You have \$42.10 free. Lower the budget or add USDC.',
      });
      expect(e.code, AgentErrorCode.insufficientFunds);
      expect(e.message, contains('\$42.10'));
      expect(hireNextStepFor(e.code), HireNextStep.fixBudget);
    });

    test('balance_unavailable says to try again', () async {
      final e = await hireFails(503, {'error': 'balance_unavailable'});
      expect(e.code, AgentErrorCode.balanceUnavailable);
      expect(e.isRetryable, isTrue);
      expect(e.message, contains('Try again'));
      expect(hireNextStepFor(e.code), HireNextStep.retry);
    });
  });

  group('budget limits', () {
    test('\$10 to \$10,000', () {
      expect(agentBudgetProblem(null), isNull);
      expect(agentBudgetProblem(9.99), 'Minimum \$10.');
      expect(agentBudgetProblem(10), isNull);
      expect(agentBudgetProblem(10000), isNull);
      expect(agentBudgetProblem(10000.01), 'Maximum \$10,000.');
      expect(agentBudgetOk(null), isFalse);
      expect(agentBudgetOk(250), isTrue);
    });
  });

  group('position status', () {
    test('opening is shown as pending; failed and closed are not open', () {
      final agent = Agent.fromJson(
        _agent(
          'ag_1',
          'live',
          positions: [
            {'symbol': 'SOL', 'side': 'long', 'status': 'open'},
            {'symbol': 'BTC', 'side': 'short', 'status': 'opening'},
            {'symbol': 'ETH', 'side': 'long', 'status': 'failed'},
            {'symbol': 'JUP', 'side': 'long', 'status': 'closed'},
            {'symbol': 'BONK', 'side': 'long', 'status': 'liquidating'},
            {'symbol': 'WIF', 'side': 'long'},
          ],
        ),
      )!;
      expect(agent.positions, hasLength(6));
      final shown = agent.shownPositions;
      expect(shown.map((p) => p.status), [
        AgentPositionStatus.open,
        AgentPositionStatus.opening,
        AgentPositionStatus.unknown,
        AgentPositionStatus.open,
      ]);
      expect(shown[1].isOpening, isTrue);
    });
  });

  group('sample data', () {
    test('a release build never falls back to sample agents', () async {
      final backend = AgentsBackend(
        server: FailingAgentsSource(AgentErrorCode.notFound),
        sample: sampleAgents(),
        allowSampleFallback: false,
      );
      await expectLater(
        backend.fetchRoster(),
        throwsA(
          isA<AgentsApiException>().having(
            (e) => e.code,
            'code',
            AgentErrorCode.notFound,
          ),
        ),
      );
      expect(backend.isSample, isFalse);
    });

    test('a debug build may, and says so', () async {
      final backend = AgentsBackend(
        server: FailingAgentsSource(AgentErrorCode.notFound),
        sample: sampleAgents(),
        allowSampleFallback: true,
      );
      await backend.fetchRoster();
      expect(backend.isSample, isTrue);
    });

    test('tests run in debug, where the default allows it', () {
      // The default is !kReleaseMode; a release build compiles it to false.
      final backend = AgentsBackend(
        server: FailingAgentsSource(AgentErrorCode.notFound),
        sample: sampleAgents(),
      );
      expect(backend.isSample, isFalse);
    });
  });
}

class _Server implements HttpClientAdapter {
  _Server(this.reply);

  (int, Object?) Function(RequestOptions) reply;
  final requests = <RequestOptions>[];

  /// The exact body bytes of each request.
  final bodies = <List<int>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    requests.add(options);
    bodies.add(bytes);
    final (status, body) = reply(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
