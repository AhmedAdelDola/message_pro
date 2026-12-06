import 'dart:async';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';

/// Small, privacy-safe breadcrumbs for diagnosing crashes and ANRs.
/// Never pass message text, phone numbers, or customer identifiers here.
class AppDiagnosticsService {
  AppDiagnosticsService._();

  static void log(String event) {
    unawaited(_logSafely(event));
  }

  static Future<void> _logSafely(String event) async {
    try {
      await FirebaseCrashlytics.instance.log(event);
    } catch (_) {
      // Diagnostics must never interrupt a user action.
    }
  }
}
