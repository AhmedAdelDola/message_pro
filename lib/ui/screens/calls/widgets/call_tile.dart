import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/sim_call.dart';
import '../../../widgets/avatar_widget.dart';
import 'call_formatters.dart';

class CallTile extends StatelessWidget {
  final bool timeline;
  final bool expanded;
  final bool hideDivider;
  final SimCall call;
  final bool editable;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onInfo;
  final VoidCallback onCall;
  final VoidCallback onMessage;
  final VoidCallback onHistory;
  final VoidCallback onEdit;

  const CallTile({
    super.key,
    required this.timeline,
    this.expanded = false,
    this.hideDivider = false,
    required this.call,
    required this.editable,
    required this.busy,
    required this.onTap,
    required this.onInfo,
    required this.onCall,
    required this.onMessage,
    required this.onHistory,
    required this.onEdit,
  });

  ({Color color, List<List<dynamic>> icon, String label, bool isMissed})
  _outcomeStyle(bool isArabic) {
    if (call.isIncoming) {
      if (call.lifecycle == 'ringing') {
        return (
          color: AppColors.primary,
          icon: HugeIcons.strokeRoundedCallRinging01,
          label: isArabic ? 'يرن الآن' : 'Ringing',
          isMissed: false,
        );
      }
      if (call.serverOutcome == 'answered' ||
          call.status == 'connected' ||
          call.status == 'probable') {
        return (
          color: AppColors.success,
          icon: HugeIcons.strokeRoundedCallIncoming01,
          label: isArabic ? 'وارد · تم الرد' : 'Incoming · Answered',
          isMissed: false,
        );
      }
      if (call.serverOutcome == 'missed') {
        return (
          color: AppColors.danger,
          icon: HugeIcons.strokeRoundedCallMissed01,
          label: isArabic ? 'مكالمة فائتة' : 'Missed',
          isMissed: true,
        );
      }
      if (call.serverOutcome == 'rejected') {
        return (
          color: const Color(0xFFFA8900),
          icon: HugeIcons.strokeRoundedCallEnd01,
          label: isArabic ? 'وارد · مرفوضة' : 'Incoming · Rejected',
          isMissed: true,
        );
      }
      if (call.serverOutcome == 'blocked') {
        return (
          color: AppColors.textLightMuted,
          icon: HugeIcons.strokeRoundedCallBlocked,
          label: isArabic ? 'وارد · محظورة' : 'Incoming · Blocked',
          isMissed: false,
        );
      }
      if (call.serverOutcome == 'answered_elsewhere') {
        return (
          color: AppColors.textLightMuted,
          icon: HugeIcons.strokeRoundedCallIncoming01,
          label: isArabic ? 'تم الرد بجهاز آخر' : 'Answered elsewhere',
          isMissed: false,
        );
      }
      return (
        color: AppColors.textLightMuted,
        icon: HugeIcons.strokeRoundedCallIncoming01,
        label: isArabic ? 'غير مؤكدة' : 'Unconfirmed',
        isMissed: false,
      );
    }

    if (call.status == 'connected' || call.status == 'probable') {
      return (
        color: AppColors.success,
        icon: HugeIcons.strokeRoundedCallDone,
        label: isArabic ? 'تم الرد' : 'Answered',
        isMissed: false,
      );
    }
    if (call.reason == 'busy_signal') {
      return (
        color: const Color(0xFFFA8900),
        icon: HugeIcons.strokeRoundedCallPaused,
        label: isArabic ? 'مشغول' : 'Busy',
        isMissed: false,
      );
    }
    if (call.reason == 'no_answer') {
      return (
        color: AppColors.textLightMuted,
        icon: HugeIcons.strokeRoundedCallMissed01,
        label: isArabic ? 'لم يتم الرد' : 'No answer',
        isMissed: false,
      );
    }
    if (call.reason == 'local_cancelled' || call.reason == 'cancelled') {
      return (
        color: AppColors.textLightMuted,
        icon: HugeIcons.strokeRoundedCallEnd01,
        label: isArabic ? 'تم الإلغاء' : 'Cancelled',
        isMissed: false,
      );
    }
    if (call.reason == 'handoff_failed' || call.isFailed) {
      return (
        color: AppColors.danger,
        icon: HugeIcons.strokeRoundedCallEnd01,
        label: isArabic ? 'فشل البدء' : 'Failed to start',
        isMissed: true,
      );
    }
    return (
      color: AppColors.textLightMuted,
      icon: HugeIcons.strokeRoundedCallEnd01,
      label:
          call.outcomeLabel(isArabic: isArabic) ??
          (isArabic ? 'غير مؤكدة' : 'Unconfirmed'),
      isMissed: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final style = _outcomeStyle(isArabic);
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;
    final toRaw = call.displayCustomerNumber?.trim();
    final hasToNumber = toRaw != null && toRaw.isNotEmpty;
    final cleanName = call.contactName;
    final hasName = cleanName != null && cleanName.isNotEmpty;
    final rawTitle = hasName ? cleanName : (hasToNumber ? toRaw : '');
    final titleIsPhone = rawTitle.isNotEmpty && looksLikePhoneNumber(rawTitle);
    final titleText = rawTitle.isEmpty
        ? (isArabic ? 'غير متاح' : 'Unavailable')
        : (titleIsPhone
              ? formatPhoneNumber(rawTitle, isArabic: isArabic)
              : rawTitle);
    final formattedSubNumber = hasToNumber
        ? formatPhoneNumber(toRaw, isArabic: isArabic)
        : '';
    final hasSeparateNumber =
        hasName && !titleIsPhone && formattedSubNumber.isNotEmpty;
    final hasDisplayTitle = rawTitle.isNotEmpty;
    final timeStr = DateFormat('h:mm a').format(call.at);

    final formattedDuration = call.formattedDuration;
    final metaParts = <String>[
      style.label,
      if (formattedDuration != null) formattedDuration,
      if (call.agentName != null) call.agentName!,
    ];

    if (timeline) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xff1c1d22) : AppColors.lightCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                HugeIcon(icon: style.icon, color: style.color, size: 18),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        metaParts.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                      if (call.note?.isNotEmpty == true) ...[
                        const SizedBox(height: 3),
                        Text(
                          call.note!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  timeStr,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (expanded) {
      final expandedBg = isDark ? const Color(0xFF1C1E24) : Colors.white;
      final expandedBorder = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : AppColors.lightBorder;
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: BoxDecoration(
          color: expandedBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: expandedBorder),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            titleText,
                            textDirection: titleIsPhone
                                ? TextDirection.ltr
                                : null,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              letterSpacing: titleIsPhone ? 0.3 : 0,
                              color: hasDisplayTitle
                                  ? textPrimary
                                  : textSecondary,
                            ),
                          ),
                        ),
                        if (hasSeparateNumber) ...[
                          const SizedBox(height: 3),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              formattedSubNumber,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AvatarWidget(
                    avatarUrl: call.contactAvatarUrl,
                    name: hasDisplayTitle ? titleText : '؟',
                    size: 46,
                    openOnTap: call.contactAvatarUrl?.isNotEmpty == true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  HugeIcon(icon: style.icon, color: style.color, size: 15),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      metaParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                timeStr,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark
                      ? AppColors.textLightMuted
                      : AppColors.textDarkMuted,
                ),
              ),
              if (call.note?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedNote01,
                      size: 13.5,
                      color: isDark
                          ? AppColors.warning
                          : const Color(0xFFB45309),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        call.note!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: textSecondary),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  CallQuickActionButton(
                    icon: HugeIcons.strokeRoundedCall,
                    label: isArabic ? 'اتصال' : 'Call',
                    color: AppColors.success,
                    onTap: busy ? null : onCall,
                  ),
                  CallQuickActionButton(
                    icon: HugeIcons.strokeRoundedMessage01,
                    label: isArabic ? 'رسالة' : 'Message',
                    color: AppColors.primary,
                    onTap: busy ? null : onMessage,
                  ),
                  CallQuickActionButton(
                    icon: HugeIcons.strokeRoundedClock01,
                    label: isArabic ? 'السجل' : 'History',
                    color: isDark
                        ? AppColors.textLightPrimary
                        : AppColors.textDarkPrimary,
                    onTap: onHistory,
                  ),
                  CallQuickActionButton(
                    icon: HugeIcons.strokeRoundedInformationCircle,
                    label: isArabic ? 'التفاصيل' : 'Details',
                    color: isDark
                        ? AppColors.textLightPrimary
                        : AppColors.textDarkPrimary,
                    onTap: onInfo,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            HugeIcon(icon: style.icon, color: style.color, size: 17),
            const SizedBox(width: 14),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  titleText,
                  textDirection: titleIsPhone ? TextDirection.ltr : null,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: titleIsPhone ? 0.25 : 0,
                    color: hasDisplayTitle ? textPrimary : textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (call.note?.isNotEmpty == true) ...[
                  HugeIcon(
                    icon: HugeIcons.strokeRoundedNote01,
                    size: 13.5,
                    color: isDark ? AppColors.warning : const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  timeStr,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark
                        ? AppColors.textLightMuted
                        : AppColors.textDarkMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CallQuickActionButton extends StatelessWidget {
  final List<List<dynamic>> icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const CallQuickActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isDark ? 0.16 : 0.10),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: HugeIcon(icon: icon, color: color, size: 19),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: isDark
                      ? AppColors.textLightSecondary
                      : AppColors.textDarkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
