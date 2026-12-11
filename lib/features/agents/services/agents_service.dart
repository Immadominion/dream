import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth/client_auth_provider.dart';
import '../../../core/services/logger_service.dart';
import '../../intelligence/services/copy_engine_service.dart';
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
// While the server has no agents API (the roster answers 404), or when a
// review build asks for fixtures (--dart-define=SMART_COPY_FIXTURES=true),
// the screens run on sample data and say so ("SAMPLE DATA").
// ─────────────────────────────────────────────────────────────────────────────

/// What went wrong, as the contract names it, plus the transport failures.
enum AgentErrorCode {
  needsDelegation('needs_delegation'),
  noCredits('no_credits'),
  budgetTooSmall('budget_too_small'),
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
      code == AgentErrorCode.network || code == AgentErrorCode.server;

  static String defaultMessage(AgentErrorCode code) => switch (code) {
    AgentErrorCode.needsDelegation =>
      'Live agents need permission to trade from your Dream wallet.',
    AgentErrorCode.noCredits => 'Live trades use credits. You have none left.',
    AgentErrorCode.budgetTooSmall => 'The smallest budget is \$10.',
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

/// Signs wallet-auth headers with the same scheme as the copy engine, and
/// keeps them for a few minutes (the server accepts a 5-minute window) so a
/// wallet app is not asked to sign on every refresh.
class AgentsAuth {
  AgentsAuth(this._ref);

  final Ref _ref;
  static const _reuseFor = Duration(minutes: 4);

  String? _wallet;
  Map<String, String>? _headers;
  DateTime? _signedAt;

  Future<Map<String, String>> headers() async {
    final wallet = _ref.read(clientAuthProvider).walletAddress;
    if (wallet == null || wallet.isEmpty) {
      throw AgentsApiException.of(AgentErrorCode.signedOut);
    }
    final at = _signedAt;
    if (_wallet == wallet &&
        _headers != null &&
        at != null &&
        DateTime.now().difference(at) < _reuseFor) {
      return _headers!;
    }
    final headers = await _ref
        .read(copyEngineServiceProvider)
        .authHeaders(wallet);
    if ((headers['X-Wallet-Signature'] ?? '').isNotEmpty) {
      _wallet = wallet;
      _headers = headers;
      _signedAt = DateTime.now();
    }
    return headers;
  }

  /// After a 401 the cached signature is dropped and signed again.
  void forget() {
    _headers = null;
    _signedAt = null;
  }
}

/// Talks to dream-server.
class HttpAgentsSource implements AgentsSource {
  HttpAgentsSource({
    required LoggerService logger,
    required Future<Map<String, String>> Function() authHeaders,
    void Function()? onUnauthorized,
    Dio? dio,
  }) : _logger = logger,
       _authHeaders = authHeaders,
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
  final void Function()? _onUnauthorized;
  final Dio _dio;

  @override
  bool get isSample => false;

  @override
  Future<List<RosterAgent>> fetchRoster() async {
    final data = await _send('GET', '/v1/agents/roster', auth: false);
    return RosterAgent.listFromJson(data);
  }

  @override
  Future<List<Agent>> fetchAgents() async =>
      Agent.listFromJson(await _send('GET', '/v1/agents'));

  @override
  Future<Agent> hire(HireRequest request) async =>
      _agent(await _send('POST', '/v1/agents', body: request.toJson()));

  @override
  Future<Agent> update(String agentId, AgentUpdate update) async => _agent(
    await _send('PATCH', '/v1/agents/${_id(agentId)}', body: update.toJson()),
  );

  @override
  Future<Agent> pause(String agentId) async =>
      _agent(await _send('POST', '/v1/agents/${_id(agentId)}/pause'));

  @override
  Future<Agent> resume(String agentId) async =>
      _agent(await _send('POST', '/v1/agents/${_id(agentId)}/resume'));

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
    return agent;
  }

  String _id(String id) => Uri.encodeComponent(id);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    bool auth = true,
    Map<String, dynamic>? query,
    Object? body,
  }) async {
    try {
      final headers = auth ? await _authHeaders() : null;
      final resp = await _dio.request<dynamic>(
        path,
        queryParameters: query,
        data: body,
        options: Options(method: method, headers: headers),
      );
      final data = resp.data;
      if (data is Map) return data.cast<String, dynamic>();
      throw AgentsApiException.of(AgentErrorCode.unknown);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      _logger.warning('$method $path failed ($status)', tag: '[Agents]');
      throw _mapError(e, status);
    }
  }

  AgentsApiException _mapError(DioException e, int? status) {
    final body = e.response?.data;
    final named = body is Map ? AgentErrorCode.parse(body['error']) : null;
    if (named != null) {
      final message = body is Map ? body['message']?.toString().trim() : null;
      return AgentsApiException(
        named,
        // The contract's codes have app wording; the server's message is
        // kept only for codes the app does not word itself, and for
        // practice_only, where it is the reason live is blocked.
        (named == AgentErrorCode.unknown ||
                    named == AgentErrorCode.practiceOnly) &&
                (message?.isNotEmpty ?? false)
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
  }) : _server = server,
       _sample = sample,
       _forceSample = forceSample,
       _useSample = forceSample;

  final AgentsSource _server;
  final AgentsSource _sample;
  final bool _forceSample;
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
      if (e.code != AgentErrorCode.notFound) rethrow;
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
      onUnauthorized: auth.forget,
    ),
    sample: SampleAgentsSource(),
    forceSample: kSmartCopyFixtures,
  );
});
