import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth/client_auth_provider.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/services/wallet/wallet_auth.dart';
import '../../intelligence/services/smart_copy_service.dart';
import '../data/agent_fixtures.dart';
import '../models/agent_models.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Where Agents data comes from.
//
// The app talks to dream-server's /v1/agents* (docs/AGENTS.md). The server
// URL is resolved the same way as Smart Copy's (`smartCopyServerUrl`), so a
// review build can point at a dev machine with
//
//   --dart-define=SMART_COPY_SERVER_URL=http://127.0.0.1:3102
//
// In a debug or profile build, while the server has no agents API (the
// roster answers 404), or when the build asks for fixtures
// (--dart-define=SMART_COPY_FIXTURES=true), the screens run on sample data
// and say so ("SAMPLE DATA"). A release build never does: a 404 there is an
// error like any other.
// ─────────────────────────────────────────────────────────────────────────────

/// What went wrong, as the contract names it, plus the transport failures.
enum AgentErrorCode {
  needsDelegation('needs_delegation'),
  noCredits('no_credits'),
  budgetTooSmall('budget_too_small'),

  /// 400: over the largest budget ($10,000).
  budgetTooLarge('budget_too_large'),

  /// 409: a live budget over the free Phoenix collateral plus wallet USDC.
  /// The server's message carries the amounts.
  insufficientFunds('insufficient_funds'),

  /// 503: Phoenix could not be read to check the budget.
  balanceUnavailable('balance_unavailable'),

  /// 401: a live money action needs a fresh wallet signature. The request
  /// is signed again and sent once more before this reaches anyone.
  freshSignatureRequired('fresh_signature_required'),
  tooManyAgents('too_many_agents'),

  /// 409: the agent's record does not qualify for live money yet.
  practiceOnly('practice_only'),
  notFound('not_found'),
  unauthorized('unauthorized'),
  signedOut('signed_out'),
  network('network'),
  server('server'),
  unknown('unknown');

  const AgentErrorCode(this.apiValue);

  final String apiValue;

  static AgentErrorCode? parse(Object? raw) {
    final s = raw?.toString().trim().toLowerCase();
    for (final c in values) {
      if (c.apiValue == s) return c;
    }
    return null;
  }
}

class AgentsApiException implements Exception {
  final AgentErrorCode code;
  final String message;
  final int? status;

  const AgentsApiException(this.code, this.message, {this.status});

  factory AgentsApiException.of(AgentErrorCode code, {int? status}) =>
      AgentsApiException(code, defaultMessage(code), status: status);

  /// Worth asking again on its own.
  bool get isRetryable =>
      code == AgentErrorCode.network ||
      code == AgentErrorCode.server ||
      code == AgentErrorCode.balanceUnavailable;

  static String defaultMessage(AgentErrorCode code) => switch (code) {
    AgentErrorCode.needsDelegation =>
      'Live agents need permission to trade from your Dream wallet.',
    AgentErrorCode.noCredits => 'Live trades use credits. You have none left.',
    AgentErrorCode.budgetTooSmall => 'The smallest budget is \$10.',
    AgentErrorCode.budgetTooLarge => 'The largest budget is \$10,000.',
    AgentErrorCode.insufficientFunds =>
      'That budget is more than you have free on Phoenix and in your wallet.',
    AgentErrorCode.balanceUnavailable =>
      'Couldn\'t check your balance on Phoenix. Try again.',
    AgentErrorCode.freshSignatureRequired =>
      'Couldn\'t confirm with your wallet. Try again.',
    AgentErrorCode.tooManyAgents =>
      'You can run $kMaxActiveAgents agents at once. Stop one to start another.',
    AgentErrorCode.practiceOnly => 'This agent can only practice for now.',
    AgentErrorCode.notFound => 'This agent is no longer available.',
    AgentErrorCode.unauthorized => 'Couldn\'t confirm your wallet. Try again.',
    AgentErrorCode.signedOut => 'Sign in to use agents.',
    AgentErrorCode.network => 'No connection. Check your network.',
    AgentErrorCode.server => 'Couldn\'t reach the server.',
    AgentErrorCode.unknown => 'Something went wrong. Try again.',
  };

  @override
  String toString() => message;
}

/// One way of answering every agents call.
abstract interface class AgentsSource {
  bool get isSample;

