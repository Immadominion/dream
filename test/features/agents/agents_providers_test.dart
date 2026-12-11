import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:dream/core/providers/auth/client_auth_provider.dart';
import 'package:dream/features/agents/data/agent_fixtures.dart';
import 'package:dream/features/agents/models/agent_models.dart';
import 'package:dream/features/agents/providers/agents_providers.dart';
import 'package:dream/features/agents/services/agents_service.dart';

import '../intelligence/smart_copy_harness.dart' show SignedOut;
import 'agents_harness.dart';

/// Sample data with switches: fail the next calls, or ask for delegation on
/// the first live hire.
class ProxySource implements AgentsSource {
  ProxySource(this.inner);

  final SampleAgentsSource inner;
  AgentErrorCode? failWith;
  bool needsDelegationOnce = false;
  int fetchAgentsCalls = 0;
  int hireCalls = 0;

  Future<T> _maybe<T>(Future<T> Function() call) {
    final code = failWith;
    if (code != null) throw AgentsApiException.of(code);
    return call();
  }

  @override
  bool get isSample => false;
  @override
  Future<List<RosterAgent>> fetchRoster() => _maybe(inner.fetchRoster);
  @override
  Future<List<Agent>> fetchAgents() {
    fetchAgentsCalls++;
    return _maybe(inner.fetchAgents);
  }

  @override
  Future<Agent> hire(HireRequest request) {
    hireCalls++;
    if (needsDelegationOnce && request.mode == AgentMode.live) {
      needsDelegationOnce = false;
      throw AgentsApiException.of(AgentErrorCode.needsDelegation);
    }
    return _maybe(() => inner.hire(request));
  }

  @override
  Future<Agent> update(String id, AgentUpdate update) =>
      _maybe(() => inner.update(id, update));
  @override
  Future<Agent> pause(String id) => _maybe(() => inner.pause(id));
  @override
  Future<Agent> resume(String id) => _maybe(() => inner.resume(id));
  @override
  Future<Agent> stop(String id) => _maybe(() => inner.stop(id));
  @override
  Future<List<AgentEvent>> fetchEvents(
    String agentId, {
    DateTime? before,
    int limit = 50,
  }) => _maybe(() => inner.fetchEvents(agentId, before: before, limit: limit));
  @override
  Future<AgentEvent> answerProposal(
    String agentId,
    String eventId, {
    required bool approve,
  }) => _maybe(() => inner.answerProposal(agentId, eventId, approve: approve));
}

const _liveHire = HireRequest(
  kind: AgentKind.trend,
  mode: AgentMode.live,
  budgetUsd: 50,
  risk: 2,
  runFor: AgentRunFor.threeDays,
  confirmTrades: false,
);

