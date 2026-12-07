import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:message_pro/core/utils/snooze_timestamp.dart';
import 'package:message_pro/ui/screens/chat/widgets/dialogs/snooze_options_sheet.dart';

void main() {
  group('snoozeTimestampSeconds', () {
    test('serializes a deadline as Unix seconds and round-trips exactly', () {
      final selected = DateTime.utc(2026, 12, 7, 14);

      final timestamp = snoozeTimestampSeconds(selected);
      final restored = DateTime.fromMillisecondsSinceEpoch(
        int.parse(timestamp) * 1000,
        isUtc: true,
      );

      expect(timestamp, '1796652000');
      expect(restored, selected);
    });

    test('does not serialize ISO text or milliseconds', () {
      final timestamp = snoozeTimestampSeconds(DateTime.utc(2026, 12, 7, 14));

      expect(int.parse(timestamp), lessThan(2000000000));
      expect(timestamp, isNot(contains('T')));
      expect(timestamp, isNot(contains('-')));
    });
  });

  testWidgets('custom snooze option opens the date picker', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () {
                  SnoozeOptionsSheet.show(
                    context: context,
                    status: 'open',
                    onSnoozeSelected: (_) {},
                  );
                },
                child: const Text('Open snooze options'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open snooze options'));
    await tester.pumpAndSettle();
    expect(find.text('Choose date and time'), findsOneWidget);

    await tester.tap(find.text('Choose date and time'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });
}
