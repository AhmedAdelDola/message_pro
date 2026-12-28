typedef Json = Map<String, dynamic>;

class CallScope {
  final int account, agent;
  const CallScope(this.account, this.agent);
  String get key => 'omni:$account:$agent';
}

/// Capabilities & permissions for SIM calls in the active workspace.
class CallAccess {
  final bool allowed;
  final bool ready;
  final bool standardReady;
  final bool incomingEnabled;
  final Set<String> modes;

  const CallAccess(
    this.allowed,
    this.ready, {
    this.standardReady = false,
    this.incomingEnabled = false,
    this.modes = const {'advanced'},
  });

  bool get supportsAdvanced => modes.contains('advanced');
  bool get supportsStandard => modes.contains('standard');
  bool get supportsIncoming => incomingEnabled && modes.isNotEmpty;
  bool get canDial => allowed && supportsAdvanced && ready;
  bool get canDialStandard => allowed && supportsStandard;
  bool get hasAnyTracking =>
      (supportsAdvanced && ready) || (supportsStandard && standardReady);

  /// Parses `sim_calls_modes` and `features.sim_calls_incoming` from `GET /api/v1/accounts/:id`.
  static ({Set<String> modes, bool incoming}) parseCapabilities(
    Json workspace,
  ) {
    final features = workspace['features'];
    if (features is! Map || features['sim_calls'] != true) {
      return (modes: const {}, incoming: false);
    }
    final incoming = features['sim_calls_incoming'] == true;
    Set<String> modes;
    if (!workspace.containsKey('sim_calls_modes') ||
        workspace['sim_calls_modes'] == null) {
      modes = const {'advanced'};
    } else {
      final raw = workspace['sim_calls_modes'];
      if (raw is! List) {
        modes = const {};
      } else {
        modes = raw
            .whereType<String>()
            .map((m) => m.trim().toLowerCase())
            .where((m) => m == 'advanced' || m == 'standard' || m == 'ios_standard')
            .toSet();
      }
    }
    return (modes: modes, incoming: incoming && modes.isNotEmpty);
  }

  /// Backward-compatible helper for mode parsing only.
  static Set<String> parseModes(Json workspace) =>
      parseCapabilities(workspace).modes;

  static bool permitted(Json profile, CallScope scope) {
    if (profile['id'] != scope.agent) return false;
    final membership = (profile['accounts'] as List)
        .whereType<Map>()
        .where((a) => a['id'] == scope.account)
        .firstOrNull;
    if (membership == null) return false;
    final rules = membership['restrictions'];
    return rules == null ||
        (rules is Map && (rules['restrict_calls'] ?? false) == false);
  }
}

/// An admin-approved dedicated work line for incoming SIM calls.
class SimCallLine {
  final int id;
  final int agentId;
  final String toNumber;
  final DateTime? approvedAt;
  final DateTime? activatedAt;

  bool get isActivated => activatedAt != null;

  const SimCallLine({
    required this.id,
    required this.agentId,
    required this.toNumber,
    this.approvedAt,
    this.activatedAt,
  });

  factory SimCallLine.fromJson(Json j) => SimCallLine(
    id: (j['id'] as num).toInt(),
    agentId: (j['agent_id'] as num).toInt(),
    toNumber: j['to_number']?.toString() ?? '',
    approvedAt: j['approved_at'] != null
        ? DateTime.tryParse(j['approved_at'].toString())?.toLocal()
        : null,
    activatedAt: j['activated_at'] != null
        ? DateTime.tryParse(j['activated_at'].toString())?.toLocal()
        : null,
  );
}

/// An HMAC-SHA256 entry from `GET /sim_call_lines/:id/directory`.
class IncomingDirectoryEntry {
  final int contactId;
  final String contactToken;

  const IncomingDirectoryEntry({
    required this.contactId,
    required this.contactToken,
  });

  factory IncomingDirectoryEntry.fromJson(Json j) => IncomingDirectoryEntry(
    contactId: (j['contact_id'] as num).toInt(),
    contactToken: j['contact_token'].toString(),
  );

