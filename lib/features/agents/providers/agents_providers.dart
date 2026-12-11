import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth/client_auth_provider.dart';
import '../../intelligence/providers/copy_trading_provider.dart';
import '../../intelligence/providers/smart_copy_providers.dart' show isStale;
import '../../navigation/providers/bottom_nav_providers.dart';
import '../models/agent_models.dart';
import '../services/agents_service.dart';

/// The bottom-nav index of the Agents tab.
const int kAgentsTabIndex = 4;

/// Data older than this is fetched again, quietly, the next time it is shown:
/// when its screen opens, when the Agents tab is picked, or when the app comes
/// back to the front. What is on screen stays there while it loads.
const Duration kRosterStaleAfter = Duration(minutes: 10);
const Duration kAgentsStaleAfter = Duration(seconds: 30);
const Duration kAgentEventsStaleAfter = Duration(seconds: 30);

/// The first page of an agent's feed; older events load on request.
const int kAgentEventsPage = 30;

/// The clock the agents screens read, so tests can move time.
final agentsClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Sets up the Dream wallet's server signer, the same delegation copying
/// uses. Returns true once the server can trade for this wallet.
final agentDelegationProvider = Provider<Future<bool> Function()>(
  (ref) =>
      () => ref.read(copyTradingProvider.notifier).ensureDelegation(),
);

String agentsErrorMessage(Object e) => e is AgentsApiException
    ? e.message
    : AgentsApiException.defaultMessage(AgentErrorCode.unknown);

// ── Roster ───────────────────────────────────────────────────────────────────

class AgentsRosterState {
  final List<RosterAgent>? roster;
  final bool isLoading;
  final String? error;
  final bool isSample;

  const AgentsRosterState({
    this.roster,
    this.isLoading = false,
    this.error,
    this.isSample = false,
  });

  AgentsRosterState copyWith({
    List<RosterAgent>? roster,
    bool? isLoading,
    String? error,
    bool clearError = false,
    bool? isSample,
  }) => AgentsRosterState(
    roster: roster ?? this.roster,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
    isSample: isSample ?? this.isSample,
  );
}

final agentsRosterProvider =
    NotifierProvider<AgentsRosterNotifier, AgentsRosterState>(
      AgentsRosterNotifier.new,
    );

class AgentsRosterNotifier extends Notifier<AgentsRosterState> {
  int _generation = 0;
  DateTime? _fetchedAt;

  @override
  AgentsRosterState build() {
    final lifecycle = AppLifecycleListener(onResume: refreshIfStale);
    ref.onDispose(lifecycle.dispose);
    ref.listen<int>(bottomNavIndexProvider, (prev, next) {
      if (next == kAgentsTabIndex && prev != next) refreshIfStale();
    });
    Future.microtask(load);
    return const AgentsRosterState(isLoading: true);
  }

  void refreshIfStale() {
    if (state.isLoading) return;
    final now = ref.read(agentsClockProvider)();
    final at = _fetchedAt;
    if (at != null && !isStale(at, kRosterStaleAfter, now: now)) return;
    load(silent: true);
  }

  /// [silent] keeps what is on screen and, if it fails, says nothing (the
  /// next open or resume tries again). A pull is not silent.
  Future<void> load({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent || state.roster == null) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final backend = ref.read(agentsBackendProvider);
    try {
      final roster = await backend.fetchRoster();
      if (generation != _generation || !ref.mounted) return;
      _fetchedAt = ref.read(agentsClockProvider)().toUtc();
      state = AgentsRosterState(roster: roster, isSample: backend.isSample);
    } catch (e) {
      if (generation != _generation || !ref.mounted) return;
      if (silent && state.roster != null) {
        state = state.copyWith(isLoading: false);
        return;
      }
      state = state.copyWith(isLoading: false, error: agentsErrorMessage(e));
    }
  }
}

// ── Your agents ──────────────────────────────────────────────────────────────

/// What to offer after a hire could not start.
enum HireNextStep {
  /// Set up the Dream wallet's server signer, then try again.
  delegate,

  /// Open the credits sheet.
  buyCredits,

  /// The budget is under the minimum.
  fixBudget,

  /// Already at the most agents that can run at once.
  stopAnAgent,

  /// Live needs a Dream wallet; practice works with any wallet.
  useDreamWallet,

