import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'widgets/call_day_group.dart';
import 'ios_work_call.dart';
import 'ios_diagnostics.dart';
import 'widgets/call_details_sheet.dart';
import 'widgets/call_filters.dart';
import 'widgets/call_formatters.dart';
import 'widgets/call_tile.dart';
import 'widgets/calls_header_controls.dart';
import 'widgets/dialpad_sheet.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/di/injection_container.dart';
import '../../../data/repositories/contact_repository.dart';
import '../../../logic/auth/auth_cubit.dart';
import '../../../logic/calls/advanced_dialer.dart';
import '../../../logic/calls/calls_cubit.dart';
import '../../../logic/calls/calls_state.dart';
import '../../../logic/conversation/conversation_cubit.dart';
import '../../../data/models/sim_call.dart';
import '../../widgets/app_bar_progress_bar.dart';
import '../../widgets/empty_state_widget.dart';
import '../chat/chat_screen.dart';
import '../contacts/contact_details_screen.dart';
import '../settings/calls_settings_screen.dart';

class CallsScreen extends StatelessWidget {
  final int? contact;
  final String? phone;
  const CallsScreen({super.key, this.contact, this.phone});

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final user = context.select((AuthCubit c) => c.currentUser);
    if (kIsWeb || user == null) {
      return EmptyStateWidget(
        icon: Icons.phone_disabled_rounded,
        title: isArabic ? 'المكالمات غير متاحة' : 'Calls unavailable',
        description: isArabic
            ? 'ميزة مكالمات العمل غير مفعّلة على هذا الجهاز أو مساحة العمل.'
            : 'Work calls are not enabled on this device or workspace.',
      );
    }
    final scope = CallScope(user.accountId, user.id);
    return BlocProvider(
      key: ValueKey('${scope.key}:$contact'),
      create: (_) => sl<CallsCubit>(param1: scope, param2: contact)..start(),
      child: _History(phone: phone),
    );
  }
}

class _History extends StatefulWidget {
  final String? phone;
  const _History({this.phone});

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> with WidgetsBindingObserver {
  CallsCubit get cubit => context.read<CallsCubit>();
  bool busy = false;
  int? _expandedCallId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) cubit.refresh();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (_) {
      if (mounted) {
        final isArabic = Localizations.localeOf(context).languageCode == 'ar';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic ? 'تعذّر إتمام العملية' : 'Could not complete action',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(SimCall c) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    var value = c.note ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          isArabic ? 'ملاحظة المكالمة' : 'Call note',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          maxLength: 4000,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: isArabic
                ? 'اكتب ملاحظة عن المكالمة...'
                : 'Write a note about the call...',
          ),
          onChanged: (v) => value = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, value),
            child: Text(isArabic ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
    if (result != null && mounted) await cubit.save(c, result);
  }

