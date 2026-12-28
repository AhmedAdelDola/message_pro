import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/sim_call.dart';
import 'call_filters.dart';

class CallsFilterActionButton extends StatelessWidget {
  final bool hasActiveFilters;
  final Color color;
  final VoidCallback onPressed;

  const CallsFilterActionButton({
    super.key,
    required this.hasActiveFilters,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return IconButton(
      tooltip: isArabic ? 'الفلاتر' : 'Filters',
      onPressed: onPressed,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          HugeIcon(
            icon: HugeIcons.strokeRoundedFilterHorizontal,
            color: color,
            size: 20,
          ),
          if (hasActiveFilters)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark ? AppColors.darkBackground : Colors.white,
                    width: 1.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CallsSetupBanner extends StatelessWidget {
  final bool busy;
  final VoidCallback onSetup;
  const CallsSetupBanner({
    super.key,
    required this.busy,
    required this.onSetup,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bgColor = isDark ? AppColors.darkSurface : AppColors.lightSurface2;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(bottom: BorderSide(color: borderColor, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: isDark ? 0.18 : 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.settings_phone_rounded,
              color: AppColors.primary,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isArabic ? 'تقارير المكالمات' : 'Call reports',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isArabic
                      ? 'فعّل قياس سجل الهاتف أو اختر Message Pro كتطبيق الهاتف الافتراضي لمزامنة تقارير العمل.'
                      : 'Enable call log tracking or set Message Pro as your default phone app to sync work call reports.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: busy ? null : onSetup,
                  child: Text(
                    isArabic ? 'إعدادات المكالمات' : 'Calls settings',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CallsDirectionTabBar extends StatelessWidget {
  final String activeDirection;
  final ValueChanged<String> onChanged;
  final bool isDark;

  const CallsDirectionTabBar({
    super.key,
    required this.activeDirection,
    required this.onChanged,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final segmentContainerBg = isDark
        ? const Color(0xFF1E2024)
        : const Color(0xFFF1F2F4);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: segmentContainerBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          _buildSegmentTab('', isArabic ? 'الكل' : 'All'),
          _buildSegmentTab('incoming', isArabic ? 'الواردة' : 'Incoming'),
          _buildSegmentTab('outgoing', isArabic ? 'الصادرة' : 'Outgoing'),
        ],
      ),
    );
  }

  Widget _buildSegmentTab(String key, String label) {
    final isSelected = activeDirection == key;

    return Expanded(
      child: InkWell(
        onTap: () => onChanged(key),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? const Color(0xFF2C2E33) : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected
                  ? AppColors.primary
                  : (isDark
                        ? AppColors.textLightSecondary
                        : AppColors.textDarkSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

class CallsActiveFilterBar extends StatelessWidget {
  final Json filters;
  final bool isDark;
  final VoidCallback onClear;

  const CallsActiveFilterBar({
    super.key,
    required this.filters,
    required this.isDark,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final parts = <String>[];
    if (filters['direction'] == 'incoming') {
      parts.add(isArabic ? 'الاتجاه: الواردة' : 'Direction: Incoming');
    } else if (filters['direction'] == 'outgoing') {
      parts.add(isArabic ? 'الاتجاه: الصادرة' : 'Direction: Outgoing');
    }
    if (filters['connection_status'] == 'connected' ||
        filters['connection_status'] == 'probable') {
      parts.add(isArabic ? 'الحالة: تم الرد' : 'Status: Answered');
    } else if (filters['connection_status'] == 'unknown') {
      parts.add(isArabic ? 'الحالة: غير مؤكدة' : 'Status: Unconfirmed');
    }
    if (filters['mode'] == 'ios_standard') {
      parts.add('iOS Standard');
    } else if (filters['mode'] == 'standard') {
      parts.add(isArabic ? 'الوضع: قياسي' : 'Mode: Standard');
    } else if (filters['mode'] == 'advanced') {
      parts.add(isArabic ? 'الوضع: متقدم' : 'Mode: Advanced');
    }
    if (filters['contact_id'] != null) {
      parts.add(
        isArabic
            ? 'عميل: #${filters['contact_id']}'
            : 'Contact: #${filters['contact_id']}',
      );
    }
    if (filters['agent_id'] != null) {
      parts.add(
        isArabic
            ? 'موظف: #${filters['agent_id']}'
            : 'Agent: #${filters['agent_id']}',
      );
    }
    if (filters['conversation_id'] != null) {
      parts.add(
        isArabic
            ? 'محادثة: #${filters['conversation_id']}'
            : 'Conversation: #${filters['conversation_id']}',
      );
    }
    if (CallDates.range(filters) != null) {
      parts.add(CallDates.label(filters, isArabic: isArabic));
    }
    if (parts.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.filter_alt_rounded,
            size: 16,
            color: AppColors.primary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              parts.join('  ·  '),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            onTap: onClear,
            borderRadius: BorderRadius.circular(12),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