  /// The agent can only be hired in practice until its record qualifies.
  practiceOnly,

  signIn,

  /// Nothing to fix; trying again may work.
  retry,
}

HireNextStep hireNextStepFor(AgentErrorCode code) => switch (code) {
  AgentErrorCode.needsDelegation => HireNextStep.delegate,
  AgentErrorCode.noCredits => HireNextStep.buyCredits,
  AgentErrorCode.budgetTooSmall ||
  AgentErrorCode.budgetTooLarge ||
  AgentErrorCode.insufficientFunds => HireNextStep.fixBudget,
  AgentErrorCode.tooManyAgents => HireNextStep.stopAnAgent,
  AgentErrorCode.practiceOnly => HireNextStep.practiceOnly,
  AgentErrorCode.signedOut => HireNextStep.signIn,
  AgentErrorCode.notFound ||
  AgentErrorCode.unauthorized ||
  AgentErrorCode.freshSignatureRequired ||
  AgentErrorCode.balanceUnavailable ||
  AgentErrorCode.network ||
  AgentErrorCode.server ||
  AgentErrorCode.unknown => HireNextStep.retry,
};

/// The checks the app can make itself before starting a live agent, so the
/// user is told before a round trip. Null when nothing blocks it.
HireNextStep? liveHireBlock({
  required bool isExternalWallet,
  required bool creditsKnown,
  required int credits,
}) {
  if (isExternalWallet) return HireNextStep.useDreamWallet;
  if (creditsKnown && credits <= 0) return HireNextStep.buyCredits;
  return null;
}

class HireOutcome {
  final Agent? agent;
  final AgentsApiException? error;

  const HireOutcome._(this.agent, this.error);

  const HireOutcome.started(Agent agent) : this._(agent, null);

  const HireOutcome.failed(AgentsApiException error) : this._(null, error);

  bool get ok => agent != null;

  HireNextStep? get nextStep =>
      error == null ? null : hireNextStepFor(error!.code);
}

class MyAgentsState {
  /// Null until the first answer.
  final List<Agent>? agents;
  final bool isLoading;
  final String? error;
  final bool isSample;

  /// Agents with an action (pause, resume, stop, save) on its way.
  final Set<String> busy;

  const MyAgentsState({
    this.agents,
    this.isLoading = false,
    this.error,
    this.isSample = false,
    this.busy = const {},
  });

  Agent? byId(String id) {
    for (final a in agents ?? const <Agent>[]) {
      if (a.id == id) return a;
    }
    return null;
  }

  int get activeCount =>
      (agents ?? const <Agent>[]).where((a) => a.isActive).length;

  MyAgentsState copyWith({
    List<Agent>? agents,
    bool? isLoading,
    String? error,
    bool clearError = false,
    bool? isSample,
    Set<String>? busy,
  }) => MyAgentsState(
    agents: agents ?? this.agents,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
    isSample: isSample ?? this.isSample,
    busy: busy ?? this.busy,
  );
}

final myAgentsProvider = NotifierProvider<MyAgentsNotifier, MyAgentsState>(
  MyAgentsNotifier.new,
);

class MyAgentsNotifier extends Notifier<MyAgentsState> {
  int _generation = 0;
  DateTime? _fetchedAt;

  @override
  MyAgentsState build() {
    // A different wallet has different agents: start over.
    ref.watch(clientAuthProvider.select((a) => a.walletAddress));
    final lifecycle = AppLifecycleListener(onResume: refreshIfStale);
    ref.onDispose(lifecycle.dispose);
    ref.listen<int>(bottomNavIndexProvider, (prev, next) {
      if (next == kAgentsTabIndex && prev != next) refreshIfStale();
    });
    _generation++;
    _fetchedAt = null;
    Future.microtask(load);
    return const MyAgentsState(isLoading: true);
  }

  DateTime _now() => ref.read(agentsClockProvider)().toUtc();

  void refreshIfStale() {
    if (state.isLoading) return;
    final at = _fetchedAt;
    if (at != null && !isStale(at, kAgentsStaleAfter, now: _now())) return;
    load(silent: true);
  }

