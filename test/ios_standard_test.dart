import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/sim_call.dart';
import 'package:message_pro/logic/calls/ios_standard.dart';
import 'sim_calls_test.dart' show FakeApi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const scope = CallScope(10, 5);
  late FakeApi api;
  late IOSStandard ios;
  late Map<String, Json> pending;
  int starts = 0;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    starts = 0;
    pending = {};
    api = FakeApi();
    ios = IOSStandard(scope, api);
    messenger.setMockMethodCallHandler(IOSStandard.channel, (call) async {
      final a = call.arguments as Map;
      final owner = a['owner'] as String;
      final row = pending[owner];
      switch (call.method) {
        case 'start':
          starts++;
          pending[owner] = {
            'body': a['body'],
            'events': [
              {
                'event_id': 'stable',
                'kind': 'ios_handoff_result',
                'result': 'accepted',
                'seq': 1,
              },
            ],
            'done': true,
          };
          return true;
        case 'pending':
          return [if (row != null) row];
        case 'mark':
          expect(a['id'], row!['body']['client_call_id']);
          if (a['action'] == 'sent') row['sent'] = true;
          if (a['action'] == 'saved') row['server'] = a['server'];
          if (a['action'] == 'ack') pending.remove(owner);
          return true;
      }
      throw StateError(call.method);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(IOSStandard.channel, null));
  test('Canonical E.164 numbers only, no service codes or extensions', () {
    expect(IOSStandard.canonical('010 0000 0000'), '+201000000000');
    expect(IOSStandard.canonical('00 1 (202) 555-0142'), '+12025550142');
    for (final bad in [
      '*123#',
      '+123,9',
      '+123;2',
      'abc',
      '+1234567891234567',
    ]) {
      expect(IOSStandard.canonical(bad), isNull);
    }
  });
  test(
    'No writes before enablement, isolated queue, stable event after offline recovery',
    () async {
      await ios.start(4, '+12025550142', conversationId: 19);
      await ios.retry(force: true);
      expect(api.creates, 0);
      final body = pending[scope.key]!['body'] as Map;
      expect(body['mode'], 'ios_standard');
      expect(body['platform'], 'ios');
      expect(body['to_number'], '+12025550142');
      expect(body['conversation_id'], 19);
      expect(body['from_number'], isNull);
      expect(body['client_call_id'], hasLength(36));
      api.modes = {'ios_standard'};
      await IOSStandard(const CallScope(11, 5), api).retry(force: true);
      expect(api.creates, 0);
      api.failEventsStatus = 503;
      await ios.retry(force: true);
      expect(api.creates, 1);
      expect(api.createBodies.single, body);
      api.failEventsStatus = null;
      await ios.retry(force: true);
      expect(api.ids, [71]);
      expect(api.creates, 1);
      expect(pending, isEmpty);
      expect(starts, 1);
    },
  );
  test('Session change or departed route cannot open Phone', () async {
    expect(
      await ios.start(4, '+12025550142', stillVisible: () => false),
      isFalse,
    );
    api.valid = false;
    await expectLater(ios.start(4, '+12025550142'), throwsStateError);
    expect(starts, 0);
  });
  test('No answer or duration inferred from handoff', () {
    final call = SimCall.fromJson({
      'id': 2,
      'agent_id': 5,
      'contact_id': 4,
      'client_call_id': 'test',
      'mode': 'ios_standard',
      'initiated_at': '2026-12-28T00:00:00Z',
      'observed_duration_seconds': 0,
      'end_reason': 'no_answer',
    });
    expect(call.outcomeLabel(isArabic: false), 'Attempt • unconfirmed');
    expect(call.formattedDuration, isNull);
    expect(
      CallAccess.parseCapabilities({
        'features': {'sim_calls': true},
        'sim_calls_modes': ['ios_standard'],
      }).modes,
      {'ios_standard'},
    );
  });
}
