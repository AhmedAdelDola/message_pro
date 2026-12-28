import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../data/models/sim_call.dart';
import '../../data/repositories/sim_calls_repository.dart';
import 'advanced_dialer.dart';

class IncomingActivationState {
  final int lineId;
  final String lineNumber;
  final String activationToken;
  final DateTime activatedAt;
  final DateTime? directoryExpiresAt;
  final List<IncomingDirectoryEntry> directory;

  const IncomingActivationState({
    required this.lineId,
    required this.lineNumber,
    required this.activationToken,
    required this.activatedAt,
    this.directoryExpiresAt,
    this.directory = const [],
  });

  bool get isDirectoryFresh =>
      directoryExpiresAt != null &&
      DateTime.now().toUtc().isBefore(directoryExpiresAt!);

  Json toJson() => {
    'disclosure_version': 2,
    'line_id': lineId,
    'line_number': lineNumber,
    'activation_token': activationToken,
    'activated_at': activatedAt.toUtc().toIso8601String(),
    if (directoryExpiresAt != null)
      'directory_expires_at': directoryExpiresAt!.toUtc().toIso8601String(),
    'directory': directory.map((e) => e.toJson()).toList(),
  };

  factory IncomingActivationState.fromJson(Json j) => IncomingActivationState(
    lineId: (j['line_id'] as num).toInt(),
    lineNumber: j['line_number'].toString(),
    activationToken: j['activation_token'].toString(),
    activatedAt: DateTime.parse(j['activated_at'].toString()).toUtc(),
    directoryExpiresAt: j['directory_expires_at'] != null
        ? DateTime.tryParse(j['directory_expires_at'].toString())?.toUtc()
        : null,
    directory: (j['directory'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => IncomingDirectoryEntry.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(),
  );
}

/// Manages incoming work line activation token, 15-minute HMAC directory cache,
/// local caller matching, and syncing config to Android native.
/// Strictly isolated per [CallScope] (`account:agent`).
class SimIncomingService {
  static const _storagePrefix = 'sim_incoming_state:';
  final FlutterSecureStorage _storage;

  SimIncomingService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  String _key(CallScope scope) => '$_storagePrefix${scope.key}';

  Future<IncomingActivationState?> load(CallScope scope) async {
    try {
      final raw = await _storage.read(key: _key(scope));
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw) as Json;
      if (data['disclosure_version'] != 2) return null;
      return IncomingActivationState.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(CallScope scope, IncomingActivationState state) async {
    await _storage.write(key: _key(scope), value: jsonEncode(state.toJson()));
  }

  Future<void> clear(CallScope scope, {AndroidDialer? dialer}) async {
    await dialer?.clearIncoming();
    await _storage.delete(key: _key(scope));
  }

  /// Computes HMAC-SHA256 using UTF-8 bytes of [activationToken] (as raw text, NOT hex-decoded)
  /// over UTF-8 bytes of [canonicalE164] (including leading `+`).
  /// Returns the entry ONLY when there is a single unique match.
  static IncomingDirectoryEntry? matchCaller({
    required String activationToken,
    required String canonicalE164,
    required List<IncomingDirectoryEntry> directory,
  }) {
    if (activationToken.isEmpty ||
        !RegExp(r'^\+[1-9][0-9]{1,14}$').hasMatch(canonicalE164) ||
        directory.isEmpty) {
      return null;
    }
    final key = utf8.encode(activationToken);
    final digest = Hmac(
      sha256,
      key,
    ).convert(utf8.encode(canonicalE164)).toString();
    IncomingDirectoryEntry? match;
    var count = 0;
    for (final entry in directory) {
      if (entry.contactToken == digest) {
        match = entry;
        count++;
        if (count > 1) return null;
      }
    }
    return count == 1 ? match : null;
  }

  /// Pages through `GET /sim_call_lines/:id/directory` and persists the snapshot
  /// with its server `expires_at`. Optionally pushes config + directory to Android native.
  Future<IncomingActivationState> refreshDirectory({
    required CallScope scope,
    required CallsGateway api,
    required IncomingActivationState current,
    required Set<String> modes,
    AndroidDialer? dialer,
  }) async {
    final allEntries = <IncomingDirectoryEntry>[];
    int? afterId;
    DateTime? expiresAt;
    while (true) {
      final page = await api.fetchDirectoryPage(
        current.lineId,
        current.activationToken,
        afterId: afterId,
      );
      allEntries.addAll(page.items);
      expiresAt ??= page.expiresAt;
      if (page.nextAfterId == null || page.items.isEmpty) break;
      afterId = page.nextAfterId;
    }
    final updated = IncomingActivationState(
      lineId: current.lineId,
      lineNumber: current.lineNumber,
      activationToken: current.activationToken,
      activatedAt: current.activatedAt,
      directoryExpiresAt:
          expiresAt ?? DateTime.now().toUtc().add(const Duration(minutes: 15)),
      directory: allEntries,
    );
    await save(scope, updated);
    if (dialer != null) {
      await pushToNative(dialer: dialer, state: updated, modes: modes);
    }
    return updated;
  }

  Future<void> pushToNative({
    required AndroidDialer dialer,
    required IncomingActivationState state,
    required Set<String> modes,
  }) async {
    final expiresAt =
        state.directoryExpiresAt ??
        DateTime.now().toUtc().add(const Duration(minutes: 15));
    await dialer.configureIncoming(
      lineId: state.lineId,
      lineNumber: state.lineNumber,
      activationToken: state.activationToken,
      activatedAt: state.activatedAt.toUtc().toIso8601String(),
      expiresAt: expiresAt.toUtc().toIso8601String(),
      allowAdvanced: modes.contains('advanced'),
      allowStandard: modes.contains('standard'),
      directory: state.directory.map((e) => e.toJson()).toList(),
    );
  }
}