  Future<void> load({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent || state.agents == null) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final backend = ref.read(agentsBackendProvider);
    try {
      await backend.ensureResolved();
      final agents = await backend.current.fetchAgents();
      if (generation != _generation || !ref.mounted) return;
      _fetchedAt = _now();
      state = state.copyWith(
        agents: agents,
        isLoading: false,
        clearError: true,
        isSample: backend.isSample,
      );
    } on AgentsApiException catch (e) {
      if (generation != _generation || !ref.mounted) return;
      if (e.code == AgentErrorCode.signedOut) {
        // No wallet, no agents: nothing to say.
        _fetchedAt = _now();
        state = MyAgentsState(agents: const [], isSample: backend.isSample);
        return;
      }
      _fail(e, silent);
    } catch (e) {
      if (generation != _generation || !ref.mounted) return;
      _fail(e, silent);
    }
  }

  void _fail(Object e, bool silent) {
    if (silent && state.agents != null) {
      state = state.copyWith(isLoading: false);
      return;
    }
    state = state.copyWith(isLoading: false, error: agentsErrorMessage(e));
  }

  /// Starts an agent. A live agent whose wallet has not delegated yet is set
  /// up (the same signer as copying) and asked for once more.
  Future<HireOutcome> hire(HireRequest request) async {
    final backend = ref.read(agentsBackendProvider);
    try {
      await backend.ensureResolved();
      final agent = await _withDelegation(() => backend.current.hire(request));
      if (ref.mounted) _put(agent, front: true);
      return HireOutcome.started(agent);
    } on AgentsApiException catch (e) {
      return HireOutcome.failed(e);
    } catch (_) {
      return HireOutcome.failed(AgentsApiException.of(AgentErrorCode.unknown));
    }
  }

  Future<AgentsApiException?> pause(String id) => _act(id, (s) => s.pause(id));

  Future<AgentsApiException?> resume(String id) =>
      _act(id, (s) => _withDelegation(() => s.resume(id)));

  /// Stops for good; the agent closes its open trades.
  Future<AgentsApiException?> stop(String id) => _act(id, (s) => s.stop(id));

  Future<AgentsApiException?> updateSettings(String id, AgentUpdate update) {
    if (update.isEmpty) return Future.value();
    return _act(id, (s) => s.update(id, update));
  }

  Future<AgentsApiException?> _act(
    String id,
    Future<Agent> Function(AgentsSource source) call,
  ) async {
    if (state.busy.contains(id)) return null;
    state = state.copyWith(busy: {...state.busy, id});
    try {
      final agent = await call(ref.read(agentsBackendProvider).current);
      if (ref.mounted) _put(agent);
      return null;
    } on AgentsApiException catch (e) {
      return e;
    } catch (_) {
      return AgentsApiException.of(AgentErrorCode.unknown);
    } finally {
      if (ref.mounted) {
        state = state.copyWith(busy: {...state.busy}..remove(id));
      }
    }
  }

  Future<Agent> _withDelegation(Future<Agent> Function() send) async {
    try {
      return await send();
    } on AgentsApiException catch (e) {
      if (e.code != AgentErrorCode.needsDelegation) rethrow;
      final delegated = await ref.read(agentDelegationProvider)();
      if (!delegated) {
        throw const AgentsApiException(
          AgentErrorCode.needsDelegation,
          'Couldn\'t set up live trading from your Dream wallet. Try again.',
        );
      }
      return send();
    }
  }

  void _put(Agent agent, {bool front = false}) {
    final list = [...?state.agents];
    final i = list.indexWhere((a) => a.id == agent.id);
    if (i >= 0) {
      list[i] = agent;
    } else if (front) {
      list.insert(0, agent);
    } else {
      list.add(agent);
    }
    state = state.copyWith(agents: list);
  }
}

// ── One agent's feed ─────────────────────────────────────────────────────────

class AgentEventsState {
  /// Newest first. Null until the first answer.
  final List<AgentEvent>? events;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;

  /// True when an older page may exist.
  final bool hasMore;

  /// Proposals with an answer on its way.
  final Set<String> answering;

  const AgentEventsState({
    this.events,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.hasMore = false,
    this.answering = const {},
  });

  AgentEventsState copyWith({
    List<AgentEvent>? events,
    bool? isLoading,
    bool? isLoadingMore,
    String? error,
    bool clearError = false,
    bool? hasMore,
    Set<String>? answering,
  }) => AgentEventsState(
    events: events ?? this.events,
    isLoading: isLoading ?? this.isLoading,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    error: clearError ? null : (error ?? this.error),
    hasMore: hasMore ?? this.hasMore,
    answering: answering ?? this.answering,
  );
}

