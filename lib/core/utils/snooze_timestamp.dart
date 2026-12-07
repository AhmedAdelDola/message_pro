/// Serializes a snooze deadline in the Unix seconds format expected by the API.
String snoozeTimestampSeconds(DateTime dateTime) =>
    (dateTime.toUtc().millisecondsSinceEpoch ~/ 1000).toString();
