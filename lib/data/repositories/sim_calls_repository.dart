import 'package:dio/dio.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/secure_storage_service.dart';
import '../models/sim_call.dart';
import '../models/user.dart';

typedef CallCapabilities = ({bool allowed, Set<String> modes, bool incoming});

abstract interface class CallsGateway {
  Future<bool> authorize();
  Future<({bool allowed, Set<String> modes})> authorizeWithModes();
  Future<CallCapabilities> authorizeCapabilities();
  Future<CallPage> list(Json filters, String? cursor);
  Future<Json> stats(Json filters);
  Future<SimCall?> note(SimCall call, String? value);
  Future<int> create(Json body, {String? activationToken});
  Future<bool> events(Object id, List events, {String? fromNumber});
  Future<({List<SimCallLine> items, bool canManage})> listLines({
    bool all = false,
  });
  Future<SimCallLine> approveLine({
    required int agentId,
    required String toNumber,
    bool dedicated = true,
  });
  Future<({SimCallLine line, String activationToken})> activateLine(int lineId);
  Future<void> deactivateLine(int lineId);
  Future<void> revokeLine(int lineId);
  Future<IncomingDirectoryPage> fetchDirectoryPage(
    int lineId,
    String activationToken, {
    int? afterId,
    int limit = 250,
  });
  Future<void> checkSession();
}

class SimCallsRepository implements CallsGateway {
  final CallScope scope;
  final ApiClient api;
  final SecureStorageService storage;

  SimCallsRepository(this.scope, this.api, this.storage);

  String get base => 'api/v1/accounts/${scope.account}';
  String get path => '$base/sim_calls';
  String get linesPath => '$base/sim_call_lines';

  @override
  Future<void> checkSession() async {
    if (await storage.getActiveAccountId() != scope.account ||
        (await storage.getUserData())?['id'] != scope.agent ||
        Uri.parse(await storage.getBaseUrl()).origin !=
            'https://omni.message-pro.com') {
      throw StateError('Inactive workspace');
    }
  }

  Future<Response> _request(
    String route, {
    String method = 'GET',
    Json? data,
    Json? query,
    Map<String, dynamic>? headers,
  }) async {
    await checkSession();
    final response = await api.dio.request(
      route,
      data: data,
      queryParameters: query,
      options: Options(
        method: method,
        headers: headers,
        followRedirects: false,
        extra: {'sim_agent': scope.agent, 'sim_account': scope.account},
      ),
    );
    await checkSession();
    return response;
  }

  @override
  Future<bool> authorize() async => (await authorizeCapabilities()).allowed;

  @override
  Future<({bool allowed, Set<String> modes})> authorizeWithModes() async {
    final caps = await authorizeCapabilities();
    return (allowed: caps.allowed, modes: caps.modes);
  }

  @override
  Future<CallCapabilities> authorizeCapabilities() async {
    final Json profile = (await _request('api/v1/profile')).data;
    if (profile['id'] != scope.agent ||
        !(profile['accounts'] as List).any((a) => a['id'] == scope.account)) {
      throw StateError('Membership missing');
    }
    final Json workspace = (await _request(base)).data;
    final parsed = CallAccess.parseCapabilities(workspace);
    if (parsed.modes.isEmpty) {
      throw StateError('Feature disabled');
    }
    await _request(path, query: {'limit': 1});
    return (
      allowed: CallAccess.permitted(profile, scope),
      modes: parsed.modes,
      incoming: parsed.incoming,
    );
  }

  @override
  Future<CallPage> list(Json filters, String? cursor) async =>
      CallPage.fromJson(
        (await _request(
          path,
          query: {
            ...filters,
            'limit': 25,
            if (cursor != null) 'cursor': cursor,
          },
        )).data,
      );

  @override
  Future<Json> stats(Json filters) async =>
      (await _request('$path/stats', query: filters)).data;

  @override
  Future<SimCall?> note(SimCall call, String? value) async {
    if (!call.editable(scope)) throw StateError('Not owner');
    final response = await _request(
      '$path/${call.id}/feedback',
      method: 'PATCH',
      data: {'note': value},
    );
    if (response.statusCode == 204) return null;
    return SimCall.fromJson(response.data);
  }

  @override
  Future<int> create(Json body, {String? activationToken}) async =>
      (await _request(
        path,
        method: 'POST',
        data: body,
        headers: activationToken != null && activationToken.isNotEmpty
            ? {'X-Sim-Activation-Token': activationToken}
            : null,
      )).data['id'];

  @override
  Future<bool> events(Object id, List events, {String? fromNumber}) async {
    final code = (await _request(
      '$path/$id/events',
      method: 'POST',
      data: {
        'events': events,
        if (fromNumber != null && fromNumber.isNotEmpty)
          'from_number': fromNumber,
      },
    )).statusCode;
    return code == 200 || code == 204;
  }

  @override
  Future<({List<SimCallLine> items, bool canManage})> listLines({
    bool all = false,
  }) async {
    final Json data = (await _request(
      linesPath,
      query: all ? {'all': 'true'} : null,
    )).data;
    final items = (data['items'] as List)
        .cast<Map>()
        .map((e) => SimCallLine.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return (items: items, canManage: data['can_manage'] == true);
  }

  // Use current workspace membership, not cached conversation participants.
  Future<List<User>> lineAgents() async {
    final data = (await _request('$base/agents')).data;
    final payload = data is Map ? data['payload'] ?? data['data'] : data;
    final rows = payload is Map ? payload['payload'] : payload;
    if (rows is! List) throw const FormatException('Invalid agents list');
    final agents = <int, User>{};
    for (final row in rows.whereType<Map>()) {
      final agent = User.fromJson(Map<String, dynamic>.from(row));
      if (agent.id <= 0 || agent.isBot || row['confirmed'] == false) continue;
      if (agent.name.trim().isEmpty && agent.email.trim().isEmpty) continue;
      agents[agent.id] = agent;
    }
    return agents.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<SimCallLine> approveLine({
    required int agentId,
    required String toNumber,
    bool dedicated = true,
  }) async {
    final Json data = (await _request(
      linesPath,
      method: 'POST',
      data: {
        'agent_id': agentId,
        'to_number': toNumber,
        'dedicated': dedicated,
      },
    )).data;
    return SimCallLine.fromJson(data);
  }

  @override
  Future<({SimCallLine line, String activationToken})> activateLine(
    int lineId,
  ) async {
    final Json data = (await _request(
      '$linesPath/$lineId/activate',
      method: 'POST',
      data: {'consent': true},
    )).data;
    return (
      line: SimCallLine.fromJson(Map<String, dynamic>.from(data['line'])),
      activationToken: data['activation_token'].toString(),
    );
  }

  @override
  Future<void> deactivateLine(int lineId) async {
    await _request(
      '$linesPath/$lineId/deactivate',
      method: 'POST',
      data: <String, dynamic>{},
    );
  }

  @override
  Future<void> revokeLine(int lineId) async {
    await _request('$linesPath/$lineId', method: 'DELETE');
  }

  @override
  Future<IncomingDirectoryPage> fetchDirectoryPage(
    int lineId,
    String activationToken, {
    int? afterId,
    int limit = 250,
  }) async {
    final Json data = (await _request(
      '$linesPath/$lineId/directory',
      query: {
        'limit': limit.clamp(1, 500),
        if (afterId != null) 'after_id': afterId,
      },
      headers: {'X-Sim-Activation-Token': activationToken},
    )).data;
    return IncomingDirectoryPage.fromJson(data);
  }
}
