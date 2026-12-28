import '../../../../data/models/sim_call.dart';

String durationText(num? ms) {
  if (ms == null) return '—';
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

String secondsText(num? seconds) {
  if (seconds == null) return '—';
  final s = seconds.round();
  return '~${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

bool looksLikePhoneNumber(String value) {
  final cleaned = value.trim();
  if (cleaned.isEmpty) return false;
  if (!RegExp(r'^\+?[\d\s\-\(\)]+$').hasMatch(cleaned)) return false;
  final digits = cleaned.replaceAll(RegExp(r'\D'), '');
  return digits.length >= 6;
}

String formatPhoneNumber(String? value, {bool isArabic = true}) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return isArabic ? 'غير متاح' : 'Unavailable';
  }
  final digitsOnly = trimmed.replaceAll(RegExp(r'[\s\-\(\)]'), '');

  // Egypt E.164
  final egIntl = RegExp(
    r'^\+20(1[0125])(\d{4})(\d{4})$',
  ).firstMatch(digitsOnly);
  if (egIntl != null) {
    return '+20 ${egIntl.group(1)} ${egIntl.group(2)} ${egIntl.group(3)}';
  }
  // Egypt without +
  final egNoPlus = RegExp(
    r'^20(1[0125])(\d{4})(\d{4})$',
  ).firstMatch(digitsOnly);
  if (egNoPlus != null) {
    return '+20 ${egNoPlus.group(1)} ${egNoPlus.group(2)} ${egNoPlus.group(3)}';
  }
  // Egypt local
  final egLocal = RegExp(r'^(01[0125])(\d{4})(\d{4})$').firstMatch(digitsOnly);
  if (egLocal != null) {
    return '${egLocal.group(1)} ${egLocal.group(2)} ${egLocal.group(3)}';
  }
  // General E.164 formatting
  final intl = RegExp(
    r'^(\+\d{1,3})(\d{2,3})(\d{3,4})(\d{3,4})$',
  ).firstMatch(digitsOnly);
  if (intl != null) {
    return '${intl.group(1)} ${intl.group(2)} ${intl.group(3)} ${intl.group(4)}';
  }
  return trimmed;
}

String numberText(String? value, {bool isArabic = true}) =>
    formatPhoneNumber(value, isArabic: isArabic);

List<List<SimCall>> groupCallsByDay(List<SimCall> calls) {
  final groups = <List<SimCall>>[];
  for (final c in calls) {
    final prev = groups.isEmpty ? null : groups.last.first.at;
    if (prev == null ||
        prev.year != c.at.year ||
        prev.month != c.at.month ||
        prev.day != c.at.day) {
      groups.add([c]);
    } else {
      groups.last.add(c);
    }
  }
  return groups;
}