final agentEventsProvider = NotifierProvider.autoDispose
    .family<AgentEventsNotifier, AgentEventsState, String>(
      AgentEventsNotifier.new,
    );

class AgentEventsNotifier extends Notifier<AgentEventsState> {
  AgentEventsNotifier(this.agentId);

  final String agentId;
  int _generation = 0;
  DateTime? _fetchedAt;

  @override
  AgentEventsState build() {
    final lifecycle = AppLifecycleListener(onResume: refreshIfStale);
    ref.onDispose(lifecycle.dispose);
    Future.microtask(load);
    return const AgentEventsState(isLoading: true);
  }

  DateTime _now() => ref.read(agentsClockProvider)().toUtc();

  void refreshIfStale() {
    if (state.isLoading) return;
    final at = _fetchedAt;
    if (at != null && !isStale(at, kAgentEventsStaleAfter, now: _now())) {
      return;
    }
    load(silent: true);
  }

  /// The newest page, merged over what is loaded so older pages stay.
  Future<void> load({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent || state.events == null) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    final backend = ref.read(agentsBackendProvider);
    try {
      await backend.ensureResolved();
      final page = await backend.current.fetchEvents(
        agentId,
        limit: kAgentEventsPage,
      );
      if (generation != _generation || !ref.mounted) return;
      _fetchedAt = _now();
      final merged = mergeAgentEvents(page, state.events);
      state = state.copyWith(
        events: merged,
        isLoading: false,
        clearError: true,
        hasMore: merged.length > page.length
            ? state.hasMore
            : page.length >= kAgentEventsPage,
      );
    } catch (e) {
      if (generation != _generation || !ref.mounted) return;
      if (silent && state.events != null) {
        state = state.copyWith(isLoading: false);
        return;
      }
      state = state.copyWith(isLoading: false, error: agentsErrorMessage(e));
    }
  }

  Future<void> loadMore() async {
    final events = state.events;
    if (events == null || events.isEmpty || state.isLoadingMore) return;
    final before = events.last.createdAt;
    if (before == null) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      final page = await ref
          .read(agentsBackendProvider)
          .current
          .fetchEvents(agentId, before: before, limit: kAgentEventsPage);
      if (!ref.mounted) return;
      final ids = {for (final e in events) e.id};
      state = state.copyWith(
        events: [...events, ...page.where((e) => !ids.contains(e.id))],
        isLoadingMore: false,
        hasMore: page.length >= kAgentEventsPage,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoadingMore: false,
        error: agentsErrorMessage(e),
      );
    }
  }

  /// Approves or declines a proposal. Approving lets the agent open the
  /// trade, so the feed and the agent are fetched again right after.
  Future<AgentsApiException?> answer(
    String eventId, {
    required bool approve,
  }) async {
    if (state.answering.contains(eventId)) return null;
    state = state.copyWith(answering: {...state.answering, eventId});
    try {
      final answered = await ref
          .read(agentsBackendProvider)
          .current
          .answerProposal(agentId, eventId, approve: approve);
      if (!ref.mounted) return null;
      state = state.copyWith(
        events: [
          for (final e in state.events ?? const <AgentEvent>[])
            e.id == answered.id ? answered : e,
        ],
      );
      load(silent: true);
      ref.read(myAgentsProvider.notifier).load(silent: true);
      return null;
    } on AgentsApiException catch (e) {
      return e;
    } catch (_) {
      return AgentsApiException.of(AgentErrorCode.unknown);
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          answering: {...state.answering}..remove(eventId),
        );
      }
    }
  }
}

/// [fresh] (the newest page) first, then the loaded events older than it.
List<AgentEvent> mergeAgentEvents(
  List<AgentEvent> fresh,
  List<AgentEvent>? loaded,
) {
  if (loaded == null || loaded.isEmpty) return fresh;
  if (fresh.isEmpty) return loaded;
  final ids = {for (final e in fresh) e.id};
  final oldest = fresh.last.createdAt;
  return [
    ...fresh,
    ...loaded.where(
      (e) =>
          !ids.contains(e.id) &&
          (oldest == null ||
              (e.createdAt != null && e.createdAt!.isBefore(oldest))),
    ),
  ];
}
