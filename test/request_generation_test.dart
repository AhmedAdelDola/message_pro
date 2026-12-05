import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/utils/request_generation.dart';

void main() {
  group('RequestGeneration', () {
    test(
      'only the newest overlapping request may publish its result',
      () async {
        final guard = RequestGeneration();
        final published = <String>[];
        final oldRequest = Completer<String>();
        final newRequest = Completer<String>();

        Future<void> load(Completer<String> response) async {
          final generation = guard.begin();
          final result = await response.future;
          if (guard.isCurrent(generation)) published.add(result);
        }

        final first = load(oldRequest);
        final second = load(newRequest);
        newRequest.complete('new-filter');
        await second;
        oldRequest.complete('old-filter');
        await first;

        expect(published, ['new-filter']);
      },
    );

    test('workspace reset invalidates pending requests', () async {
      final guard = RequestGeneration();
      final generation = guard.begin();

      guard.invalidate();

      expect(guard.isCurrent(generation), isFalse);
    });
  });
}
