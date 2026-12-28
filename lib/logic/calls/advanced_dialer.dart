import 'call_settings_status.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../../data/models/sim_call.dart';

abstract interface class WorkDialer {
  Future<bool> ready();
  Future<void> setup();
  Future<bool> start(int contact, String phone);
}

abstract interface class AttemptQueue {
  Future<List<Json>> pending();
  Future<void> mark(String id, String action, [int? server]);
}

/// Safe no-op implementation used on iOS, Web, or Android < API 29 so that
/// server-authoritative call history, filters, stats, and notes always work
/// without invoking unsupported platform channels.
class NoopWorkDialer implements WorkDialer, AttemptQueue {
  const NoopWorkDialer();

  @override
  Future<bool> ready() async => false;

  @override
  Future<void> setup() async {}

  @override
  Future<bool> start(int contact, String phone) async => false;

  @override
  Future<List<Json>> pending() async => const [];

  @override
  Future<void> mark(String id, String action, [int? server]) async {}
}

class AndroidDialer implements WorkDialer, AttemptQueue {
  static const channel = MethodChannel('message_pro/sim_calls');
  final CallScope scope;
  AndroidDialer(this.scope);
  Future<T?> _invoke<T>(String action, [Json args = const {}]) =>
      channel.invokeMethod<T>(action, {'owner': scope.key, ...args});

  Future<CallSettingsStatus> settingsStatus() async {
    try {
      return CallSettingsStatus(
        await _invoke<Map>('settingsStatus') ?? const {},
      );
    } on MissingPluginException {
      return CallSettingsStatus(const {});
    }
  }

  Future<void> openAppSettings() async {
    await _invoke('openAppSettings');
  }

  Future<void> requestDialerRole() async {
    await _invoke('requestDialerRole');
  }

  Future<void> openIncomingChannel() async {
    await _invoke('openIncomingChannel');
  }

  Future<void> openFullScreenSettings() async {
    await _invoke('openFullScreenSettings');
  }

  Future<void> openNotifications() async {
    await _invoke('openNotifications');
  }

  Future<void> testProximity() async {
    await _invoke('testProximity');
  }

  Future<void> openSoundSettings() async {
    await _invoke('openSoundSettings');
  }

  Future<void> openDefaultApps() async {
    await _invoke('openDefaultApps');
  }

  Future<({bool native, bool callLog, int apiLevel})> capabilities() async {
    try {
      final map = await _invoke<Map>('capabilities');
      if (map == null) {
        return (native: false, callLog: false, apiLevel: 0);
      }
      return (
        native: map['native'] == true,
        callLog: map['callLog'] == true,
        apiLevel: (map['apiLevel'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return (native: false, callLog: false, apiLevel: 0);
    }
  }

  @override
  Future<bool> ready() async => await _invoke<bool>('ready') ?? false;
  @override
  Future<void> setup() async {
    await _invoke('setup');
  }

  @override
  Future<bool> start(
    int contact,
    String phone, {
    int? conversationId,
    bool allowStandard = false,
    bool allowAdvanced = true,
    String origin = 'work_button',
  }) async {
    final id = const Uuid().v4();
    final body = {
      'client_call_id': id,
      'contact_id': contact,
      if (conversationId != null) 'conversation_id': conversationId,
      'from_number': null,
      'origin': origin,
      'platform': 'android',
      'initiated_at': DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch,
        isUtc: true,
      ).toIso8601String(),
    };
    return await _invoke<bool>('start', {
          'id': id,
          'number': phone,
          'body': jsonEncode(body),
          'allowStandard': allowStandard,
          'allowAdvanced': allowAdvanced,
        }) ??
        false;
  }

  @override
  Future<List<Json>> pending() async =>
      (jsonDecode((await _invoke<String>('pending'))!) as List).cast<Json>();
  Future<void> requestLineNumber() async {
    await _invoke("linePermission");
  }

  Future<bool> standardEnabled() async =>
      await _invoke<bool>('standardEnabled') ?? false;
  Future<bool> setStandard(bool enable) async =>
      await _invoke<bool>('setStandard', {'enable': enable}) ?? false;
  Future<bool> isDefault() async => await _invoke<bool>('isDefault') ?? false;
  Future<bool> phoneAccess() async =>
      await _invoke<bool>('phoneAccess') ?? false;
  Future<String?> lineSummary() => _invoke<String>('lineSummary');
  Future<String?> chooseLine() => _invoke<String>('chooseLine');
  Future<bool> dialDirect(String phone) async =>
      await _invoke<bool>('dialDirect', {'number': phone}) ?? false;
  Future<void> configureIncoming({
    required int lineId,
    required String lineNumber,
    required String activationToken,
    required String activatedAt,
    required String expiresAt,
    required bool allowAdvanced,
    required bool allowStandard,
    required List<Json> directory,
  }) async {
    await _invoke('configureIncoming', {
      'config': jsonEncode({
        'disclosure_version': 2,
        'line_id': lineId,
        'line_number': lineNumber,
        'activation_token': activationToken,
        'activated_at': activatedAt,
        'expires_at': expiresAt,
        'allow_advanced': allowAdvanced,
        'allow_standard': allowStandard,
        'directory': directory,
      }),
    });
  }

  Future<void> clearIncoming() async {
    await _invoke('clearIncoming');
  }

  Future<bool> incomingStandardEnabled() async =>
      await _invoke<bool>('incomingStandardEnabled') ?? false;

  Future<bool> setIncomingStandard(bool enable) async =>
      await _invoke<bool>('setIncomingStandard', {'enable': enable}) ?? false;

  Future<int> scanIncomingLog() async =>
      await _invoke<int>('scanIncomingLog') ?? 0;

  @override
  Future<void> mark(String id, String action, [int? server]) async {
    await _invoke(action, {'id': id, 'server': server});
  }
}
