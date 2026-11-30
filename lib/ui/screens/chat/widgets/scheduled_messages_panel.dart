import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/scheduled_message.dart';

class ScheduledMessagesPanel extends StatefulWidget {
  final List<ScheduledMessage> scheduledMessages;
  final Future<void> Function(ScheduledMessage item) onReschedule;
  final Future<void> Function(ScheduledMessage item) onCancel;

  const ScheduledMessagesPanel({
    super.key,
    required this.scheduledMessages,
    required this.onReschedule,
    required this.onCancel,
  });

  @override
  State<ScheduledMessagesPanel> createState() => _ScheduledMessagesPanelState();
}

class _ScheduledMessagesPanelState extends State<ScheduledMessagesPanel> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    if (widget.scheduledMessages.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bg = isDark ? const Color(0xFF181E29) : const Color(0xFFF8FAFC);
    final border = isDark ? Colors.white12 : Colors.black12;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);

    final count = widget.scheduledMessages.length;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: border, width: 0.8)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.schedule_send_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'الرسائل المجدولة ($count)'
                          : 'Scheduled messages ($count)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 20,
                    color: textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 165),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final item = widget.scheduledMessages[index];
                  return _ScheduledMessageTile(
                    item: item,
                    isDark: isDark,
                    isArabic: isArabic,
                    onReschedule: () => widget.onReschedule(item),
                    onCancel: () => widget.onCancel(item),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ScheduledMessageTile extends StatelessWidget {
  final ScheduledMessage item;
  final bool isDark;
  final bool isArabic;
  final VoidCallback onReschedule;
  final VoidCallback onCancel;

  const _ScheduledMessageTile({
    required this.item,
    required this.isDark,
    required this.isArabic,
    required this.onReschedule,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final isFailed = item.isFailed;
    final cardBg = isDark ? const Color(0xFF222938) : Colors.white;
    final accentColor = isFailed ? const Color(0xFFEF4444) : AppColors.primary;
    final locale = isArabic ? 'ar' : 'en';
    final formattedTime = DateFormat('d MMM, h:mm a', locale).format(item.scheduledAt);
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);

    final preview = item.content.trim().isNotEmpty
        ? item.content.trim()
        : (item.filenames.isNotEmpty
            ? item.filenames.join(', ')
            : (isArabic ? 'مرفق' : 'Attachment'));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accentColor.withValues(alpha: isFailed ? 0.55 : 0.25),
          width: 0.9,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isFailed
                            ? (isArabic ? 'فشل الإرسال' : 'Failed')
                            : (isArabic ? 'مجدولة' : 'Scheduled'),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        formattedTime,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: textPrimary),
                ),
                if (item.filenames.isNotEmpty && item.content.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(Icons.attach_file_rounded, size: 12, color: textSecondary),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          item.filenames.join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                ],
                if (isFailed && item.error != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.error!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFFEF4444),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: onReschedule,
                tooltip: isArabic ? 'تعديل الموعد' : 'Reschedule',
                icon: Icon(Icons.edit_calendar_outlined, size: 18, color: accentColor),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
              IconButton(
                onPressed: onCancel,
                tooltip: isArabic ? 'إلغاء الجدولة' : 'Cancel',
                icon: Icon(Icons.close_rounded, size: 18, color: textSecondary),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
