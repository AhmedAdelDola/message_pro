import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/contact.dart';
import '../../../../data/models/conversation.dart';
import '../../../../data/models/user.dart';
import '../../../widgets/app_bar_progress_bar.dart';
import '../../../widgets/avatar_widget.dart';
import '../../../widgets/open_conversation_icon.dart';

class ChatAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Conversation conversation;
  final Contact contact;
  final String status;
  final bool isMuted;
  final bool isLoading;
  final User? currentAssignee;
  final VoidCallback onContactTap;
  final VoidCallback onUnsnoozeTap;
  final VoidCallback onAssigneeTap;
  final VoidCallback onCollaboratorsTap;
  final VoidCallback onToggleResolveReopen;
  final VoidCallback onSnoozeOptionsTap;
  final VoidCallback onToggleMute;
  final VoidCallback onCopyLink;
  final VoidCallback onCannedResponsesTap;
  final VoidCallback onWorkflowShortcutsTap;
  final VoidCallback? onCallTap;

  const ChatAppBar({
    super.key,
    required this.conversation,
    required this.contact,
    required this.status,
    required this.isMuted,
    required this.isLoading,
    required this.currentAssignee,
    required this.onContactTap,
    required this.onUnsnoozeTap,
    required this.onAssigneeTap,
    required this.onCollaboratorsTap,
    required this.onToggleResolveReopen,
    required this.onSnoozeOptionsTap,
    required this.onToggleMute,
    required this.onCopyLink,
    required this.onCannedResponsesTap,
    required this.onWorkflowShortcutsTap,
    this.onCallTap,
  });

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + 2.h);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _toolbar(
      context,
      (constraints.maxWidth - MediaQuery.paddingOf(context).horizontal) / 2,
    ),
  );

  Widget _toolbar(BuildContext context, double halfWidth) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final nameSize = 14.5.sp.clamp(14.0, 16.0);
    final phone = contact.phoneNumber?.trim();
    final subtitle = phone?.isNotEmpty == true
        ? phone!
        : contact.email ??
              (isArabic
                  ? 'المحادثة #${conversation.id}'
                  : 'Conversation #${conversation.id}');

    return AppBar(
      leadingWidth: 40,
      actionsPadding: EdgeInsets.zero,
      centerTitle: false,
      bottom: AppBarProgressBar(isLoading: isLoading),
      titleSpacing: 0,
      title: InkWell(
        key: const ValueKey('chat-contact'),
        onTap: onContactTap,
        child: Row(
          children: [
            AvatarWidget(
              avatarUrl: contact.avatarUrl,
              name: conversation.displayContactName,
              size: 32,
              openOnTap: true,
            ),
            SizedBox(width: 4.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Tooltip(
                    message: conversation.displayContactName,
                    excludeFromSemantics: true,
                    child: Text(
                      conversation.displayContactName,
                      style: TextStyle(
                        fontSize: nameSize,
                        fontWeight: FontWeight.bold,
                        height: 1.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(height: 1.h),
                  if (status == 'snoozed')
                    Row(
                      children: [
                        Icon(
                          Icons.alarm_rounded,
                          size: 11.r,
                          color: const Color(0xFFFA8900),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Text(
                            conversation.snoozedUntil != null
                                ? "${isArabic ? 'مؤجّلة حتى' : 'Snoozed until'} ${DateFormat('d MMM, h:mma').format(conversation.snoozedUntil!)}"
                                : (isArabic ? 'مؤجّلة' : 'Snoozed'),
                            style: TextStyle(
                              fontSize: 10.5.sp,
                              color: const Color(0xFFFA8900),
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      subtitle,
                      textDirection: phone?.isNotEmpty == true
                          ? TextDirection.ltr
                          : null,
                      style: TextStyle(
                        fontSize: 11.5.sp.clamp(11.0, 13.0),
                        height: 1.3,
                        color: isDark
                            ? AppColors.textLightSecondary
                            : AppColors.textDarkSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        SizedBox(
          key: const ValueKey('chat-actions'),
          width: halfWidth,
          child: Row(
            children: [
              for (final action in _actions(context, halfWidth))
                Expanded(child: action),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _actions(BuildContext context, double halfWidth) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final actionColor = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final snoozed = status == 'snoozed';
    final actionCount = 3 + (onCallTap != null ? 1 : 0) + (snoozed ? 1 : 0);
    final showCollaborators = halfWidth >= actionCount * 40;
    return [
      if (snoozed)
        _ChatAction(
          tooltip: isArabic ? 'إلغاء التأجيل' : 'Unsnooze',
          onTap: onUnsnoozeTap,
          icon: const Icon(
            Icons.alarm_off_rounded,
            size: 21,
            color: Color(0xFFFA8900),
          ),
        ),
      if (onCallTap != null)
        _ChatAction(
          tooltip: isArabic ? 'اتصال' : 'Call',
          onTap: onCallTap!,
          icon: HugeIcon(
            icon: HugeIcons.strokeRoundedCall,
            size: 20,
            color: actionColor,
          ),
        ),
      _ChatAction(
        tooltip: currentAssignee == null
            ? (isArabic ? 'غير معيّن' : 'Unassigned')
            : (isArabic ? 'تعيين مسؤول' : 'Assign agent'),
        onTap: onAssigneeTap,
        icon: _assigneeIcon(),
      ),
      if (showCollaborators)
        _ChatAction(
          tooltip: isArabic ? 'المتعاونون' : 'Collaborators',
          onTap: onCollaboratorsTap,
          icon: HugeIcon(
            icon: HugeIcons.strokeRoundedUserGroup,
            size: 20,
            color: actionColor,
          ),
        ),
      PopupMenuButton<String>(
        tooltip: isArabic ? 'المزيد' : 'More',
        position: PopupMenuPosition.under,
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        onSelected: (val) {
          switch (val) {
            case 'resolve_reopen':
              onToggleResolveReopen();
              break;
            case 'snooze_options':
              onSnoozeOptionsTap();
              break;
            case 'workflow':
              onWorkflowShortcutsTap();
              break;
            case 'canned':
              onCannedResponsesTap();
              break;
            case 'mute':
              onToggleMute();
              break;
            case 'contact_details':
              onContactTap();
              break;
            case 'assign_agent':
              onAssigneeTap();
              break;
            case 'collaborators':
              onCollaboratorsTap();
              break;
            case 'copy_link':
              onCopyLink();
              break;
          }
        },
        itemBuilder: (context) {
          final isResolved = status == 'resolved';
          return [
            PopupMenuItem(
              value: 'resolve_reopen',
              child: Row(
                children: [
                  isResolved
                      ? OpenConversationIcon(
                          size: 19.r,
                          color: const Color(0xFF10B981),
                        )
                      : HugeIcon(
                          icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                          color: const Color(0xFF0284C7),
                          size: 19.r,
                        ),
                  SizedBox(width: 10.w),
                  Text(
                    isResolved
                        ? (isArabic
                              ? 'إعادة فتح المحادثة'
                              : 'Reopen conversation')
                        : (isArabic
                              ? 'إنهاء المحادثة'
                              : 'Resolve conversation'),
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'snooze_options',
              child: Row(
                children: [
                  HugeIcon(
                    icon: status == 'snoozed'
                        ? HugeIcons.strokeRoundedAlarmClockOff
                        : HugeIcons.strokeRoundedAlarmClock,
                    color: const Color(0xFFFA8900),
                    size: 19.r,
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isArabic ? 'تأجيل المحادثة' : 'Snooze conversation...',
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'workflow',
              child: Row(
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 19.r,
                    color: const Color(0xFFD97706),
                  ),
                  SizedBox(width: 10.w),
                  Flexible(
                    child: Text(
                      isArabic ? 'اختصارات الورك فلو' : 'Workflow shortcuts',
                      style: TextStyle(fontSize: 13.sp),
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'canned',
              child: Row(
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedFile02,
                    color: isDark ? Colors.white70 : Colors.black87,
                    size: 19.r,
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isArabic ? 'الردود الجاهزة' : 'Canned responses',
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'mute',
              child: Row(
                children: [
                  HugeIcon(
                    icon: isMuted
                        ? HugeIcons.strokeRoundedNotification01
                        : HugeIcons.strokeRoundedNotificationOff01,
                    color: isMuted
                        ? const Color(0xFF10B981)
                        : const Color(0xFFEF4444),
                    size: 19.r,
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isMuted
                        ? (isArabic
                              ? 'إلغاء كتم المحادثة'
                              : 'Unmute conversation')
                        : (isArabic ? 'كتم المحادثة' : 'Mute conversation'),
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'contact_details',
              child: Row(
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedUserCircle,
                    color: AppColors.primary,
                    size: 19.r,
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isArabic ? 'عرض بيانات العميل' : 'View contact details',
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'assign_agent',
              child: Row(
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedUserAdd01,
                    color: const Color(0xFF10B981),
                    size: 19.r,
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isArabic ? 'تعيين مسؤول' : 'Assign agent',
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'collaborators',
              child: Row(
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedUserGroup,
                    size: 19.r,
                    color: const Color(0xFF4162E3),
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isArabic ? 'المتعاونون' : 'Collaborators',
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'copy_link',
              child: Row(
                children: [
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedLink01,
                    color: const Color(0xFF6366F1),
                    size: 19.r,
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    isArabic ? 'نسخ رابط المحادثة' : 'Copy conversation link',
                    style: TextStyle(fontSize: 13.sp),
                  ),
                ],
              ),
            ),
          ];
        },
        child: SizedBox(
          height: 48,
          child: Center(
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedMoreVertical,
              size: 21,
              color: actionColor,
            ),
          ),
        ),
      ),
    ];
  }

  Widget _assigneeIcon() {
    final agent = currentAssignee;
    if (agent == null) {
      return DecoratedBox(
        key: const ValueKey('chat-unassigned'),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.danger.withValues(alpha: 0.12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: HugeIcon(
            icon: HugeIcons.strokeRoundedUserBlock01,
            size: 20,
            color: AppColors.danger,
          ),
        ),
      );
    }
    if (agent.isBot || agent.assigneeType == 'AgentBot') {
      final name = agent.name.trim();
      final emoji =
          agent.emoji ??
          (name.isNotEmpty && name.runes.first > 255
              ? name.characters.first
              : '🤖');
      return CircleAvatar(
        radius: 13,
        backgroundColor: const Color(0xFF5850EC).withValues(alpha: 0.2),
        child: Text(emoji, style: const TextStyle(fontSize: 13)),
      );
    }
    return AvatarWidget(avatarUrl: agent.avatarUrl, name: agent.name, size: 26);
  }
}

class _ChatAction extends StatelessWidget {
  final String tooltip;
  final VoidCallback onTap;
  final Widget icon;

  const _ChatAction({
    required this.tooltip,
    required this.onTap,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: IconButton(
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      onPressed: onTap,
      icon: icon,
    ),
  );
}
