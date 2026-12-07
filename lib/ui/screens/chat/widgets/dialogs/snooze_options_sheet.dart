import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/utils/snooze_timestamp.dart';

class SnoozeOptionsSheet extends StatelessWidget {
  final String status;
  final ValueChanged<String?> onSnoozeSelected;

  const SnoozeOptionsSheet({
    super.key,
    required this.status,
    required this.onSnoozeSelected,
  });

  static Future<void> show({
    required BuildContext context,
    required String status,
    required ValueChanged<String?> onSnoozeSelected,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          child: SnoozeOptionsSheet(
            status: status,
            onSnoozeSelected: onSnoozeSelected,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            child: Text(
              isArabic ? 'خيارات تأجيل المحادثة' : 'Snooze Conversation',
              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.bold),
            ),
          ),
          const Divider(height: 1),
          if (status == 'snoozed')
            ListTile(
              leading: HugeIcon(
                icon: HugeIcons.strokeRoundedAlarmClockOff,
                color: const Color(0xFFFA8900),
                size: 22.w,
              ),
              title: Text(isArabic ? 'إلغاء التأجيل (Unsnooze)' : 'Unsnooze'),
              subtitle: Text(
                isArabic
                    ? 'إعادة المحادثة للوضع المفتوح'
                    : 'Revert conversation to open',
              ),
              onTap: () {
                Navigator.pop(context);
                onSnoozeSelected('unsnooze');
              },
            ),
          ListTile(
            leading: HugeIcon(
              icon: HugeIcons.strokeRoundedMessage01,
              color: AppColors.primary,
              size: 22.w,
            ),
            title: Text(isArabic ? 'حتى الرد القادم' : 'Until next reply'),
            subtitle: Text(
              isArabic
                  ? 'تظل مؤجلة حتى يرد العميل'
                  : 'Snooze until customer replies',
            ),
            onTap: () {
              Navigator.pop(context);
              onSnoozeSelected(null);
            },
          ),
          ListTile(
            leading: HugeIcon(
              icon: HugeIcons.strokeRoundedCalendarClock,
              color: const Color(0xFF10B981),
              size: 22.w,
            ),
            title: Text(isArabic ? 'حتى الغد 9:00 ص' : 'Tomorrow at 9:00 AM'),
            subtitle: Text(
              DateFormat('EEEE, d MMM - 9:00 AM').format(
                DateTime.now()
                    .add(const Duration(days: 1))
                    .copyWith(hour: 9, minute: 0, second: 0),
              ),
            ),
            onTap: () {
              Navigator.pop(context);
              final now = DateTime.now();
              final tomorrow9am = DateTime(
                now.year,
                now.month,
                now.day + 1,
                9,
                0,
                0,
              );
              onSnoozeSelected(snoozeTimestampSeconds(tomorrow9am));
            },
          ),
          ListTile(
            leading: HugeIcon(
              icon: HugeIcons.strokeRoundedCalendar03,
              color: const Color(0xFF8B5CF6),
              size: 22.w,
            ),
            title: Text(isArabic ? 'الأسبوع القادم' : 'Next week'),
            subtitle: Text(
              DateFormat('EEEE, d MMM - 9:00 AM').format(
                DateTime.now()
                    .add(
                      Duration(
                        days: ((8 - DateTime.now().weekday) <= 0
                            ? 7
                            : (8 - DateTime.now().weekday)),
                      ),
                    )
                    .copyWith(hour: 9, minute: 0, second: 0),
              ),
            ),
            onTap: () {
              Navigator.pop(context);
              final now = DateTime.now();
              final daysUntilNextMonday =
                  (DateTime.monday - now.weekday + 7) % 7;
              final addDays = daysUntilNextMonday == 0
                  ? 7
                  : daysUntilNextMonday;
              final nextWeekMonday9am = DateTime(
                now.year,
                now.month,
                now.day + addDays,
                9,
                0,
                0,
              );
              onSnoozeSelected(snoozeTimestampSeconds(nextWeekMonday9am));
            },
          ),
          ListTile(
            leading: HugeIcon(
              icon: HugeIcons.strokeRoundedCalendarAdd01,
              color: AppColors.primary,
              size: 22.w,
            ),
            title: Text(isArabic ? 'تحديد تاريخ ووقت' : 'Choose date and time'),
            subtitle: Text(
              isArabic
                  ? 'اختيار موعد مخصص للتأجيل'
                  : 'Set a custom snooze time',
            ),
            onTap: () => _chooseCustomDateTime(context, isArabic),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseCustomDateTime(
    BuildContext context,
    bool isArabic,
  ) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !context.mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (time == null || !context.mounted) return;

    final selected = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!selected.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'اختار تاريخ ووقت في المستقبل'
                : 'Choose a future date and time',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    Navigator.pop(context);
    onSnoozeSelected(snoozeTimestampSeconds(selected));
  }
}