  Future<List<RosterAgent>> fetchRoster();

  /// The caller's agents, newest first.
  Future<List<Agent>> fetchAgents();

  Future<Agent> hire(HireRequest request);

  Future<Agent> update(String agentId, AgentUpdate update);

  Future<Agent> pause(String agentId);

  Future<Agent> resume(String agentId);

  /// Stops for good and closes the agent's open trades.
  Future<Agent> stop(String agentId);

  /// Newest first; [before] pages back.
  Future<List<AgentEvent>> fetchEvents(
    String agentId, {
    DateTime? before,
    int limit = 50,
  });

  Future<AgentEvent> answerProposal(
    String agentId,
    String eventId, {
    required bool approve,
  });
}

/// Signs wallet-auth headers for the agents API.
///
/// Legacy headers are kept for a few minutes (the server accepts a 5-minute
/// window) so a wallet app is not asked to sign on every refresh. Bound v1
/// headers, for live money actions, are signed fresh for every request and
/// never kept.
class AgentsAuth {
  AgentsAuth(this._ref);

  final Ref _ref;
  static const _reuseFor = Duration(minutes: 4);

  String? _wallet;
  Map<String, String>? _headers;
  DateTime? _signedAt;

  String _currentWallet() {
    final wallet = _ref.read(clientAuthProvider).walletAddress;
    if (wallet == null || wallet.isEmpty) {
      throw AgentsApiException.of(AgentErrorCode.signedOut);
    }
    return wallet;
  }

  Future<Map<String, String>> headers() async {
    final wallet = _currentWallet();
    final at = _signedAt;
    if (_wallet == wallet &&
        _headers != null &&
        at != null &&
        DateTime.now().difference(at) < _reuseFor) {
      return _headers!;
    }
    final headers = await _ref
        .read(walletAuthSignerProvider)
        .legacyHeaders(wallet);
    if ((headers[kWalletAuthHeaderSignature] ?? '').isNotEmpty) {
      _wallet = wallet;
      _headers = headers;
      _signedAt = DateTime.now();
    }
    return headers;
  }

  /// Fresh bound v1 headers for one request ([path] without its query,
  /// [body] the exact bytes sent). Single-use: never kept or reused.
  Future<Map<String, String>> boundHeaders(
    String method,
    String path,
    List<int>? body,
  ) {
    final wallet = _currentWallet();
    return _ref
        .read(walletAuthSignerProvider)
        .boundHeaders(wallet, method: method, path: path, body: body);
  }

  /// After a 401 the cached signature is dropped and signed again.
  void forget() {
    _headers = null;
    _signedAt = null;
  }
}

