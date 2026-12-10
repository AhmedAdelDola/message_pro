/// Replaces isolated UTF-16 surrogates that native text renderers reject.
String sanitizeUtf16(String value) {
  final units = value.codeUnits;
  final safe = <int>[];
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
        safe..add(unit)..add(units[++i]);
      } else {
        safe.add(0xFFFD);
      }
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      safe.add(0xFFFD);
    } else {
      safe.add(unit);
    }
  }
  return String.fromCharCodes(safe);
}

/// Sanitizes strings in decoded API and realtime payloads without changing
/// their map/list structure or non-text values.
dynamic sanitizeJsonStrings(dynamic value) {
  if (value is String) return sanitizeUtf16(value);
  if (value is List) return value.map(sanitizeJsonStrings).toList();
  if (value is Map<String, dynamic>) {
    return value.map<String, dynamic>(
      (key, nested) => MapEntry(key, sanitizeJsonStrings(nested)),
    );
  }
  if (value is Map) {
    return value.map((key, nested) => MapEntry(key, sanitizeJsonStrings(nested)));
  }
  return value;
}
