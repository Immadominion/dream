/// A push about one of your agents (an open, a close, a proposal, a pause,
/// the end of a run). Tapping it opens that agent's page.
///
/// Push `data` keys (all strings, as FCM requires):
///   route   = "agent"
///   agentId = the agent's id
///   eventId = optional, the event the push is about
///
/// `agent_id` / `event_id` are accepted too.
class AgentPushLink {
  final String agentId;
  final String? eventId;

  const AgentPushLink({required this.agentId, this.eventId});

  static const route = 'agent';

  /// Parses push data. Returns null unless it is an agent push with an id.
  static AgentPushLink? fromData(Map<String, dynamic> data) {
    String? read(List<String> keys) {
      for (final k in keys) {
        final v = data[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final routeValue = read(['route', 'type'])?.toLowerCase();
    if (routeValue != route && routeValue != 'agents') return null;
    final id = read(['agentId', 'agent_id']);
    if (id == null || !_safeId.hasMatch(id)) return null;
    final eventId = read(['eventId', 'event_id']);
    return AgentPushLink(
      agentId: id,
      eventId: eventId != null && _safeId.hasMatch(eventId) ? eventId : null,
    );
  }

  /// Local notifications carry one string payload: `agent?agentId=...`.
  static AgentPushLink? fromPayload(String? payload) {
    if (payload == null || !payload.startsWith('$route?')) return null;
    final params = Uri.splitQueryString(payload.substring(route.length + 1));
    return fromData({'route': route, ...params});
  }

  String toPayload() {
    final params = <String, String>{'agentId': agentId, 'eventId': ?eventId};
    return '$route?${Uri(queryParameters: params).query}';
  }

  /// Ids are opaque, but they end up in a route path: no slashes or spaces.
  static final _safeId = RegExp(r'^[A-Za-z0-9_\-:.]{1,80}$');
}