  Json toJson() => {'contact_id': contactId, 'contact_token': contactToken};
}

class IncomingDirectoryPage {
  final List<IncomingDirectoryEntry> items;
  final int? nextAfterId;
  final DateTime? expiresAt;

  const IncomingDirectoryPage({
    required this.items,
    this.nextAfterId,
    this.expiresAt,
  });

  factory IncomingDirectoryPage.fromJson(Json j) => IncomingDirectoryPage(
    items: (j['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (e) => IncomingDirectoryEntry.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList(),
    nextAfterId: (j['next_after_id'] as num?)?.toInt(),
    expiresAt: j['expires_at'] != null
        ? DateTime.tryParse(j['expires_at'].toString())?.toUtc()
        : null,
  );
}

/// A server-authoritative SIM call record (Outgoing or Incoming, Standard or Advanced).
class SimCall {
  final int id;
  final int agent;
  final int contact;
  final int version;
  final String? contactName;
  final String? contactPhoneNumber;
  final String? contactAvatarUrl;
  final String? agentName;

  static String? _displayText(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    return value.trim();
  }

  // Keep the original endpoints for redial and reporting.
  String? get displayCustomerNumber => contactPhoneNumber ?? customerNumber;

  final int? conversationId;
  final int? workLineId;
  final String uuid;
  final String direction;
  final String? startSource;
  final String mode;
  final String status;
  final String lifecycle;
  final String? source;
  final String? confidence;
  final String? serverOutcome;
  final String? outcomeConfidence;
  final String? callLogMatch;
  final String? reason;
  final String? note;
  final String? toNumber;
  final String? fromNumber;
  final int? duration;
  final int? observedDurationSeconds;
  final String? durationPrecision;
  final String? durationSource;
  final String? measurementIssue;
  final DateTime at;
  final DateTime? observedAt;

  bool get isIOSStandard => mode == 'ios_standard';
  bool get isStandard => mode == 'standard' || isIOSStandard;
  bool get isIncoming => direction == 'incoming';
  bool get isOutgoing => !isIncoming;
  bool get isProbable => isIncoming
      ? outcomeConfidence == 'probable'
      : (status == 'probable' || confidence == 'probable');
  bool get isConfirmed => isIncoming
      ? outcomeConfidence == 'confirmed'
      : (status == 'connected' &&
            (confidence == null || confidence == 'confirmed'));
  bool get isIncomplete => lifecycle == 'incomplete';
  bool get isFailed => lifecycle == 'failed';

  /// For outgoing: `to_number` is customer; for incoming: `from_number` is customer.
  String? get customerNumber => isIncoming ? fromNumber : toNumber;

  /// For outgoing: `from_number` is work line; for incoming: `to_number` is work line.
  String? get workLineNumber => isIncoming ? toNumber : fromNumber;

  SimCall.fromJson(Json j)
    : id = j['id'],
      agent = j['agent_id'],
      contact = j['contact_id'],
      version = j['version'] ?? 0,
      contactName = _displayText(j['contact_name']),
      contactPhoneNumber = _displayText(j['contact_phone_number']),
      contactAvatarUrl = _displayText(j['contact_avatar_url']),
      agentName = _displayText(j['agent_name']),
      conversationId = (j['conversation_id'] as num?)?.toInt(),
      workLineId = (j['work_line_id'] as num?)?.toInt(),
      uuid = j['client_call_id'],
      direction = j['direction']?.toString() ?? 'outgoing',
      startSource = j['start_source']?.toString(),
      mode = (j['mode']?.toString() ?? 'advanced'),
      status = j['connection_status']?.toString() ?? 'unknown',
      lifecycle = j['lifecycle']?.toString() ?? 'initiated',
      source = j['source']?.toString(),
      confidence = j['confidence']?.toString(),
      serverOutcome = j['outcome']?.toString(),
      outcomeConfidence = j['outcome_confidence']?.toString(),
      callLogMatch = j['call_log_match']?.toString(),
      reason = j['end_reason']?.toString(),
      note = j['note']?.toString(),
      toNumber = j['to_number']?.toString(),
      fromNumber = j['from_number']?.toString(),
      duration = (j['duration_ms'] as num?)?.toInt(),
      observedDurationSeconds = (j['observed_duration_seconds'] as num?)
          ?.toInt(),
      durationPrecision = j['duration_precision']?.toString(),
      durationSource = j['duration_source']?.toString(),
      measurementIssue = j['measurement_issue']?.toString(),
      at = DateTime.parse(j['initiated_at']).toLocal(),
      observedAt = j['observed_at'] != null
          ? DateTime.tryParse(j['observed_at'].toString())?.toLocal()
          : null;

  String? get outcome => outcomeLabel(isArabic: true);

  String? outcomeLabel({required bool isArabic}) {
    if (isIOSStandard) {
      if (reason == 'handoff_failed') return isArabic ? 'فشل البدء' : 'Failed to start';
      return isArabic ? 'محاولة اتصال • غير مؤكدة' : 'Attempt • unconfirmed';
    }
    if (isIncoming) {
      if (lifecycle == 'ringing') return isArabic ? 'يرن الآن' : 'Ringing';
      switch (serverOutcome) {
        case 'answered':
          return isArabic ? 'تم الرد' : 'Answered';
        case 'missed':
          return isArabic ? 'مكالمة فائتة' : 'Missed';
        case 'rejected':
          return isArabic ? 'مرفوضة' : 'Rejected';
        case 'blocked':
          return isArabic ? 'محظورة' : 'Blocked';
        case 'answered_elsewhere':
          return isArabic ? 'تم الرد بجهاز آخر' : 'Answered elsewhere';
      }
      if (status == 'connected' || status == 'probable') {
        return isArabic ? 'تم الرد' : 'Answered';
      }
      return isArabic ? 'غير مؤكدة' : 'Unconfirmed';
    }

    if (status == 'connected' || status == 'probable') {
      return isArabic ? 'تم الرد' : 'Answered';
    }
    if (reason == 'busy_signal') return isArabic ? 'مشغول' : 'Busy';
    if (reason == 'no_answer') return isArabic ? 'لم يتم الرد' : 'No answer';
    if (reason == 'local_cancelled' || reason == 'cancelled') {
      return isArabic ? 'تم الإلغاء' : 'Cancelled';
    }
    if (reason == 'handoff_failed' || lifecycle == 'failed') {
      return isArabic ? 'فشل البدء' : 'Failed to start';
    }
    if (lifecycle == 'initiated' || lifecycle == 'handed_off') {
      return isArabic ? 'قيد الانتظار' : 'Pending';
    }
    return isArabic ? 'غير مؤكدة' : 'Unconfirmed';
  }

  String? confidenceLabel({required bool isArabic}) {
    final value = isIncoming ? (outcomeConfidence ?? confidence) : confidence;
    if (value == null) return null;
    switch (value) {
      case 'confirmed':
        return isArabic ? 'مؤكد' : 'Confirmed';
      case 'probable':
        return isArabic ? 'مرجّح' : 'Probable';
      default:
        return isArabic ? 'غير معروف' : 'Unknown';
    }
  }

  /// Duration text keeping Advanced (ms) and Standard (seconds) strictly distinct.
  String? get formattedDuration {
    if (isIOSStandard) return null;
    if (isStandard) {
      final sec = observedDurationSeconds;
      if (sec == null) return null;
      final m = sec ~/ 60;
      final s = (sec % 60).toString().padLeft(2, '0');
      return sec > 0 ? '~$m:$s' : '$m:$s';
    }
    final ms = duration;
    if (ms == null) return null;
    final totalSec = ms ~/ 1000;
    return '${totalSec ~/ 60}:${(totalSec % 60).toString().padLeft(2, '0')}';
  }

  bool editable(CallScope scope) => agent == scope.agent;
}

class CallPage {
  final List<SimCall> items;
  final String? cursor;
  CallPage.fromJson(Json j)
    : items = (j['items'] as List).map((e) => SimCall.fromJson(e)).toList(),
      cursor = j['next_cursor']?.toString();
}
