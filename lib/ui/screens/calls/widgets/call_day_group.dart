import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/sim_call.dart';
import 'call_filters.dart';
import 'call_tile.dart';

class CallDayHeader extends StatelessWidget {
  final DateTime at;
  final bool timeline;
  const CallDayHeader(this.at, {super.key, this.timeline = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final now = DateTime.now();
    final label = DateUtils.isSameDay(now, at)
        ? (isArabic ? 'اليوم' : 'Today')
        : DateUtils.isSameDay(CallDates.shift(now, -1), at)
        ? (isArabic ? 'أمس' : 'Yesterday')
        : DateFormat(
            isArabic ? 'EEEE، d MMM' : 'EEEE, MMM d',
            Localizations.localeOf(context).languageCode,
          ).format(at);

    if (timeline) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xff26272d) : const Color(0xfff1f5f9),
            borderRadius: BorderRadius.circular(50),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: isDark
              ? AppColors.textLightSecondary
              : AppColors.textDarkSecondary,
        ),
      ),
    );
  }
}

class CallDayGroupList extends StatelessWidget {
  final List<SimCall> calls;
  final int? expandedCallId;
  final CallScope scope;
  final bool busy;
  final ValueChanged<int> onToggleExpand;
  final ValueChanged<SimCall> onInfo;
  final ValueChanged<SimCall> onCall;
  final ValueChanged<SimCall> onMessage;
  final ValueChanged<SimCall> onHistory;
  final ValueChanged<SimCall> onEdit;

  const CallDayGroupList({
    super.key,
    required this.calls,
    required this.expandedCallId,
    required this.scope,
    required this.busy,
    required this.onToggleExpand,
    required this.onInfo,
    required this.onCall,
    required this.onMessage,
    required this.onHistory,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final groupBg = isDark ? const Color(0xFF15161A) : AppColors.lightSurface2;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : AppColors.lightBorder;

    final children = <Widget>[];
    final buffer = <SimCall>[];

    void flushBuffer() {
      if (buffer.isEmpty) return;
      final items = List<SimCall>.of(buffer);
      buffer.clear();
      children.add(
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: groupBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, c) in items.indexed) ...[
                CallTile(
                  call: c,
                  timeline: false,
                  expanded: false,
                  hideDivider: true,
                  editable: c.editable(scope),
                  busy: busy,
                  onTap: () => onToggleExpand(c.id),
                  onInfo: () => onInfo(c),
                  onCall: () => onCall(c),
                  onMessage: () => onMessage(c),
                  onHistory: () => onHistory(c),
                  onEdit: () => onEdit(c),
                ),
                if (i < items.length - 1)
                  Divider(
                    height: 1,
                    thickness: 0.6,
                    indent: 46,
                    endIndent: 16,
                    color: borderColor,
                  ),
              ],
            ],
          ),
        ),
      );
    }

    for (final c in calls) {
      if (c.id == expandedCallId) {
        flushBuffer();
        children.add(
          CallTile(
            call: c,
            timeline: false,
            expanded: true,
            hideDivider: true,
            editable: c.editable(scope),
            busy: busy,
            onTap: () => onToggleExpand(c.id),
            onInfo: () => onInfo(c),
            onCall: () => onCall(c),
            onMessage: () => onMessage(c),
            onHistory: () => onHistory(c),
            onEdit: () => onEdit(c),
          ),
        );
      } else {
        buffer.add(c);
      }
    }
    flushBuffer();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, w) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          w,
        ],
      ],
    );
  }
}
