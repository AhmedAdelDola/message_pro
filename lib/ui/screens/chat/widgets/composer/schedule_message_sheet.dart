import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../../core/constants/app_colors.dart';

class ScheduleMessageSheet extends StatefulWidget {
  final DateTime? initialDateTime;
  final bool isReschedule;

  const ScheduleMessageSheet({
    super.key,
    this.initialDateTime,
    this.isReschedule = false,
  });

  static Future<DateTime?> show(
    BuildContext context, {
    DateTime? initialDateTime,
    bool isReschedule = false,
  }) {
    return showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduleMessageSheet(
        initialDateTime: initialDateTime,
        isReschedule: isReschedule,
      ),
    );
  }

  @override
  State<ScheduleMessageSheet> createState() => _ScheduleMessageSheetState();
}

class _ScheduleMessageSheetState extends State<ScheduleMessageSheet> {
  late DateTime _selected;
  String? _selectedPreset;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final nowPlusHour = DateTime.now().add(const Duration(hours: 1));
    final init = widget.initialDateTime?.toLocal();
    if (init != null && init.isAfter(DateTime.now())) {
      _selected = init;
      _selectedPreset = null;
    } else {
      _selected = nowPlusHour;
      _selectedPreset = '1h';
    }
  }

  String _formatTimezoneLabel(DateTime dt) {
    final offset = dt.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absMin = offset.inMinutes.abs();
    final h = (absMin ~/ 60).toString().padLeft(2, '0');
    final m = (absMin % 60).toString().padLeft(2, '0');
    final tzName = dt.timeZoneName;
    return '$tzName (UTC$sign$h:$m)';
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selected.isBefore(now) ? now : _selected,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selected = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _selected.hour,
        _selected.minute,
      );
      _selectedPreset = null;
      _validationError = null;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selected),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selected = DateTime(
        _selected.year,
        _selected.month,
        _selected.day,
        picked.hour,
        picked.minute,
      );
      _selectedPreset = null;
      _validationError = null;
    });
  }

  void _applyPreset(String id, DateTime target) {
    setState(() {
      _selected = target;
      _selectedPreset = id;
      _validationError = null;
    });
  }

  void _confirm(bool isArabic) {
    if (!_selected.isAfter(DateTime.now().add(const Duration(seconds: 30)))) {
      setState(() {
        _validationError = isArabic
            ? 'يرجى اختيار وقت مستقبلي'
            : 'Please choose a future date and time';
      });
      return;
    }
    Navigator.of(context).pop(_selected);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bg = isDark ? const Color(0xFF1A1F2B) : Colors.white;
    final cardBg = isDark ? const Color(0xFF232938) : const Color(0xFFF3F4F6);
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);

    final locale = isArabic ? 'ar' : 'en';
    final dateStr = DateFormat('EEE, d MMM yyyy', locale).format(_selected);
    final timeStr = DateFormat('h:mm a', locale).format(_selected);

    final now = DateTime.now();
    final tomorrowNine = DateTime(now.year, now.month, now.day + 1, 9, 0);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.schedule_send_rounded, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.isReschedule
                      ? (isArabic ? 'تعديل موعد الإرسال' : 'Reschedule message')
                      : (isArabic ? 'جدولة إرسال الرسالة' : 'Schedule message'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${isArabic ? 'المنطقة الزمنية:' : 'Timezone:'} ${_formatTimezoneLabel(_selected)}',
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PresetChip(
                label: isArabic ? 'بعد ساعة' : 'In 1 hour',
                isSelected: _selectedPreset == '1h',
                onTap: () => _applyPreset(
                  '1h',
                  DateTime.now().add(const Duration(hours: 1)),
                ),
                cardBg: cardBg,
                textColor: textPrimary,
              ),
              _PresetChip(
                label: isArabic ? 'بعد 3 ساعات' : 'In 3 hours',
                isSelected: _selectedPreset == '3h',
                onTap: () => _applyPreset(
                  '3h',
                  DateTime.now().add(const Duration(hours: 3)),
                ),
                cardBg: cardBg,
                textColor: textPrimary,
              ),
              _PresetChip(
                label: isArabic ? 'غداً 9:00 ص' : 'Tomorrow 9:00 AM',
                isSelected: _selectedPreset == 'tomorrow9',
                onTap: () => _applyPreset('tomorrow9', tomorrowNine),
                cardBg: cardBg,
                textColor: textPrimary,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.calendar_today_rounded, size: 18, color: textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            dateStr,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              InkWell(
                onTap: _pickTime,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.access_time_rounded, size: 18, color: textSecondary),
                      const SizedBox(width: 6),
                      Text(
                        timeStr,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_validationError != null) ...[
            const SizedBox(height: 10),
            Text(
              _validationError!,
              style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 18),
          ElevatedButton(
            onPressed: () => _confirm(isArabic),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              widget.isReschedule
                  ? (isArabic ? 'حفظ الموعد الجديد' : 'Update schedule')
                  : (isArabic ? 'تأكيد الجدولة' : 'Schedule send'),
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color cardBg;
  final Color textColor;

  const _PresetChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.cardBg,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : cardBg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? Colors.white : textColor,
          ),
        ),
      ),
    );
  }
}