/// Keeps [provider] alive and lets its first load finish.
Future<void> watch(
  ProviderContainer c,
  ProviderListenable<Object?> provider,
) async {
  c.listen(provider, (_, _) {});
  await pumpEventQueue();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DateTime now;
  late int delegations;
  late bool delegationWorks;

  ProviderContainer make(AgentsBackend backend) {
    final c = ProviderContainer(
      overrides: [
        agentsBackendProvider.overrideWithValue(backend),
        agentsClockProvider.overrideWithValue(() => now),
        agentDelegationProvider.overrideWithValue(() async {
          delegations++;
          return delegationWorks;
        }),
        clientAuthProvider.overrideWith(SignedOut.new),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  AgentsBackend server(AgentsSource source) =>
      AgentsBackend(server: source, sample: sampleAgents());

  setUp(() {
    now = kAgentsTestNow;
    delegations = 0;
    delegationWorks = true;
  });

  group('sample data', () {
    test('a roster 404 switches the session to sample data', () async {
      final c = make(server(FailingAgentsSource(AgentErrorCode.notFound)));
      await watch(c, agentsRosterProvider);
      final roster = c.read(agentsRosterProvider);
      expect(roster.isSample, isTrue);
      expect(roster.error, isNull);
      expect(roster.roster!.map((r) => r.name), contains('Rider'));

      await watch(c, myAgentsProvider);
      final mine = c.read(myAgentsProvider);
      expect(mine.isSample, isTrue);
      expect(mine.agents, isNotEmpty);
    });

    test('a network failure is an error, not sample data', () async {
      final c = make(server(FailingAgentsSource(AgentErrorCode.network)));
      await watch(c, agentsRosterProvider);
      final roster = c.read(agentsRosterProvider);
      expect(roster.isSample, isFalse);
      expect(roster.roster, isNull);
      expect(roster.error, isNotNull);
    });
  });

  group('quiet refresh', () {
    test('a silent failure keeps the list and says nothing', () async {
      final source = ProxySource(sampleAgents());
      final c = make(server(source));
      await watch(c, myAgentsProvider);
      final first = c.read(myAgentsProvider).agents;
      expect(first, hasLength(3));

      source.failWith = AgentErrorCode.network;
      await c.read(myAgentsProvider.notifier).load(silent: true);
      var state = c.read(myAgentsProvider);
      expect(state.agents, same(first));
      expect(state.error, isNull);
      expect(state.isLoading, isFalse);

      // A pull says what went wrong, and still keeps the list.
      await c.read(myAgentsProvider.notifier).load();
      state = c.read(myAgentsProvider);
      expect(state.agents, same(first));
      expect(state.error, 'No connection. Check your network.');
    });

    test('opening again only fetches when the list is old', () async {
      final source = ProxySource(sampleAgents());
      final c = make(server(source));
      await watch(c, myAgentsProvider);
      final calls = source.fetchAgentsCalls;

      now = now.add(const Duration(seconds: 10));
      c.read(myAgentsProvider.notifier).refreshIfStale();
      await pumpEventQueue();
      expect(source.fetchAgentsCalls, calls);

      now = now.add(const Duration(seconds: 25));
      c.read(myAgentsProvider.notifier).refreshIfStale();
      await pumpEventQueue();
      expect(source.fetchAgentsCalls, calls + 1);
    });

    test('a silent feed refresh keeps loaded events', () async {
      final source = ProxySource(sampleAgents());
      final c = make(server(source));
      await watch(c, agentEventsProvider('sample-rider'));
      final events = c.read(agentEventsProvider('sample-rider')).events;
      expect(events, isNotEmpty);

      source.failWith = AgentErrorCode.server;
      await c
          .read(agentEventsProvider('sample-rider').notifier)
          .load(silent: true);
      final state = c.read(agentEventsProvider('sample-rider'));
      expect(state.events, same(events));
      expect(state.error, isNull);
    });
  });

  group('hiring', () {
    test('needs_delegation sets up the wallet and asks again', () async {
      final source = ProxySource(sampleAgents())..needsDelegationOnce = true;
      final c = make(server(source));
      await watch(c, myAgentsProvider);

      final outcome = await c.read(myAgentsProvider.notifier).hire(_liveHire);
      expect(outcome.ok, isTrue);
      expect(delegations, 1);
      expect(source.hireCalls, 2);
      expect(c.read(myAgentsProvider).agents!.first.id, outcome.agent!.id);
    });

    test('a refused delegation ends with the delegate step', () async {
      delegationWorks = false;
      final source = ProxySource(sampleAgents())..needsDelegationOnce = true;
      final c = make(server(source));
      await watch(c, myAgentsProvider);

      final outcome = await c.read(myAgentsProvider.notifier).hire(_liveHire);
      expect(outcome.ok, isFalse);
      expect(outcome.error!.code, AgentErrorCode.needsDelegation);
      expect(outcome.nextStep, HireNextStep.delegate);
      expect(source.hireCalls, 1);
    });

    test('server errors map to the next step', () async {
      final source = ProxySource(sampleAgents());
      final c = make(server(source));
      await watch(c, myAgentsProvider);
      for (final (code, step) in [
        (AgentErrorCode.noCredits, HireNextStep.buyCredits),
        (AgentErrorCode.budgetTooSmall, HireNextStep.fixBudget),
        (AgentErrorCode.tooManyAgents, HireNextStep.stopAnAgent),
        (AgentErrorCode.practiceOnly, HireNextStep.practiceOnly),
        (AgentErrorCode.network, HireNextStep.retry),
        (AgentErrorCode.signedOut, HireNextStep.signIn),
      ]) {
        source.failWith = code;
        final outcome = await c.read(myAgentsProvider.notifier).hire(_liveHire);
        expect(outcome.nextStep, step, reason: '$code');
        expect(outcome.error!.message, isNotEmpty);
      }
    });

    test('sample data enforces the budget and the five-agent cap', () async {
      final sample = sampleAgents();
      expect(
        () => sample.hire(
          const HireRequest(
            kind: AgentKind.trend,
            mode: AgentMode.practice,
            budgetUsd: 5,
            risk: 1,
            runFor: AgentRunFor.oneDay,
            confirmTrades: false,
          ),
        ),
        throwsA(
          isA<AgentsApiException>().having(
            (e) => e.code,
            'code',
            AgentErrorCode.budgetTooSmall,
          ),
        ),
      );
      // Three seeded agents are active; two more fill the cap.
      await sample.hire(_liveHire);
      await sample.hire(_liveHire);
      expect(
        () => sample.hire(_liveHire),
        throwsA(
          isA<AgentsApiException>().having(
            (e) => e.code,
            'code',
            AgentErrorCode.tooManyAgents,
          ),
        ),
      );
    });

    test('sample data refuses live for a practice-only agent', () async {
      final c = make(server(ProxySource(sampleAgents())));
      await watch(c, myAgentsProvider);
      const scoutLive = HireRequest(
        kind: AgentKind.scout,
        mode: AgentMode.live,
        budgetUsd: 50,
        risk: 2,
        runFor: AgentRunFor.threeDays,
        confirmTrades: false,
      );
      final outcome = await c.read(myAgentsProvider.notifier).hire(scoutLive);
      expect(outcome.ok, isFalse);
      expect(outcome.error!.code, AgentErrorCode.practiceOnly);
      expect(outcome.error!.status, 409);
      expect(outcome.nextStep, HireNextStep.practiceOnly);
      expect(
        outcome.error!.message,
        'Practice only until its record is positive after fees.',
      );

      final practice = await c
          .read(myAgentsProvider.notifier)
          .hire(
            const HireRequest(
              kind: AgentKind.scout,
              mode: AgentMode.practice,
              budgetUsd: 50,
              risk: 2,
              runFor: AgentRunFor.threeDays,
              confirmTrades: false,
            ),
          );
      expect(practice.ok, isTrue);
      expect(practice.agent!.mode, AgentMode.practice);
    });

    test('the app blocks live hires it knows cannot start', () {
      expect(
        liveHireBlock(isExternalWallet: true, creditsKnown: true, credits: 9),
        HireNextStep.useDreamWallet,
      );
      expect(
        liveHireBlock(isExternalWallet: false, creditsKnown: true, credits: 0),
        HireNextStep.buyCredits,
      );
      expect(
        liveHireBlock(isExternalWallet: false, creditsKnown: false, credits: 0),
        isNull,
      );
      expect(
        liveHireBlock(isExternalWallet: false, creditsKnown: true, credits: 2),
        isNull,
      );
    });
  });

  group('acting on an agent', () {
    test('pause, resume and stop update the list in place', () async {
      final c = make(server(ProxySource(sampleAgents())));
      await watch(c, myAgentsProvider);
      final notifier = c.read(myAgentsProvider.notifier);

      expect(await notifier.pause('sample-rider'), isNull);
      expect(
        c.read(myAgentsProvider).byId('sample-rider')!.status,
        AgentStatus.paused,
      );
      expect(await notifier.resume('sample-rider'), isNull);
      expect(c.read(myAgentsProvider).byId('sample-rider')!.isRunning, isTrue);
      expect(await notifier.stop('sample-rider'), isNull);
      final stopped = c.read(myAgentsProvider).byId('sample-rider')!;
      expect(stopped.status, AgentStatus.stopped);
      expect(stopped.positions, isEmpty);
      expect(c.read(myAgentsProvider).busy, isEmpty);
    });

    test('approving a proposal opens the trade', () async {
      final c = make(server(ProxySource(sampleAgents())));
      final id = 'sample-scout';
      await watch(c, agentEventsProvider(id));
      await watch(c, myAgentsProvider);
      await c.read(agentEventsProvider(id).notifier).load();
      final pending = c
          .read(agentEventsProvider(id))
          .events!
          .firstWhere((e) => e.isPendingAt(now));

      final error = await c
          .read(agentEventsProvider(id).notifier)
          .answer(pending.id, approve: true);
      expect(error, isNull);
      await pumpEventQueue();
      final events = c.read(agentEventsProvider(id)).events!;
      expect(
        events.firstWhere((e) => e.id == pending.id).data.proposalStatus,
        ProposalStatus.approved,
      );
      expect(events.first.type, AgentEventType.opened);
      expect(c.read(agentEventsProvider(id)).answering, isEmpty);
    });
  });

  test('merging a fresh page keeps older pages', () {
    AgentEvent ev(String id, int minute) => AgentEvent(
      id: id,
      agentId: 'a',
      createdAt: DateTime.utc(2026, 12, 11, 12, minute),
      type: AgentEventType.skipped,
      text: id,
      data: const AgentEventData(),
    );
    final loaded = [ev('c', 30), ev('b', 20), ev('a', 10)];
    final fresh = [ev('d', 40), ev('c', 30)];
    expect(mergeAgentEvents(fresh, loaded).map((e) => e.id), [
      'd',
      'c',
      'b',
      'a',
    ]);
    expect(mergeAgentEvents(fresh, null).map((e) => e.id), ['d', 'c']);
  });
}
