import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/sim_call.dart';
import 'package:message_pro/data/repositories/sim_calls_repository.dart';
import 'package:message_pro/logic/calls/advanced_dialer.dart';
import 'package:message_pro/logic/calls/calls_cubit.dart';
import 'package:message_pro/logic/calls/sim_incoming_service.dart';
import 'package:message_pro/logic/calls/sim_sync.dart';

class MemoryQueue implements AttemptQueue {
  final Json row;
  bool removed = false;
  bool blocked = false;
  MemoryQueue([Json? initial])
    : row =
          initial ??
          {
            'body': {'client_call_id': 'immutable', 'mode': 'advanced'},
            'events': [
              {'event_id': 'stable'},
            ],
            'done': true,
          };
  @override
  Future<List<Json>> pending() async => (removed || blocked) ? [] : [row];
  @override
  Future<void> mark(String id, String action, [int? server]) async {
    if (action == 'ack') removed = true;
    if (action == 'sent') row['sent'] = true;
    if (action == 'saved') row['server'] = server;
    if (action == 'block') blocked = true;
  }
}

class FakeDialer implements WorkDialer {
  @override
  Future<bool> ready() async => true;
  @override
  Future<void> setup() async {}
  @override
  Future<bool> start(int contact, String phone) async => true;
}

class FakeApi implements CallsGateway {
  bool valid = true;
  bool lose = false;
  int? failEventsStatus;
  int creates = 0;
  final List<Object> ids = [];
  final List<String?> fromNumbers = [];
  final List<String?> createTokens = [];
  final List<Json> createBodies = [];
  final List<Json> capturedQueries = [];
  List<SimCall> listItems = [];
  String? nextCursor;
  Json statsPayload = {};
  Set<String> modes = const {'advanced', 'standard'};
  bool incoming = true;

  @override
  Future<void> checkSession() async {
    if (!valid) throw StateError('session');
  }

  @override
  Future<bool> authorize() async => true;

  @override
  Future<({bool allowed, Set<String> modes})> authorizeWithModes() async =>
      (allowed: true, modes: modes);

  @override
  Future<CallCapabilities> authorizeCapabilities() async =>
      (allowed: true, modes: modes, incoming: incoming);

  @override
  Future<CallPage> list(Json filters, String? cursor) async {
    capturedQueries.add(Map<String, dynamic>.from(filters));
    return CallPage.fromJson({
      'items': listItems
          .map(
            (c) => {
              'id': c.id,
              'agent_id': c.agent,
              'contact_id': c.contact,
              'contact_name': c.contactName,
              'contact_phone_number': c.contactPhoneNumber,
              'contact_avatar_url': c.contactAvatarUrl,
              'agent_name': c.agentName,
              'client_call_id': c.uuid,
              'direction': c.direction,
              'mode': c.mode,
              'connection_status': c.status,
              'lifecycle': c.lifecycle,
              'end_reason': c.reason,
              'outcome': c.serverOutcome,
              'outcome_confidence': c.outcomeConfidence,
              'duration_ms': c.duration,
              'observed_duration_seconds': c.observedDurationSeconds,
              'measurement_issue': c.measurementIssue,
              'confidence': c.confidence,
              'version': c.version,
              'initiated_at': c.at.toUtc().toIso8601String(),
            },
          )
          .toList(),
      'next_cursor': nextCursor,
    });
  }

  @override
  Future<Json> stats(Json filters) async => statsPayload;

  @override
  Future<int> create(Json body, {String? activationToken}) async {
    creates++;
    createTokens.add(activationToken);
    createBodies.add(Map<String, dynamic>.from(body));
    if (lose) throw StateError('offline');
    return 71;
  }

