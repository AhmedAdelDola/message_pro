import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/sim_call.dart';
import '../../../widgets/avatar_widget.dart';
import 'call_formatters.dart';

class CallDetailsSheet extends StatelessWidget {
  final SimCall call;
  final bool editable;
  final VoidCallback onEditNote;

  const CallDetailsSheet({
    super.key,
    required this.call,
    required this.editable,
    required this.onEditNote,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final sheetBg = isDark ? AppColors.darkSurface : AppColors.lightBackground;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;
    final unavailable = isArabic ? 'غير متاح' : 'Unavailable';
    final toText = numberText(call.displayCustomerNumber, isArabic: isArabic);
    final original = numberText(call.customerNumber, isArabic: isArabic);
    final fromText = numberText(call.workLineNumber, isArabic: isArabic);

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  AvatarWidget(
                    avatarUrl: call.contactAvatarUrl,
                    name: call.contactName ?? call.displayCustomerNumber ?? '؟',
                    size: 54,
                    openOnTap: call.contactAvatarUrl?.isNotEmpty == true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isArabic ? 'تفاصيل المكالمة' : 'Call details',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: isArabic ? 'إغلاق' : 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              CallDetailRow(
                label: isArabic ? 'الاتجاه' : 'Direction',
                value: call.isIncoming
                    ? (isArabic ? 'وارد (Incoming)' : 'Incoming')
                    : (isArabic ? 'صادر (Outgoing)' : 'Outgoing'),
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              CallDetailRow(
                label: isArabic ? 'الوضع' : 'Mode',
                value: call.isIOSStandard ? 'iOS Standard' : call.isStandard
                    ? (isArabic ? 'قياسي (Standard)' : 'Standard')
                    : (isArabic ? 'متقدم (Advanced)' : 'Advanced'),
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              CallDetailRow(
                label: isArabic ? 'النتيجة' : 'Outcome',
                value:
                    call.outcomeLabel(isArabic: isArabic) ??
                    (isArabic ? 'غير معروف' : 'Unknown'),
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              if (call.confidenceLabel(isArabic: isArabic) != null)
                CallDetailRow(
                  label: isArabic ? 'درجة الثقة' : 'Confidence',
                  value: call.confidenceLabel(isArabic: isArabic)!,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              CallDetailRow(
                label: isArabic ? 'رقم العميل' : 'Customer number',
                value: toText,
                ltr: toText != unavailable,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              if (original != unavailable && original != toText)
                CallDetailRow(
                  label: isArabic
                      ? 'الرقم وقت المكالمة'
                      : 'Number at call time',
                  value: original,
                  ltr: true,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              CallDetailRow(
                label: isArabic ? 'خط العمل' : 'Work line',
                value: fromText,
                ltr: fromText != unavailable,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              CallDetailRow(
                label: isArabic ? 'الوقت' : 'Time',
                value: DateFormat('yyyy/MM/dd  HH:mm').format(call.at),
                ltr: true,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              CallDetailRow(
                label: call.isStandard
                    ? (isArabic
                          ? 'المدة (بالثواني - مرجّحة)'
                          : 'Duration (seconds, probable)')
                    : (isArabic ? 'المدة' : 'Duration'),
                value: call.formattedDuration ?? '—',
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              if (call.measurementIssue != null)
                CallDetailRow(
                  label: isArabic ? 'ملاحظة القياس' : 'Measurement issue',
                  value: call.measurementIssue!,
                  ltr: true,
                  borderColor: borderColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              CallDetailRow(
                label: isArabic ? 'العميل' : 'Contact',
                value: call.contactName ?? '#${call.contact}',
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              CallDetailRow(
                label: isArabic ? 'الموظف' : 'Agent',
                value: call.agentName ?? '#${call.agent}',
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                isArabic ? 'الملاحظة' : 'Note',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : AppColors.lightSurface2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Text(
                  call.note?.isNotEmpty == true
                      ? call.note!
                      : (isArabic ? 'لا توجد ملاحظة' : 'No note'),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: call.note?.isNotEmpty == true
                        ? textPrimary
                        : textSecondary,
                  ),
                ),
              ),
              if (editable) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onEditNote,
                    icon: const Icon(Icons.edit_note_rounded, size: 19),
                    label: Text(
                      call.note?.isNotEmpty == true
                          ? (isArabic ? 'تعديل الملاحظة' : 'Edit note')
                          : (isArabic ? 'إضافة ملاحظة' : 'Add note'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class CallDetailRow extends StatelessWidget {
  final String label;
  final String value;
  final bool ltr;
  final Color borderColor;
  final Color textPrimary;
  final Color textSecondary;

  const CallDetailRow({
    super.key,
    required this.label,
    required this.value,
    this.ltr = false,
    required this.borderColor,
    required this.textPrimary,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: borderColor, width: 1)),
      ),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: textSecondary)),
          const Spacer(),
          Text(
            value,
            textDirection: ltr ? TextDirection.ltr : null,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: (value == 'غير متاح' || value == 'Unavailable')
                  ? textSecondary
                  : textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
