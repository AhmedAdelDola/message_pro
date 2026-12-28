import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/constants/app_colors.dart';
import '../../../data/models/sim_call.dart';
import '../../../logic/auth/auth_cubit.dart';
import '../../../logic/calls/advanced_dialer.dart';
import '../../widgets/app_bar_progress_bar.dart';
import 'widgets/incoming_work_line_section.dart';
import '../calls/ios_diagnostics.dart';

import '../../../core/di/injection_container.dart';
import '../../../data/repositories/sim_calls_repository.dart';
import '../../../logic/calls/call_settings_status.dart';

class CallsSettingsScreen extends StatelessWidget {
  const CallsSettingsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final user = context.select((AuthCubit c) => c.currentUser);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS && user != null) {
      final scope = CallScope(user.accountId, user.id);
      return IOSDiagnostics(scope, key: ValueKey(scope.key));
    }
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        user == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(
            Localizations.localeOf(context).languageCode == 'ar'
                ? 'إعدادات الشريحة متاحة على أندرويد فقط'
                : 'SIM settings require Android',
          ),
        ),
      );
    }
    final scope = CallScope(user.accountId, user.id);
    return _Settings(key: ValueKey(scope.key), dialer: AndroidDialer(scope));
  }
}

class _Settings extends StatefulWidget {
  final AndroidDialer dialer;
  const _Settings({super.key, required this.dialer});
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> with WidgetsBindingObserver {
  bool _busy = false, _loading = true, _failed = false;
  CallSettingsStatus _status = CallSettingsStatus(const {});
  CallCapabilities? _caps;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy && !_loading) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus({bool server = true}) async {
    final current = ++_generation;
    try {
      final status = await widget.dialer.settingsStatus();
      if (!mounted || current != _generation) return;
      setState(() {
        _status = status;
        _failed = false;
        _loading = false;
      });
      if (server && status.native) {
        CallCapabilities? caps;
        try {
          caps = await SimCallsRepository(
            widget.dialer.scope,
            sl(),
            sl(),
          ).authorizeCapabilities();
        } catch (_) {
          caps = null;
        }
        if (mounted && current == _generation) setState(() => _caps = caps);
      }
    } catch (_) {
      if (mounted && current == _generation) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ar
                  ? 'تعذّر إتمام الخطوة. راجع الأذونات من إعدادات التطبيق.'
                  : 'Could not complete this step. Check app permissions.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) await _refreshStatus(server: _caps == null);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeStandard(bool enable) async {
    final dialer = widget.dialer;
    if (_busy || !_status.callLog) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    if (enable) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(
            isArabic
                ? 'السماح بقياس مكالمات العمل؟'
                : 'Allow work call measurement?',
          ),
          content: Text(
            isArabic
                ? 'عند تفعيل قياس مكالمات العمل، يقرأ Message Pro حتى في الخلفية بيانات المكالمات الصادرة القريبة من وقت اتصالك من الشات لمطابقة الرقم والشريحة ومعرفة النتيجة والمدة. نرسل بيانات محاولة العمل ورقم العميل ورقم خط العمل إن توفر والوقت والنتيجة والمدة المتاحة إلى خادم Message Pro لعرضها للموظفين المصرّح لهم في شركتك. لا نرفع سجل هاتفك بالكامل ولا نسجّل صوت المكالمة. تقدر توقف القياس من الإعدادات. رفض قراءة السجل لا يمنع حفظ محاولة العمل نفسها.'
                : 'When you enable work call measurement, Message Pro checks recent outgoing call entries, including in the background, around a call you start from chat to match the number and line and determine the outcome and duration. We send the work attempt, customer number, work line number when available, time, outcome and available duration to the Message Pro server for authorized staff in your organization. We do not upload your entire call log or record call audio. You can turn measurement off in Settings. Declining call log access does not prevent the work attempt itself from being saved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isArabic ? 'رفض' : 'Decline'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isArabic ? 'موافق ومتابعة' : 'Accept & Continue'),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    await _run(() async {
      if (enable && !await dialer.phoneAccess()) throw StateError('Phone');
      if (!mounted) return;
      if (await dialer.setStandard(enable) != enable) throw StateError('Log');
    });
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    String t(String a, String b) => ar ? a : b;
    final d = widget.dialer, s = _status, c = _caps;
    final standard =
        c?.allowed == true && c!.modes.contains('standard') && s.callLog;
    final advanced = c?.allowed == true && c!.modes.contains('advanced');
    final title = s.transition
        ? t('جارٍ تغيير تطبيق الهاتف', 'Changing default phone app')
        : s.isDefault
        ? (s.lockScreenReady
              ? t('تطبيق الهاتف الافتراضي جاهز', 'Default phone app ready')
              : t(
                  'راجع إعدادات استقبال المكالمات',
                  'Review incoming call settings',
                ))
        : standard && s.standardReady
        ? t('قياس الصادر من السجل مفعّل', 'Outgoing measurement enabled')
        : t('الاتصال باستخدام تطبيق الهاتف', 'Calls use your phone app');
    Widget check(bool ok, String label) => ListTile(
      dense: true,
      leading: Icon(
        ok ? Icons.check_circle : Icons.radio_button_unchecked,
        color: ok ? Colors.green : null,
      ),
      title: Text(label),
    );
    Widget setting(
      bool ok,
      String label,
      String hint,
      Future<void> Function()? action,
    ) => ListTile(
      leading: Icon(
        ok ? Icons.check_circle : Icons.error_outline_rounded,
        color: ok ? Colors.green : Colors.orange,
      ),
      title: Text(label),
      subtitle: Text(hint),
      trailing: action == null ? null : const Icon(Icons.chevron_right),
      onTap: _busy || action == null ? null : () => _run(action),
    );
    Widget card(List<Widget> children) => Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(children: children),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(t('إعدادات المكالمات', 'Call settings')),
        bottom: AppBarProgressBar(
          isLoading: _busy || _loading,
          idleBorderColor: Theme.of(context).dividerColor,
          height: 2.5,
        ),
      ),
      body: _loading
          ? const SizedBox.shrink()
          : RefreshIndicator(
              onRefresh: _refreshStatus,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_failed || !s.native)
                    ListTile(
                      title: Text(
                        _failed
                            ? t('تعذّر قراءة الإعدادات', 'Settings unavailable')
                            : t(
                                'المكالمات تحتاج أندرويد 10 أو أحدث ونسخة تدعم الاتصال',
                                'Calls require Android 10+ and a supported build',
                              ),
                      ),
                      onTap: _refreshStatus,
                    )
                  else ...[
                    card([
                      ListTile(
                        leading: const Icon(
                          Icons.phone_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(title),
                        subtitle: Text(
                          c == null
                              ? t(
                                  'لم يتم التحقق من صلاحيات مساحة العمل. اسحب للتحديث.',
                                  'Workspace access unverified. Pull to retry.',
                                )
                              : !c.allowed
                              ? t(
                                  'حسابك لا يسمح بمكالمات العمل الصادرة',
                                  'Your account cannot place work calls',
                                )
                              : s.isDefault && !advanced
                              ? t(
                                  'الوضع المتقدم غير متاح لمساحة العمل',
                                  'Advanced unavailable for this workspace',
                                )
                              : s.isDefault
                              ? t(
                                  'ينطبق اختيار تطبيق الهاتف على كل المكالمات',
                                  'Default phone app applies to all calls',
                                )
                              : t(
                                  'اختيار التطبيق الافتراضي اختياري للوضع القياسي',
                                  'Standard does not require changing the default app',
                                ),
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.sim_card_outlined),
                        title: Text(t('شريحة الاتصال', 'Outgoing SIM')),
                        subtitle: Text(
                          s.phoneReady
                              ? s.line ?? '—'
                              : t(
                                  'يتطلب أذونات الهاتف',
                                  'Phone permissions needed',
                                ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy
                            ? null
                            : () => _run(() async {
                                if (!await d.phoneAccess()) {
                                  throw StateError('Phone');
                                }
                                if (mounted) await d.chooseLine();
                              }),
                      ),
                      if (s.callLog &&
                          (standard || s.optedIn) &&
                          (!s.isDefault || s.optedIn))
                        SwitchListTile(
                          value: s.optedIn,
                          onChanged:
                              _busy ||
                                  (!s.optedIn &&
                                      (s.transition ||
                                          s.isDefault ||
                                          !standard))
                              ? null
                              : _changeStandard,
                          title: Text(
                            t(
                              'قياس مكالمات العمل الصادرة من السجل',
                              'Measure outgoing work calls from the log',
                            ),
                          ),
                          subtitle: Text(
                            s.optedIn && (!s.standardReady || !standard)
                                ? t(
                                    'التفضيل محفوظ. القياس غير مؤكد، راجع الوضع والأذونات وصلاحيات الحساب.',
                                    'Preference saved. Check mode, permissions and workspace access.',
                                  )
                                : t(
                                    'للمكالمات التي تبدأها من داخل التطبيق فقط',
                                    'Only for work calls started in the app',
                                  ),
                          ),
                        ),
                    ]),
                    card([
                      ListTile(
                        leading: const Icon(
                          Icons.phone_in_talk_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          t('استقبال المكالمات', 'Incoming phone calls'),
                        ),
                        subtitle: Text(
                          t(
                            'إعدادات الهاتف لكل المكالمات. لا تحتاج قراءة سجل المكالمات لإظهار البانر.',
                            'Applies to all calls. The banner does not require call log access.',
                          ),
                        ),
                      ),
                      setting(
                        s.isDefault,
                        t('تطبيق الهاتف الافتراضي', 'Default phone app'),
                        s.isDefault
                            ? t(
                                'Message Pro • اضغط لتغيير التطبيق',
                                'Message Pro • Tap to change',
                              )
                            : t(
                                'اختار Message Pro لعرض الوارد والرد عليه',
                                'Select Message Pro to answer incoming calls',
                              ),
                        s.transition
                            ? null
                            : s.isDefault
                            ? d.openDefaultApps
                            : d.requestDialerRole,
                      ),
                      setting(
                        s.phoneReady,
                        t('أذونات الهاتف', 'Phone permissions'),
                        s.phoneReady
                            ? t(
                                'إجراء المكالمات وقراءة حالة الهاتف',
                                'Calling and phone state allowed',
                              )
                            : t(
                                'اضغط للسماح. لو رفضت قبل كده راجع أذونات التطبيق.',
                                'Tap to allow. If previously denied, check app permissions.',
                              ),
                        s.phoneReady
                            ? d.openAppSettings
                            : () async {
                                if (!await d.phoneAccess()) {
                                  await d.openAppSettings();
                                }
                              },
                      ),
                      setting(
                        s.notifications,
                        t('السماح بالإشعارات', 'Allow notifications'),
                        s.notifications
                            ? t(
                                'مسموح • اضغط لإدارة الإشعارات',
                                'Allowed • Manage notifications',
                              )
                            : t(
                                'فعّل إشعارات Message Pro',
                                'Enable Message Pro notifications',
                              ),
                        d.openNotifications,
                      ),
                      setting(
                        s.bannerHigh,
                        t('بانر المكالمات الواردة', 'Incoming call banner'),
                        t(
                          'اختار تنبيه وفعّل العرض كنافذة منبثقة لو متاح. حالة الأولوية لا تؤكد إعداد النوافذ المنبثقة على كل الأجهزة.',
                          'Choose Alert and enable Show as pop-up if available. High priority alone cannot verify device pop-up settings.',
                        ),
                        d.openIncomingChannel,
                      ),
                      if (s.fullScreenConfigurable)
                        setting(
                          s.fullScreen,
                          t(
                            'شاشة المكالمة فوق شاشة القفل',
                            'Full-screen calls when locked',
                          ),
                          s.fullScreen
                              ? t(
                                  'مسموح عند قفل الشاشة',
                                  'Allowed while locked',
                                )
                              : t(
                                  'اسمح بالتنبيهات بملء الشاشة للمكالمات الواردة',
                                  'Allow full-screen alerts for incoming calls',
                                ),
                          d.openFullScreenSettings,
                        ),
                      if (s.dnd)
                        setting(
                          false,
                          t('عدم الإزعاج مفعّل', 'Do Not Disturb is on'),
                          t(
                            'قد يمنع البانر. راجع استثناءات المكالمات.',
                            'May suppress banners. Check call exceptions.',
                          ),
                          d.openSoundSettings,
                        ),
                      setting(
                        s.proximity,
                        t('اختبار حساس القرب', 'Test proximity sensor'),
                        t(
                          'قرّب إيدك من أعلى الشاشة وابعدها. لا يحتاج إذن إضافي.',
                          'Cover and uncover the top of the phone. No extra permission needed.',
                        ),
                        d.testProximity,
                      ),
                    ]),
                    IncomingWorkLineSection(
                      scope: d.scope,
                      dialer: d,
                      isDefaultPhone: s.isDefault || s.transition,
                      callLogSupported: s.callLog,
                      capabilities: c,
                      onChanged: () => _refreshStatus(server: false),
                    ),
                    card([
                      check(s.phone, t('إجراء المكالمات', 'Make calls')),
                      check(
                        s.state,
                        t('قراءة حالة الهاتف', 'Read phone state'),
                      ),
                      ListTile(
                        title: Text(
                          t(
                            'قراءة رقم خط العمل (اختياري)',
                            'Read work line number (optional)',
                          ),
                        ),
                        subtitle: Text(
                          s.numbers
                              ? t(
                                  'مسموح إن أتاحه المشغّل',
                                  'Allowed when provided by carrier',
                                )
                              : t(
                                  'بدون الإذن قد يظهر الرقم غير متاح',
                                  'Without access the number may be unavailable',
                                ),
                        ),
                        trailing: s.numbers
                            ? const Icon(
                                Icons.check_circle,
                                color: Colors.green,
                              )
                            : null,
                        onTap: s.numbers || _busy
                            ? null
                            : () => _run(d.requestLineNumber),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => _run(d.openAppSettings),
                        child: Text(
                          t('إدارة أذونات التطبيق', 'Manage app permissions'),
                        ),
                      ),
                    ]),
                  ],
                ],
              ),
            ),
    );
  }
}