  @override
  Future<bool> events(Object id, List events, {String? fromNumber}) async {
    if (failEventsStatus != null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/events'),
        response: Response(
          requestOptions: RequestOptions(path: '/events'),
          statusCode: failEventsStatus,
        ),
      );
    }
    ids.add(id);
    fromNumbers.add(fromNumber);
    expect(events.single['event_id'], 'stable');
    return true;
  }

  @override
  Future<({List<SimCallLine> items, bool canManage})> listLines({
    bool all = false,
  }) => throw UnimplementedError();

  @override
  Future<SimCallLine> approveLine({
    required int agentId,
    required String toNumber,
    bool dedicated = true,
  }) => throw UnimplementedError();

  @override
  Future<({SimCallLine line, String activationToken})> activateLine(
    int lineId,
  ) => throw UnimplementedError();

  @override
  Future<void> deactivateLine(int lineId) => throw UnimplementedError();

  @override
  Future<void> revokeLine(int lineId) => throw UnimplementedError();

  @override
  Future<IncomingDirectoryPage> fetchDirectoryPage(
    int lineId,
    String activationToken, {
    int? afterId,
    int limit = 250,
  }) => throw UnimplementedError();

  @override
  Future<SimCall> note(SimCall call, String? value) =>
      throw UnimplementedError();
}

SimCall _sampleCall({
  required int id,
  String direction = 'outgoing',
  String mode = 'advanced',
  String status = 'connected',
  String lifecycle = 'ended',
  String? reason = 'local',
  String? serverOutcome,
  String? outcomeConfidence,
  String? confidence,
  String? issue,
  String? fromNumber,
  String? toNumber,
  int? durationMs,
  int? observedSeconds,
  Json display = const {},
  int version = 1,
}) => SimCall.fromJson({
  ...display,
  'id': id,
  'agent_id': 5,
  'contact_id': 4,
  'client_call_id': 'uuid-$id',
  'direction': direction,
  'mode': mode,
  'connection_status': status,
  'lifecycle': lifecycle,
  'end_reason': reason,
  'outcome': serverOutcome,
  'outcome_confidence': outcomeConfidence,
  'confidence': confidence,
  'measurement_issue': issue,
  'from_number': fromNumber,
  'to_number': toNumber,
  'duration_ms': durationMs,
  'observed_duration_seconds': observedSeconds,
  'version': version,
  'initiated_at': '2026-12-23T12:00:00Z',
});

