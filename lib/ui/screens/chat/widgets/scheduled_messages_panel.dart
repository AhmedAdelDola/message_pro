import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/scheduled_message.dart';
import '../../../../logic/chat/chat_cubit.dart';
import '../../../../logic/chat/chat_state.dart';

/// WhatsApp-style compact pill ("You scheduled a message. View") that opens
/// a bottom sheet listing pending/failed scheduled messages with edit/cancel actions.
class ScheduledMessagesPanel extends StatelessWidget {
  final List<ScheduledMessage> scheduledMessages;
  final Future<void> Function(ScheduledMessage item) onReschedule;
  final Future<void> Function(ScheduledMessage item) onCancel;

  const ScheduledMessagesPanel({
    super.key,
    required this.scheduledMessages,
    required this.onReschedule,
    required this.onCancel,
  });

  void _openDetailsSheet(BuildContext context) {
    final chatCubit = context.read<ChatCubit>();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider.value(
        value: chatCubit,
        child: _ScheduledMessagesSheet(
          onReschedule: onReschedule,
          onCancel: onCancel,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (scheduledMessages.isEmpty) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final count = scheduledMessages.length;
    final hasFailed = scheduledMessages.any((s) => s.isFailed);

    final pillBg = isDark
        ? const Color(0xFF1F2733).withValues(alpha: 0.92)
        : const Color(0xFFE5E7EB).withValues(alpha: 0.95);
    final textColor = isDark ? Colors.white70 : const Color(0xFF374151);
    final actionColor = hasFailed
        ? const Color(0xFFEF4444)
        : (isDark ? Colors.white : const Color(0xFF111827));

    final String labelText;
    if (hasFailed) {
      labelText = isArabic
          ? (count == 1
              ? 'فشل إرسال رسالة مجدولة.'
              : 'فشل إرسال رسالة من $count رسائل مجدولة.')
          : (count == 1
              ? 'A scheduled message failed.'
              : '$count scheduled messages (some failed).');
    } else {
      labelText = isArabic
          ? (count == 1
              ? 'قمت بجدولة رسالة.'
              : 'قمت بجدولة $count رسائل.')
          : (count == 1
              ? 'You scheduled a message.'
              : 'You scheduled $count messages.');
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _openDetailsSheet(context),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(18),
                border: hasFailed
                    ? Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                        width: 0.8,
                      )
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    hasFailed
                        ? Icons.error_outline_rounded
                        : Icons.access_time_rounded,
                    size: 15,
                    color: hasFailed ? const Color(0xFFEF4444) : textColor,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      labelText,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: textColor,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isArabic ? 'عرض' : 'View',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: actionColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScheduledMessagesSheet extends StatelessWidget {
  final Future<void> Function(ScheduledMessage item) onReschedule;
  final Future<void> Function(ScheduledMessage item) onCancel;

  const _ScheduledMessagesSheet({
    required this.onReschedule,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bg = isDark ? const Color(0xFF1A1F2B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);

    return BlocConsumer<ChatCubit, ChatState>(
      listenWhen: (prev, curr) =>
          prev.scheduledMessages.isNotEmpty && curr.scheduledMessages.isEmpty,
      listener: (context, state) {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      },
      builder: (context, state) {
        final items = state.scheduledMessages;
        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.of(context).padding.bottom + 16,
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
                  const Icon(
                    Icons.schedule_send_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'الرسائل المجدولة (${items.length})'
                          : 'Scheduled messages (${items.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.48,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return _ScheduledMessageTile(
                      item: item,
                      isDark: isDark,
                      isArabic: isArabic,
                      onReschedule: () => onReschedule(item),
                      onCancel: () => onCancel(item),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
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
    final cardBg = isDark ? const Color(0xFF232938) : const Color(0xFFF8FAFC);
    final accentColor = isFailed ? const Color(0xFFEF4444) : AppColors.primary;
    final locale = isArabic ? 'ar' : 'en';
    final formattedTime = DateFormat('EEE, d MMM • h:mm a', locale).format(item.scheduledAt);
    final textPrimary = isDark ? Colors.white : const Color(0xFF111827);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);

    final preview = item.content.trim().isNotEmpty
        ? item.content.trim()
        : (item.filenames.isNotEmpty
            ? item.filenames.join(', ')
            : (isArabic ? 'مرفق' : 'Attachment'));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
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
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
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
                    const SizedBox(width: 8),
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
                const SizedBox(height: 6),
                Text(
                  preview,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: textPrimary),
                ),
                if (item.filenames.isNotEmpty && item.content.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.attach_file_rounded, size: 13, color: textSecondary),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          item.filenames.join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                ],
                if (isFailed && item.error != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.error!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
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
                icon: Icon(Icons.edit_calendar_outlined, size: 19, color: accentColor),
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
              ),
              IconButton(
                onPressed: onCancel,
                tooltip: isArabic ? 'إلغاء الجدولة' : 'Cancel',
                icon: Icon(Icons.delete_outline_rounded, size: 19, color: textSecondary),
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