/// Talks to dream-server.
///
/// Live money actions are signed with bound auth v1 (see
/// core/services/wallet/wallet_auth.dart): hiring a live agent, and changing,
/// resuming or approving a trade for one. Which agents are live is learned
/// from every agent the server returns; an agent the app has not seen yet is
/// sent with the cached signature, and if the server answers
/// `fresh_signature_required` the request is signed fresh and sent once more.
class HttpAgentsSource implements AgentsSource {
  HttpAgentsSource({
    required LoggerService logger,
    required Future<Map<String, String>> Function() authHeaders,
    Future<Map<String, String>> Function(
      String method,
      String path,
      List<int>? body,
    )?
    boundAuthHeaders,
    void Function()? onUnauthorized,
    Dio? dio,
  }) : _logger = logger,
       _authHeaders = authHeaders,
       _boundAuthHeaders = boundAuthHeaders,
       _onUnauthorized = onUnauthorized,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: smartCopyServerUrl,
               connectTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 20),
               responseType: ResponseType.json,
               headers: {'Content-Type': 'application/json'},
             ),
           );

  final LoggerService _logger;
  final Future<Map<String, String>> Function() _authHeaders;
  final Future<Map<String, String>> Function(
    String method,
    String path,
    List<int>? body,
  )?
  _boundAuthHeaders;
  final void Function()? _onUnauthorized;
  final Dio _dio;

  /// Ids of agents the server has said are live.
  final Set<String> _liveIds = {};

  bool _isLive(String agentId) => _liveIds.contains(agentId);

  void _remember(Agent agent) {
    if (agent.mode == AgentMode.live) {
      _liveIds.add(agent.id);
    } else {
      _liveIds.remove(agent.id);
    }
  }

  @override
  bool get isSample => false;

  @override
  Future<List<RosterAgent>> fetchRoster() async {
    final data = await _send('GET', '/v1/agents/roster', auth: false);
    return RosterAgent.listFromJson(data);
  }

  @override
  Future<List<Agent>> fetchAgents() async {
    final agents = Agent.listFromJson(await _send('GET', '/v1/agents'));
    agents.forEach(_remember);
    return agents;
  }

  @override
  Future<Agent> hire(HireRequest request) async => _agent(
    await _send(
      'POST',
      '/v1/agents',
      body: request.toJson(),
      bound: request.mode == AgentMode.live,
    ),
  );

  @override
  Future<Agent> update(String agentId, AgentUpdate update) async => _agent(
    await _send(
      'PATCH',
      '/v1/agents/${_id(agentId)}',
      body: update.toJson(),
      bound: _isLive(agentId),
    ),
  );

  @override
  Future<Agent> pause(String agentId) async =>
      _agent(await _send('POST', '/v1/agents/${_id(agentId)}/pause'));

  @override
  Future<Agent> resume(String agentId) async => _agent(
    await _send(
      'POST',
      '/v1/agents/${_id(agentId)}/resume',
      bound: _isLive(agentId),
    ),
  );

  @override
  Future<Agent> stop(String agentId) async => _agent(
    await _send(
      'POST',
      '/v1/agents/${_id(agentId)}/stop',
      body: {'closePositions': true},
    ),
  );

  @override
  Future<List<AgentEvent>> fetchEvents(
    String agentId, {
    DateTime? before,
    int limit = 50,
  }) async {
    final data = await _send(
      'GET',
      '/v1/agents/${_id(agentId)}/events',
      query: {
        'limit': limit.clamp(1, 50),
        if (before != null) 'before': before.toUtc().toIso8601String(),
      },
    );
    return AgentEvent.listFromJson(data);
  }

  @override
  Future<AgentEvent> answerProposal(
    String agentId,
    String eventId, {
    required bool approve,
  }) async {
    final data = await _send(
      'POST',
      '/v1/agents/${_id(agentId)}/proposals/${_id(eventId)}/'
          '${approve ? 'approve' : 'decline'}',
      bound: approve && _isLive(agentId),
    );
    final event = AgentEvent.fromJson(data);
    if (event == null) {
      throw AgentsApiException.of(AgentErrorCode.unknown);
    }
    return event;
  }

  Agent _agent(Map<String, dynamic> data) {
    final agent = Agent.fromJson(data);
    if (agent == null) throw AgentsApiException.of(AgentErrorCode.unknown);
    _remember(agent);
    return agent;
  }

  String _id(String id) => Uri.encodeComponent(id);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    bool auth = true,
    bool bound = false,
    Map<String, dynamic>? query,
    Object? body,
  }) async {
    final signedPath = requestPathFor(_dio.options.baseUrl, path);
    // Encoded once: the bytes signed (v1 hashes them) are the bytes sent,
    // on the retry too.
    final bytes = encodeJsonBody(body);
    final boundHeaders = _boundAuthHeaders;
    // v1 is signed anew on every call; the server takes each one once.
    Future<Map<String, String>> sign(bool fresh) =>
        fresh && boundHeaders != null
        ? boundHeaders(method.toUpperCase(), signedPath, bytes)
        : _authHeaders();

    Future<Response<dynamic>> request(Map<String, String>? headers) =>
        _dio.request<dynamic>(
          path,
          queryParameters: query,
          data: bytes,
          options: Options(
            method: method,
            headers: headers,
            contentType: bytes == null ? null : Headers.jsonContentType,
          ),
        );

    try {
      Response<dynamic> resp;
      try {
        resp = await request(auth ? await sign(bound) : null);
      } on DioException catch (e) {
        // The route wants a fresh bound signature: sign it and ask once more.
        if (!auth || boundHeaders == null || !isFreshSignatureRequired(e)) {
          rethrow;
        }
        resp = await request(await sign(true));
      }
      final data = resp.data;
      if (data is Map) return data.cast<String, dynamic>();
      throw AgentsApiException.of(AgentErrorCode.unknown);
    } on WalletSignatureException {
      throw AgentsApiException.of(AgentErrorCode.unauthorized);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      _logger.warning('$method $path failed ($status)', tag: '[Agents]');
      throw _mapError(e, status);
    }
  }

  static const _serverWords = {
    AgentErrorCode.unknown,
    AgentErrorCode.practiceOnly,
    AgentErrorCode.budgetTooLarge,
    AgentErrorCode.insufficientFunds,
    AgentErrorCode.balanceUnavailable,
  };

  AgentsApiException _mapError(DioException e, int? status) {
    final body = e.response?.data;
    final named = body is Map ? AgentErrorCode.parse(body['error']) : null;
    if (named != null) {
      final message = body is Map ? body['message']?.toString().trim() : null;
      return AgentsApiException(
        named,
        // The contract's codes have app wording; the server's message is
        // kept where it says more than the app can: codes the app does not
        // word itself, practice_only (why live is blocked), and the budget
        // and balance checks (they carry the amounts).
        _serverWords.contains(named) && (message?.isNotEmpty ?? false)
            ? message!
            : AgentsApiException.defaultMessage(named),
        status: status,
      );
    }
    if (status == 404) {
      return AgentsApiException.of(AgentErrorCode.notFound, status: status);
    }
    if (status == 401 || status == 403) {
      _onUnauthorized?.call();
      return AgentsApiException.of(AgentErrorCode.unauthorized, status: status);
    }
    if (status == 402) {
      return AgentsApiException.of(AgentErrorCode.noCredits, status: status);
    }
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return AgentsApiException.of(AgentErrorCode.network);
    }
    if (status == null || status >= 500) {
      return AgentsApiException.of(AgentErrorCode.server, status: status);
    }
    return AgentsApiException.of(AgentErrorCode.unknown, status: status);
  }
}