void main() {
  test('parseCapabilities covers incoming flag, modes, legacy, and empty', () {
    final both = CallAccess.parseCapabilities({
      'features': {'sim_calls': true, 'sim_calls_incoming': true},
      'sim_calls_modes': ['advanced', 'standard'],
    });
    expect(both.modes, {'advanced', 'standard'});
    expect(both.incoming, isTrue);

    final noIncoming = CallAccess.parseCapabilities({
      'features': {'sim_calls': true},
      'sim_calls_modes': ['advanced'],
    });
    expect(noIncoming.modes, {'advanced'});
    expect(noIncoming.incoming, isFalse);

    final legacy = CallAccess.parseCapabilities({
      'features': {'sim_calls': true},
    });
    expect(legacy.modes, {'advanced'});
    expect(legacy.incoming, isFalse);

    final emptyModes = CallAccess.parseCapabilities({
      'features': {'sim_calls': true, 'sim_calls_incoming': true},
      'sim_calls_modes': [],
    });
    expect(emptyModes.modes, isEmpty);
    expect(emptyModes.incoming, isFalse);
  });

  test('workspace and employee restrictions gate outgoing calls only', () {
    const scope = CallScope(10, 5);
    final p = {
      'id': 5,
      'accounts': [
        {
          'id': 10,
          'restrictions': {'restrict_calls': true},
        },
      ],
    };
    expect(CallAccess.permitted(p, scope), isFalse);
    expect(
      CallAccess.permitted({
        'id': 5,
        'accounts': [
          {'id': 10},
        ],
      }, scope),
      isTrue,
    );
  });

  test('HMAC-SHA256 local matching requires unique E.164 match', () {
    const token = 'test-activation-token-utf8';
    const e164 = '+201012345678';
    final digest = Hmac(
      sha256,
      utf8.encode(token),
    ).convert(utf8.encode(e164)).toString();
    final unique = [
      IncomingDirectoryEntry(contactId: 42, contactToken: digest),
    ];
    final dup = [
      IncomingDirectoryEntry(contactId: 42, contactToken: digest),
      IncomingDirectoryEntry(contactId: 43, contactToken: digest),
    ];

    expect(
      SimIncomingService.matchCaller(
        activationToken: token,
        canonicalE164: e164,
        directory: unique,
      )?.contactId,
      42,
    );
    expect(
      SimIncomingService.matchCaller(
        activationToken: token,
        canonicalE164: e164,
        directory: dup,
      ),
      isNull,
    );
    expect(
      SimIncomingService.matchCaller(
        activationToken: token,
        canonicalE164: '01012345678',
        directory: unique,
      ),
      isNull,
    );
    expect(
      SimIncomingService.matchCaller(
        activationToken: 'wrong-token',
        canonicalE164: e164,
        directory: unique,
      ),
      isNull,
    );
  });

  test('Incoming SimCall reverses customer/work numbers and exposes outcome/confidence', () {
    final missed = _sampleCall(
      id: 10,
      direction: 'incoming',
      mode: 'advanced',
      status: 'unknown',
      serverOutcome: 'missed',
      outcomeConfidence: 'confirmed',
      fromNumber: '+12025550142',
      toNumber: '+12025550141',
    );
    expect(missed.isIncoming, isTrue);
    expect(missed.customerNumber, '+12025550142');
    expect(missed.workLineNumber, '+12025550141');
    expect(missed.outcomeLabel(isArabic: true), 'مكالمة فائتة');
    expect(missed.outcomeLabel(isArabic: false), 'Missed');
    expect(missed.confidenceLabel(isArabic: false), 'Confirmed');

    final blocked = _sampleCall(
      id: 11,
      direction: 'incoming',
      mode: 'standard',
      status: 'unknown',
      serverOutcome: 'blocked',
      outcomeConfidence: 'probable',
      observedSeconds: 0,
    );
    expect(blocked.outcomeLabel(isArabic: true), 'محظورة');
    expect(blocked.confidenceLabel(isArabic: true), 'مرجّح');

    final elsewhere = _sampleCall(
      id: 12,
      direction: 'incoming',
      mode: 'standard',
      status: 'unknown',
      serverOutcome: 'answered_elsewhere',
      outcomeConfidence: 'probable',
    );
    expect(elsewhere.outcomeLabel(isArabic: false), 'Answered elsewhere');
  });

  test('Incoming SimSync sends X-Sim-Activation-Token on create only and strips numbers', () async {
    final api = FakeApi();
    final queue = MemoryQueue({
      'body': {
        'client_call_id': 'inc-1',
        'direction': 'incoming',
        'origin': 'work_line',
        'work_line_id': 27,
        'contact_id': 452,
        'contact_token': 'abc',
        'platform': 'android',
        'mode': 'standard',
        'from_number': '+12025550142',
        'to_number': '+12025550141',
      },
      'activation_token': 'secret-tok',
      'events': [
        {'event_id': 'stable'},
      ],
      'done': true,
    });
    await SimSync(api, queue, 'omni:10:5').flush();
    expect(api.creates, 1);
    expect(api.createTokens, ['secret-tok']);
    expect(api.createBodies.single.containsKey('from_number'), isFalse);
    expect(api.createBodies.single.containsKey('to_number'), isFalse);
    expect(api.ids, [71]);
    expect(api.fromNumbers, [null]);
    expect(queue.removed, isTrue);
  });

  test('Standard and Advanced outgoing outcomes & durations remain distinct', () {
    final adv = _sampleCall(
      id: 1,
      mode: 'advanced',
      status: 'connected',
      confidence: 'confirmed',
      durationMs: 21491,
    );
    expect(adv.outcome, 'تم الرد');
    expect(adv.formattedDuration, '0:21');
    expect(adv.isConfirmed, isTrue);

    final stdProb = _sampleCall(
      id: 2,
      mode: 'standard',
      status: 'probable',
      confidence: 'probable',
      observedSeconds: 10,
    );
    expect(stdProb.outcome, 'تم الرد');
    expect(stdProb.formattedDuration, '~0:10');
    expect(stdProb.isProbable, isTrue);
    expect(stdProb.duration, isNull);
  });

  test('204 after a lost creation response uses UUID without a second create', () async {
    final api = FakeApi()..lose = true;
    final queue = MemoryQueue();
    final sync = SimSync(api, queue, 'a');
    await expectLater(sync.flush(), throwsStateError);
    expect(queue.removed, isFalse);
    await sync.flush();
    expect(api.creates, 1);
    expect(api.ids, ['immutable']);
    expect(queue.removed, isTrue);
  });

  test('409 and 422 block the outbox entry without infinite retries', () async {
    for (final code in [409, 422]) {
      final api = FakeApi()..failEventsStatus = code;
      final queue = MemoryQueue({
        'body': {'client_call_id': 'err-$code', 'mode': 'standard'},
        'events': [
          {'event_id': 'stable'},
        ],
        'server': 99,
        'done': true,
      });
      await SimSync(api, queue, 'err-$code').flush();
      expect(queue.blocked, isTrue);
      expect(queue.removed, isFalse);
    }
  });

  test('Refresh and pagination replace display data at equal version', () async {
    final api = FakeApi();
    final cubit = CallsCubit(
      api,
      FakeDialer(),
      SimSync(api, MemoryQueue(), 'omni:10:5'),
      const CallScope(10, 5),
      4,
    );
    addTearDown(cubit.close);
    for (final more in [false, true]) {
      api.listItems = [
        _sampleCall(id: 1, display: {
          'contact_name': 'First',
          'contact_avatar_url': 'https://example.org/old.png',
        }),
      ];
      await cubit.refresh();
      expect(cubit.state.calls.single.contactName, 'First');
      api.listItems = [
        _sampleCall(id: 1, display: {
          'contact_name': 'Updated',
          'agent_name': 'Owner',
          'contact_phone_number': '+12025550142',
          'contact_avatar_url': null,
        }),
      ];
      await cubit.refresh(more: more);
      final updated = cubit.state.calls.single;
      expect(updated.contactName, 'Updated');
      expect(updated.agentName, 'Owner');
      expect(updated.displayCustomerNumber, '+12025550142');
      expect(updated.contactAvatarUrl, isNull);
    }
  });

  test('CallsCubit is server-only, populates incoming capability, and deduplicates pagination', () async {
    final api = FakeApi();
    final queue = MemoryQueue();
    final cubit = CallsCubit(
      api,
      FakeDialer(),
      SimSync(api, queue, 'omni:10:5'),
      const CallScope(10, 5),
      null,
    );
    api.listItems = [_sampleCall(id: 1, mode: 'advanced')];
    api.statsPayload = {'attempts_count': 1, 'outgoing_count': 1};
    await cubit.refresh();

    expect(api.capturedQueries.single.containsKey('mode'), isFalse);
    expect(cubit.state.access?.supportsIncoming, isTrue);
    expect(cubit.state.calls.map((c) => c.id), [1]);

    api.listItems = [
      _sampleCall(id: 1, mode: 'standard', version: 2),
      _sampleCall(id: 2, direction: 'incoming', mode: 'standard', version: 1),
    ];
    await cubit.refresh(more: true);
    expect(cubit.state.calls.map((c) => c.id).toSet(), {1, 2});
    expect(cubit.state.calls.firstWhere((c) => c.id == 1).version, 2);
    await cubit.close();
  });
}