  Future<void> filter() async {
    if (busy) return;
    final result = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          CallFilters(cubit.filters, datesOnly: cubit.contact != null, iosEnabled: cubit.state.access?.modes.contains('ios_standard') == true),
    );
    if (result != null && mounted) {
      cubit.filters = result;
      await run(() => cubit.refresh());
    }
  }

  Future<void> setConnectionStatus(String status) async {
    if (busy) return;
    final updated = Json.of(cubit.filters);
    if (status.isEmpty) {
      updated.remove('connection_status');
    } else {
      updated['connection_status'] = status;
    }
    cubit.filters = updated;
    await run(() => cubit.refresh());
  }

  Future<void> setDirection(String direction) async {
    if (busy) return;
    final updated = Json.of(cubit.filters);
    if (direction.isEmpty) {
      updated.remove('direction');
    } else {
      updated['direction'] = direction;
    }
    cubit.filters = updated;
    await run(() => cubit.refresh());
  }

  Future<void> clearAllFilters() async {
    if (busy) return;
    cubit.filters = {};
    await run(() => cubit.refresh());
  }

  Future<void> openDialpad() => DialpadSheet.show(
    context: context,
    initialNumber: widget.phone,
    trackedWorkCall: false,
    onCall: (number) => run(() async {
      final dialer = cubit.dialer;
      if (dialer is! AndroidDialer ||
          !await dialer.phoneAccess() ||
          !mounted ||
          !await dialer.dialDirect(number)) {
        throw StateError('Dialer unavailable');
      }
    }),
  );

  Future<void> _callBack(SimCall c) async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final phone = c.customerNumber?.trim() ?? '';
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'لا يوجد رقم هاتف متاح لهذه المكالمة'
                : 'No phone number available for this call',
          ),
        ),
      );
      return;
    }
    final dialer = cubit.dialer;
    final access = cubit.state.access;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      if (access?.allowed != true) throw StateError('Access denied');
      await openIOSWorkCall(context,cubit.scope,c.contact,phone,
          conversationId:c.conversationId,redial:true);
      return;
    }
    if (dialer is AndroidDialer) {
      final isDefault = await dialer.isDefault();
      if (c.contact > 0 && access != null && access.allowed) {
        if (isDefault && access.canDial) {
          final accepted = await dialer.start(
            c.contact,
            phone,
            conversationId: c.conversationId,
            allowStandard: access.supportsStandard,
            allowAdvanced: access.supportsAdvanced,
            origin: 'work_redial',
          );
          if (!accepted && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic ? 'تعذّر بدء المكالمة' : 'Could not start call',
                ),
              ),
            );
          }
          return;
        }
        if (!isDefault && access.supportsStandard) {
          if (!await dialer.phoneAccess()) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    isArabic
                        ? 'اسمح بإذن الهاتف لاختيار الشريحة والاتصال'
                        : 'Allow phone permission to select a SIM and call',
                  ),
                ),
              );
            }
            return;
          }
          final accepted = await dialer.start(
            c.contact,
            phone,
            conversationId: c.conversationId,
            allowStandard: true,
            allowAdvanced: access.supportsAdvanced,
            origin: 'work_redial',
          );
          if (!accepted && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic ? 'تعذّر بدء المكالمة' : 'Could not start call',
                ),
              ),
            );
          }
          return;
        }
      }
      if (await dialer.phoneAccess() && mounted) {
        final ok = await dialer.dialDirect(phone);
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isArabic ? 'تعذّر بدء المكالمة' : 'Could not start call',
              ),
            ),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const CallsSettingsScreen()));
    if (mounted) await cubit.refresh();
  }

  Future<void> _openConversation(SimCall c) async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final contactId = c.contact;
    if (contactId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'لا توجد محادثة مرتبطة بهذه المكالمة'
                : 'No conversation linked to this call',
          ),
        ),
      );
      return;
    }
    try {
      final convs = context.read<ConversationCubit>().state.conversations;
      final existing = convs
          .where((conv) => conv.contact.id == contactId)
          .firstOrNull;
      if (existing != null && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ChatScreen(conversation: existing)),
        );
        return;
      }
    } catch (_) {
      // ConversationCubit might not be mounted.
    }

    final repo = sl<IContactRepository>();
    final convRes = await repo.getContactConversations(contactId);
    final foundConv = convRes.fold((_) => null, (list) => list.firstOrNull);
    if (!mounted) return;
    if (foundConv != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ChatScreen(conversation: foundConv)),
      );
      return;
    }

    final contactRes = await repo.getContact(contactId);
    if (!mounted) return;
    contactRes.fold(
      (_) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'لا توجد محادثة لهذا العميل حالياً'
                : 'No conversation for this contact right now',
          ),
        ),
      ),
      (contact) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ContactDetailsScreen(contact: contact),
        ),
      ),
    );
  }

  void _openContactCalls(SimCall c) {
    if (c.contact <= 0) return;
    final title =
        c.contactName ??
        formatPhoneNumber(
          c.displayCustomerNumber,
          isArabic: Localizations.localeOf(context).languageCode == 'ar',
        );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: CallsScreen(contact: c.contact, phone: c.customerNumber),
        ),
      ),
    );
  }

  void showCallDetails(SimCall c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CallDetailsSheet(
        call: c,
        editable: c.editable(cubit.scope),
        onEditNote: () {
          Navigator.pop(context);
          run(() => edit(c));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bgColor = isDark
        ? AppColors.darkBackground
        : AppColors.lightBackground;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final isEmbedded = cubit.contact != null;

    return ColoredBox(
      color: bgColor,
      child: SafeArea(
        top: !isEmbedded,
        bottom: !isEmbedded,
        child: BlocBuilder<CallsCubit, CallsState>(
          builder: (context, s) {
            final access = s.access;

            final hasActiveFilters = cubit.filters.isNotEmpty;

            return Column(
              children: [
                if (!isEmbedded)
                  Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: borderColor, width: 1),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isArabic ? 'مكالمات العمل' : 'Work Calls',
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (defaultTargetPlatform == TargetPlatform.iOS)
                              IconButton(
                                tooltip: isArabic ? 'تشخيص المحاولات' : 'Attempt diagnostics',
                                icon: const Icon(Icons.monitor_heart_outlined),
                                onPressed: () {
                                  final scope = cubit.scope;
                                  Navigator.of(context).push(MaterialPageRoute(
                                    builder: (_) => IOSDiagnostics(scope)));
                                },
                              ),
                            // IconButton(
                            //   tooltip: 'لوحة الأرقام',
                            //   icon: Icon(
                            //     Icons.dialpad_rounded,
                            //     color: textPrimary,
                            //     size: 21,
                            //   ),
                            //   onPressed: openDialpad,
                            // ),
                            if (access != null)
                              CallsFilterActionButton(
                                hasActiveFilters: hasActiveFilters,
                                color: hasActiveFilters
                                    ? AppColors.primary
                                    : textPrimary,
                                onPressed: filter,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                LinearHeaderLoader(isLoading: s.loading || busy),
                Expanded(
                  child: s.loading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: AppColors.primary,
                            strokeWidth: 2.5,
                          ),
                        )
                      : RefreshIndicator(
                          color: AppColors.primary,
                          onRefresh: () => cubit.refresh(),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.zero,
                            children: [
                              if (isEmbedded)
                                Center(
                                  child: TextButton.icon(
                                    icon: const Icon(
                                      Icons.calendar_today_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      CallDates.label(
                                        cubit.filters,
                                        isArabic: isArabic,
                                      ),
                                    ),
                                    onPressed: busy ? null : filter,
                                  ),
                                ),
                              if (access == null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 32),
                                  child: EmptyStateWidget(
                                    icon: Icons.phone_locked_rounded,
                                    title: isArabic
                                        ? 'المكالمات غير متاحة'
                                        : 'Calls unavailable',
                                    description:
                                        s.error ??
                                        (isArabic
                                            ? 'المكالمات غير متاحة في مساحة العمل دي'
                                            : 'Calls are not available in this workspace'),
                                    buttonText: isArabic
                                        ? 'إعادة المحاولة'
                                        : 'Retry',
                                    onButtonPressed: () =>
                                        run(() => cubit.refresh()),
                                  ),
                                ),
                              if (access != null) ...[
                                if (!isEmbedded) ...[
                                  CallsDirectionTabBar(
                                    activeDirection:
                                        (cubit.filters['direction'] ?? '')
                                            .toString(),
                                    onChanged: setDirection,
                                    isDark: isDark,
                                  ),
                                  CallsActiveFilterBar(
                                    filters: cubit.filters,
                                    isDark: isDark,
                                    onClear: clearAllFilters,
                                  ),
                                  if (access.allowed && !access.hasAnyTracking)
                                    CallsSetupBanner(
                                      busy: busy,
                                      onSetup: () => run(() async {
                                        await Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                const CallsSettingsScreen(),
                                          ),
                                        );
                                        if (mounted) await cubit.refresh();
                                      }),
                                    ),
                                ],
                                if (s.calls.isEmpty)
                                  EmptyStateWidget(
                                    icon: Icons.call_end_outlined,
                                    title: isArabic
                                        ? 'لا توجد مكالمات مطابقة'
                                        : 'No matching calls',
                                    description: hasActiveFilters
                                        ? (isArabic
                                              ? 'جرّب تعديل أو مسح الفلاتر لعرض المزيد من النتائج.'
                                              : 'Try adjusting or clearing filters to see more results.')
                                        : (isArabic
                                              ? 'ستظهر مكالمات العمل المسجّلة هنا تلقائياً.'
                                              : 'Logged work calls will appear here automatically.'),
                                    buttonText: hasActiveFilters
                                        ? (isArabic
                                              ? 'مسح الفلاتر'
                                              : 'Clear filters')
                                        : null,
                                    onButtonPressed: hasActiveFilters
                                        ? clearAllFilters
                                        : null,
                                  )
                                else if (isEmbedded)
                                  for (final (i, c) in s.calls.indexed) ...[
                                    if (i == 0 ||
                                        !DateUtils.isSameDay(
                                          c.at,
                                          s.calls[i - 1].at,
                                        ))
                                      CallDayHeader(c.at, timeline: true),
                                    CallTile(
                                      call: c,
                                      timeline: true,
                                      expanded: false,
                                      hideDivider: true,
                                      editable: c.editable(cubit.scope),
                                      busy: busy,
                                      onTap: () => showCallDetails(c),
                                      onInfo: () => showCallDetails(c),
                                      onCall: () => run(() => _callBack(c)),
                                      onMessage: () =>
                                          run(() => _openConversation(c)),
                                      onHistory: () => _openContactCalls(c),
                                      onEdit: () => run(() => edit(c)),
                                    ),
                                  ]
                                else
                                  for (final group in groupCallsByDay(
                                    s.calls,
                                  )) ...[
                                    CallDayHeader(group.first.at),
                                    CallDayGroupList(
                                      calls: group,
                                      expandedCallId: _expandedCallId,
                                      scope: cubit.scope,
                                      busy: busy,
                                      onToggleExpand: (id) => setState(() {
                                        _expandedCallId = _expandedCallId == id
                                            ? null
                                            : id;
                                      }),
                                      onInfo: showCallDetails,
                                      onCall: (c) => run(() => _callBack(c)),
                                      onMessage: (c) =>
                                          run(() => _openConversation(c)),
                                      onHistory: _openContactCalls,
                                      onEdit: (c) => run(() => edit(c)),
                                    ),
                                  ],
                                if (s.cursor != null)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 16,
                                    ),
                                    child: Center(
                                      child: TextButton(
                                        onPressed: busy
                                            ? null
                                            : () => run(
                                                () => cubit.refresh(more: true),
                                              ),
                                        child: busy
                                            ? const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: AppColors.primary,
                                                    ),
                                              )
                                            : Text(
                                                isArabic
                                                    ? 'عرض المزيد'
                                                    : 'Load more',
                                                style: const TextStyle(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 14,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
