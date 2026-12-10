import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../data/models/message.dart';
import '../../../../../logic/chat/chat_cubit.dart';
import '../../../../widgets/avatar_widget.dart';

class MessageReactionsSheet extends StatelessWidget {
  final Message message;

  const MessageReactionsSheet({
    super.key,
    required this.message,
  });

  static Future<void> show({
    required BuildContext context,
    required Message message,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The modal route is built with the navigator's context, which can sit
    // above ChatScreen's BlocProvider. Capture and re-provide the existing
    // cubit so the sheet can safely read it without taking ownership.
    final chatCubit = context.read<ChatCubit>();
    return showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkCard : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => BlocProvider.value(
        value: chatCubit,
        child: MessageReactionsSheet(message: message),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chatCubit = context.read<ChatCubit>();
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textSecondary = isDark ? AppColors.textLightSecondary : AppColors.textDarkSecondary;

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: borderColor,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Text(
                  isArabic ? 'التفاعلات على الرسالة' : 'Message Reactions',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const Spacer(),
                Text(
                  '${message.reactions.length}',
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: FutureBuilder(
              future: chatCubit.getReactions(message.id, contentAttributes: message.contentAttributes),
              builder: (ctx, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final result = snapshot.data;
                if (result == null || result.isLeft()) {
                  if (message.reactions.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          isArabic ? 'لا توجد تفاعلات' : 'No reactions',
                          style: const TextStyle(color: Color(0xFF94A3B8)),
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: message.reactions.length,
                    itemBuilder: (_, i) {
                      final r = message.reactions[i];
                      return ListTile(
                        title: Text(r.userName ?? (isArabic ? 'مشارك' : 'Participant')),
                        trailing: Text(r.emoji, style: const TextStyle(fontSize: 22)),
                      );
                    },
                  );
                }

                final participants = result.getOrElse(() => []);
                if (participants.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        isArabic ? 'لا توجد تفاعلات' : 'No reactions',
                        style: const TextStyle(color: Color(0xFF94A3B8)),
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  shrinkWrap: true,
                  itemCount: participants.length,
                  itemBuilder: (_, i) {
                    final p = participants[i];
                    return ListTile(
                      leading: AvatarWidget(
                        avatarUrl: p.avatarUrl,
                        name: p.name,
                        size: 36,
                      ),
                      title: Text(
                        p.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      trailing: Text(
                        p.emoji ?? '👍',
                        style: const TextStyle(fontSize: 24),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
