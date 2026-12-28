import 'dart:async';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../../data/models/sim_call.dart';
import '../../data/repositories/sim_calls_repository.dart';
import 'advanced_dialer.dart';
import 'sim_sync.dart';

/// A work attempt can exist before the server enables ios_standard.
/// No CallKit observation is sufficient to establish the customer's identity.
class IOSStandard extends NoopWorkDialer {
  static const channel = MethodChannel('message_pro/ios_standard');
  final CallScope scope;
  final CallsGateway api;
  const IOSStandard(this.scope, this.api);
  static final _nextProbe = <String, DateTime>{};

  static String? canonical(String input) {
    var number = input.trim().replaceAll(RegExp(r'[\s()\-]'), '');
    if (number.startsWith('00')) number = '+${number.substring(2)}';
    if (RegExp(r'^01[0125]\d{8}$').hasMatch(number)) number = '+2$number';
    if (RegExp(r'^201[0125]\d{8}$').hasMatch(number)) number = '+$number';
    return RegExp(r'^\+[1-9]\d{1,14}$').hasMatch(number) ? number : null;
  }

  Future<T?> _invoke<T>(String op, [Json data = const {}]) =>
      channel.invokeMethod<T>(op, {'owner': scope.key, ...data});
  Future<List<Json>> _rows(String op) async {
    final rows = await _invoke<List>(op) ?? [];
    return rows.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  @override
  Future<bool> start(
    int contact,
    String phone, {
    int? conversationId,
    String origin = 'work_button',
    bool Function()? stillVisible,
  }) async {
    final number = canonical(phone);
    if (number == null || contact <= 0) {
      throw const FormatException('international number required');
    }
    if (!await api.authorize()) throw StateError('Access denied');
    await api.checkSession();
    if (stillVisible != null && !stillVisible()) return false;
    final body = <String, dynamic>{
      'client_call_id': const Uuid().v4(),
      'contact_id': contact,
      if (conversationId != null && conversationId > 0)
        'conversation_id': conversationId,
      'platform': 'ios',
      'mode': 'ios_standard',
      'direction': 'outgoing',
      'origin': origin,
      'to_number': number,
      'from_number': null,
      'initiated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final opened = await _invoke<bool>('start', {'body': body}) ?? false;
    unawaited(retry());
    return opened;
  }

  Future<List<Json>> diagnostics() async {
    await api.checkSession();
    final rows = await _rows('diagnostics');
    await api.checkSession();
    return rows;
  }

  Future<void> clearDiagnostics() async {
    await api.checkSession();
    await _invoke<bool>('clearDiagnostics');
  }

  Future<bool> retry({bool force = false}) async {
    if (force) _nextProbe.remove(scope.key);
    try {
      return await SimSync(api, this, scope.key).flush();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<Json>> pending() async {
    final now = DateTime.now();
    if (_nextProbe[scope.key]?.isAfter(now) == true) return [];
    final rows = await _rows('pending');
    if (rows.isEmpty) return [];
    _nextProbe[scope.key] = now.add(const Duration(seconds: 30));
    final caps = await api.authorizeWithModes();
    if (!caps.modes.contains('ios_standard')) return [];
    return rows
        .where((r) => caps.allowed || r['server'] != null || r['sent'] == true)
        .toList();
  }

  @override
  Future<void> mark(String id, String action, [int? server]) async {
    await api.checkSession();
    if (await _invoke<bool>('mark', {
          'id': id,
          'action': action,
          if (server != null) 'server': server,
        }) !=
        true) {
      throw StateError('Attempt unavailable');
    }
  }
}