/// Chooses who answers: the server, or sample data while the server has no
/// agents API. The roster is the probe, since it is public and asked first.
class AgentsBackend {
  AgentsBackend({
    required AgentsSource server,
    required AgentsSource sample,
    bool forceSample = false,
    bool allowSampleFallback = !kReleaseMode,
  }) : _server = server,
       _sample = sample,
       _forceSample = forceSample,
       _allowSampleFallback = allowSampleFallback,
       _useSample = forceSample;

  final AgentsSource _server;
  final AgentsSource _sample;
  final bool _forceSample;

  /// Whether a 404 on the roster switches to sample data. Never in a
  /// release build: there a missing agents API is an error, so no one is
  /// shown pretend agents as if they were real.
  final bool _allowSampleFallback;
  bool _useSample;
  bool _resolved = false;
  Future<List<RosterAgent>>? _rosterInFlight;

  /// True while answers come from sample data.
  bool get isSample => _useSample;

  AgentsSource get current => _useSample ? _sample : _server;

  Future<List<RosterAgent>> fetchRoster() => _rosterInFlight ??= _probeRoster()
      .whenComplete(() => _rosterInFlight = null);

  Future<List<RosterAgent>> _probeRoster() async {
    if (_forceSample) {
      _resolved = true;
      return _sample.fetchRoster();
    }
    try {
      final roster = await _server.fetchRoster();
      _useSample = false;
      _resolved = true;
      return roster;
    } on AgentsApiException catch (e) {
      if (e.code != AgentErrorCode.notFound || !_allowSampleFallback) rethrow;
      _useSample = true;
      _resolved = true;
      return _sample.fetchRoster();
    }
  }

  /// Waits until it is known whether the server has an agents API. If the
  /// server cannot be reached, calls go to it and fail with that reason.
  Future<void> ensureResolved() async {
    if (_resolved) return;
    try {
      await fetchRoster();
    } catch (_) {
      // The caller's own request will say what is wrong.
    }
  }
}

final agentsBackendProvider = Provider<AgentsBackend>((ref) {
  final auth = AgentsAuth(ref);
  return AgentsBackend(
    server: HttpAgentsSource(
      logger: ref.watch(loggerServiceProvider),
      authHeaders: auth.headers,
      boundAuthHeaders: auth.boundHeaders,
      onUnauthorized: auth.forget,
    ),
    sample: SampleAgentsSource(),
    forceSample: kSmartCopyFixtures,
  );
});
