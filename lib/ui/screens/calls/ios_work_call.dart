import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/injection_container.dart';
import '../../../data/models/sim_call.dart';
import '../../../data/repositories/sim_calls_repository.dart';
import '../../../logic/calls/ios_standard.dart';

IOSStandard iosCalls(CallScope scope) =>
    IOSStandard(scope, SimCallsRepository(scope, sl(), sl()));

Future<void> openIOSWorkCall(
  BuildContext context,
  CallScope scope,
  int contact,
  String number, {
  int? conversationId,
  bool redial = false,
}) async {
  final ar = Localizations.localeOf(context).languageCode == 'ar';
  final phone = IOSStandard.canonical(number);
  void notice(String message) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  if (phone == null || contact <= 0) {
    notice(
      ar
          ? 'تأكد من رقم العميل وكود الدولة.'
          : 'Check the contact and country code.',
    );
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ar ? 'اتصال عمل • iOS Standard' : 'Work call • iOS Standard'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            phone,
            textDirection: TextDirection.ltr,
            style: Theme.of(ctx).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Text(
            ar
                ? 'هنحفظ محاولة الاتصال ورقم العميل ونزامنها مع مساحة العمل عند تفعيل الخدمة، حتى لو ألغيت من شاشة الهاتف. توقيت الرد والانتهاء للتجربة على الجهاز فقط. لا يتم تسجيل الصوت.'
                : 'The attempt and customer number will sync to your workspace when enabled, even if you cancel in Phone. Connection and end times are for on-device testing only. No audio is recorded.',
          ),
        ],
      ),
      scrollable: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ar ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.call),
          onPressed: () => Navigator.pop(ctx, true),
          label: Text(ar ? 'اتصال' : 'Call'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    final opened = await iosCalls(scope).start(
      contact,
      phone,
      conversationId: conversationId,
      origin: redial ? 'work_redial' : 'work_button',
      stillVisible: () =>
          context.mounted && ModalRoute.of(context)?.isCurrent == true,
    );
    if (!opened) {
      notice(
        ar
            ? 'لم يتم فتح تطبيق الهاتف. راجع تشخيص المكالمات.'
            : 'Phone did not open. Check call diagnostics.',
      );
    }
  } on PlatformException catch (e) {
    if (e.code != 'busy') rethrow;
    notice(
      ar
          ? 'فيه مكالمة أو محاولة شغالة بالفعل.'
          : 'Another call or attempt is in progress.',
    );
  }
}
