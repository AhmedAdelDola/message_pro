import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../data/models/sim_call.dart';
import '../../../../data/models/user.dart';
import 'work_line_approval_dialog.dart';
import '../../../../data/repositories/sim_calls_repository.dart';
import '../../../../logic/calls/advanced_dialer.dart';
import '../../../../logic/calls/sim_incoming_service.dart';

/// Clean, self-contained section in CallsSettingsScreen for managing
/// approved incoming work lines, activation consent, 15-minute HMAC directory sync,
/// and Standard incoming call-log opt-in.
class IncomingWorkLineSection extends StatefulWidget {
  final CallScope scope;
  final AndroidDialer dialer;
  final CallCapabilities? capabilities;
  final VoidCallback onChanged;
  final bool isDefaultPhone;
  final bool callLogSupported;

  const IncomingWorkLineSection({
    super.key,
    required this.capabilities,
    required this.onChanged,
    required this.scope,
    required this.dialer,
    required this.isDefaultPhone,
    this.callLogSupported = false,
  });

  @override
  State<IncomingWorkLineSection> createState() =>
      _IncomingWorkLineSectionState();
}

class _IncomingWorkLineSectionState extends State<IncomingWorkLineSection> {
  final _incomingService = SimIncomingService();
  late final SimCallsRepository _api = SimCallsRepository(
    widget.scope,
    sl(),
    sl(),
  );

  bool _loading = true;
  bool _busy = false;
  bool _incomingSupported = false;
  bool _canManage = false;
  bool _standardIncoming = false;
  Set<String> _modes = const {};
  List<SimCallLine> _lines = const [];
  IncomingActivationState? _activeState;
  String? _error;
  Map<int, User> _agents = const {};
  bool _managementFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _generation = 0;
  int? _pendingStop;
  bool _unavailable = false;

  @override
  void didUpdateWidget(IncomingWorkLineSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_busy &&
        (oldWidget.capabilities != widget.capabilities ||
            oldWidget.isDefaultPhone != widget.isDefaultPhone ||
            oldWidget.dialer != widget.dialer)) {
      _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    final caps = widget.capabilities;
    final scope = widget.scope;
    final dialer = widget.dialer;
    try {
      final local = await _incomingService.load(scope);
      if (!mounted || generation != _generation) return;
      _activeState = local;
      _modes = caps?.modes ?? const {};
      _incomingSupported = caps?.incoming == true;
      _standardIncoming = await dialer.incomingStandardEnabled();
      if (!mounted || generation != _generation) return;
      var linesRes = _incomingSupported ? await _api.listLines() : null;
      if (!mounted || generation != _generation) return;
      if (local != null &&
          linesRes != null &&
          !linesRes.items.any(
            (line) => line.id == local.lineId && line.agentId == scope.agent,
          )) {
        await _incomingService.clear(scope, dialer: dialer);
        if (!mounted || generation != _generation) return;
        _activeState = null;
        _standardIncoming = false;
      }
      var managementFailed = false;
      final agents = <int, User>{};
      if (linesRes?.canManage == true) {
        try {
          final all = await _api.listLines(all: true);
          if (!mounted || generation != _generation) return;
          if (all.canManage) {
            linesRes = all;
            for (final agent in await _api.lineAgents()) {
              agents[agent.id] = agent;
            }
          } else {
            linesRes = (items: linesRes!.items, canManage: false);
          }
        } catch (_) {
          // An admin API failure must not prevent the owner from stopping tracking.
          managementFailed = true;
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _unavailable = caps == null;
        _lines = linesRes?.items ?? const [];
        _canManage = linesRes?.canManage ?? false;
        _managementFailed = managementFailed;
        _agents = agents;
        _loading = false;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _unavailable = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _activate(SimCallLine line) async {
    if (_busy || line.agentId != widget.scope.agent) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          isArabic ? 'تفعيل استقبال مكالمات العمل؟' : 'Activate work line?',
        ),
        content: Text(
          isArabic
              ? 'أؤكد أن الخط ${line.toNumber} مخصّص للعمل فقط. عند تفعيل التتبّع يطابق Message Pro المتصلين محليًا مع دليل عملاء شركتك، حتى في الخلفية عند استخدامه كتطبيق الهاتف. يرسل للخادم معرّفي العميل والخط ووقت المكالمة ونتيجتها ومدتها المتاحة، لعرض تقارير العمل للموظفين المصرّح لهم. لا تُرفع المكالمات الشخصية أو غير المطابقة ولا يُسجّل الصوت. يمكنك إيقاف التتبّع بإلغاء تفعيل الخط.'
              : 'I confirm that ${line.toNumber} is a dedicated work line. Message Pro matches callers on this device against the organization’s directory, including in the background as the default phone app. For matches, it sends customer and work line identifiers, time, outcome and available duration to the Message Pro server for authorized staff in your organization. Personal and unmatched calls are excluded. Audio is not recorded. Deactivate the line to stop tracking.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isArabic ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isArabic ? 'موافق وتفعيل' : 'Agree & Activate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.dialer.setIncomingStandard(false);
      final result = await _api.activateLine(line.id);
      final initial = IncomingActivationState(
        lineId: result.line.id,
        lineNumber: result.line.toNumber,
        activationToken: result.activationToken,
        activatedAt: result.line.activatedAt ?? DateTime.now().toUtc(),
      );
      final refreshed = await _incomingService.refreshDirectory(
        scope: widget.scope,
        api: _api,
        current: initial,
        modes: _modes,
        dialer: widget.dialer,
      );
      if (!mounted) return;
      setState(() => _activeState = refreshed);
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = isArabic
            ? 'تعذّر تفعيل خط العمل'
            : 'Could not activate work line',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deactivate(int id) async {
    if (_busy) return;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_activeState?.lineId == id) {
        await _incomingService.clear(widget.scope, dialer: widget.dialer);
        if (!mounted) return;
        setState(() {
          _activeState = null;
          _standardIncoming = false;
          _pendingStop = id;
        });
      }
      await _api.deactivateLine(id);
      if (!mounted) return;
      setState(() => _pendingStop = null);
      await _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _pendingStop == null
              ? (ar ? 'تعذّر الإيقاف' : 'Could not stop tracking')
              : (ar
                    ? 'تم الإيقاف على الجهاز وتعذّر تأكيده على الخادم'
                    : 'Stopped on device. Server confirmation failed.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshDirectory() async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final active = _activeState;
    if (active == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await _incomingService.refreshDirectory(
        scope: widget.scope,
        api: _api,
        current: active,
        modes: _modes,
        dialer: widget.dialer,
      );
      if (!mounted) return;
      setState(() => _activeState = updated);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = isArabic
            ? 'تعذّر تحديث دليل المطابقة'
            : 'Could not refresh matching directory',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleStandardIncoming(bool enable) async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    if (enable) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(
            isArabic
                ? 'السماح بقياس الوارد من سجل الهاتف؟'
                : 'Allow incoming call-log tracking?',
          ),
          content: Text(
            isArabic
                ? 'يقرأ Message Pro من سجل الهاتف رقم المتصل والخط والوقت والنوع والمدة للمكالمات الواردة الجديدة بعد موافقتك، حتى عند تحديث السجل في الخلفية. نطابق على الجهاز عملاء شركتك على خط العمل المفعّل فقط. نرسل معرّفي العميل والخط والوقت والنتيجة والمدة المتاحة لخادم Message Pro لعرض التقارير للمصرّح لهم في شركتك. لا نرفع سجل الهاتف أو المكالمات الشخصية أو غير المطابقة ولا نسجّل الصوت. يمكنك إيقاف قراءة الوارد من هنا، والرفض لا يمنع استقبال المكالمات.'
                : 'Message Pro reads the caller number, line, time, type and duration of new incoming call log entries after you agree, including during background refresh. We match customers locally on the activated work line. Only matched work reports (customer and line identifiers, time, outcome and available duration) are sent to the Message Pro server for authorized staff in your organization. No raw log, personal or unmatched calls are uploaded. No audio is recorded. Turn this off here at any time. Declining does not affect receiving calls.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isArabic ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isArabic ? 'متابعة' : 'Continue'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      if (enable && !await widget.dialer.phoneAccess()) {
        throw StateError('Phone access required');
      }
      if (!mounted) return;
      final result = await widget.dialer.setIncomingStandard(enable);
      if (enable && !result) {
        throw StateError('Call log permission unavailable');
      }
      if (!mounted) return;
      setState(() => _standardIncoming = result);
      widget.onChanged();
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = isArabic
            ? 'تعذّر تعديل إعداد تتبع الوارد'
            : 'Could not update incoming tracking setting',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showApproveLineDialog() async {
    if (_busy || !_canManage) return;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final agents = await _api.lineAgents();
      if (!mounted || !_canManage) return;
      if (agents.isEmpty) {
        setState(
          () => _error = ar
              ? 'لا يوجد موظفون متاحون في مساحة العمل.'
              : 'No employees available in this workspace.',
        );
        return;
      }
      setState(() => _agents = {for (final a in agents) a.id: a});
      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => WorkLineApprovalDialog(
          agents: agents,
          approve: (id, number) async {
            if (!mounted || !_canManage) throw StateError('Inactive workspace');
            await _api.approveLine(agentId: id, toNumber: number);
          },
        ),
      );
      if (saved == true && mounted) await _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = ar
              ? 'تعذّر تحميل الموظفين. اضغط على الإضافة للمحاولة مجددًا.'
              : 'Could not load employees. Tap add to retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLine(SimCallLine line) async {
    if (_busy || !_canManage) return;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final owner = _agents[line.agentId];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ar ? 'حذف خط العمل؟' : 'Remove work line?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (owner != null) Text(workAgentLabel(owner)),
            Text(line.toNumber, textDirection: TextDirection.ltr),
            const SizedBox(height: 12),
            Text(
              ar
                  ? 'سيتم سحب اعتماد الخط وإيقاف تتبّع الوارد عليه. لن تُحذف تقارير المكالمات السابقة.'
                  : 'Revoking approval stops incoming tracking on this line. Previous call reports are kept.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ar ? 'حذف' : 'Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_canManage || _busy) return;
    ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.revokeLine(line.id);
      if (!mounted) return;
      setState(() => _lines = _lines.where((l) => l.id != line.id).toList());
      if (_activeState?.lineId == line.id &&
          line.agentId == widget.scope.agent) {
        try {
          await _incomingService.clear(widget.scope, dialer: widget.dialer);
          if (!mounted) return;
          setState(() {
            _activeState = null;
            _standardIncoming = false;
          });
        } catch (_) {
          // Retry local cleanup against the owner's authoritative list below.
        }
      }
      await _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = ar
              ? 'تعذّر حذف الخط. حاول مرة أخرى.'
              : 'Could not remove the line. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final cardBg = isDark ? AppColors.darkCard : Colors.white;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;

    final activeId = _activeState?.lineId;
    if (_pendingStop != null ||
        _unavailable ||
        (activeId != null &&
            (!_incomingSupported || !_lines.any((l) => l.id == activeId)))) {
      final id = _pendingStop ?? activeId;
      return Card(
        child: Column(
          children: [
            ListTile(
              title: Text(
                isArabic ? 'مكالمات العمل الواردة' : 'Incoming work calls',
              ),
              subtitle: Text(
                _error ??
                    (isArabic
                        ? 'تعذّر تأكيد حالة الخط. اسحب للتحديث.'
                        : 'Line status unverified. Pull to retry.'),
              ),
            ),
            if (id != null)
              TextButton(
                onPressed: _busy ? null : () => _deactivate(id),
                child: Text(
                  _pendingStop == null
                      ? (isArabic ? 'إيقاف التتبّع' : 'Stop tracking')
                      : (isArabic
                            ? 'إعادة تأكيد الإيقاف'
                            : 'Retry server deactivation'),
                ),
              ),
          ],
        ),
      );
    }
    if (!_incomingSupported) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Material(
          color: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.call_received_rounded,
                  color: textSecondary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isArabic
                            ? 'مكالمات العمل الواردة'
                            : 'Incoming Work Calls',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isArabic
                            ? 'غير مفعّلة حالياً في مساحة العمل دي (features.sim_calls_incoming). تقدر تستقبل المكالمات عادي على هاتفك.'
                            : 'Not currently enabled in this workspace (features.sim_calls_incoming). Normal phone calls still work as usual.',
                        style: TextStyle(
                          fontSize: 12,
                          color: textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.call_received_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isArabic
                          ? 'مكالمات العمل الواردة'
                          : 'Incoming Work Calls',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  if (_canManage)
                    IconButton(
                      tooltip: isArabic ? 'اعتماد خط جديد' : 'Approve line',
                      onPressed: _busy ? null : _showApproveLineDialog,
                      icon: const Icon(
                        Icons.add_circle_outline_rounded,
                        color: AppColors.primary,
                        size: 21,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isArabic
                    ? 'تظهر تقارير الوارد المطابق للمصرّح لهم في شركتك. يمكنك استقبال المكالمات حتى لو أوقفت التتبّع.'
                    : 'Authorized staff can see matched incoming work reports. Turning tracking off does not prevent calls.',
                style: TextStyle(
                  fontSize: 12,
                  color: textSecondary,
                  height: 1.4,
                ),
              ),
              if (_managementFailed)
                TextButton(
                  onPressed: _busy ? null : _load,
                  child: Text(
                    isArabic
                        ? 'تعذّر تحميل كل بيانات الخطوط. إعادة المحاولة'
                        : 'Could not load all line details. Retry',
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(color: AppColors.danger, fontSize: 12),
                ),
              ],
              const SizedBox(height: 10),
              if (_lines.isEmpty)
                Text(
                  isArabic
                      ? 'لا توجد خطوط عمل معتمدة لهذا الحساب حالياً.'
                      : 'No approved work lines for your account yet.',
                  style: TextStyle(fontSize: 12.5, color: textSecondary),
                )
              else
                for (final line in _lines) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkSurface
                          : AppColors.lightSurface2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_agents[line.agentId] case final owner?)
                                Text(
                                  workAgentLabel(owner),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              Text(
                                line.toNumber,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _activeState?.lineId == line.id
                                    ? (isArabic
                                          ? 'مفعّل على هذا الجهاز'
                                          : 'Activated on this device')
                                    : (line.isActivated
                                          ? (isArabic
                                                ? 'مفعّل (بجهاز آخر أو بحاجة لتحديث)'
                                                : 'Activated')
                                          : (isArabic
                                                ? 'بانتظار تفعيل الموظف'
                                                : 'Waiting for activation')),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: _activeState?.lineId == line.id
                                      ? AppColors.success
                                      : textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (line.agentId == widget.scope.agent &&
                            _activeState?.lineId == line.id)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _deactivate(line.id),
                            child: Text(
                              isArabic ? 'إيقاف' : 'Deactivate',
                              style: const TextStyle(color: AppColors.danger),
                            ),
                          )
                        else if (line.agentId == widget.scope.agent)
                          FilledButton(
                            onPressed: _busy ? null : () => _activate(line),
                            child: Text(isArabic ? 'تفعيل' : 'Activate'),
                          ),
                        if (_canManage)
                          IconButton(
                            tooltip: isArabic
                                ? 'حذف خط العمل'
                                : 'Remove work line',
                            onPressed: _busy ? null : () => _removeLine(line),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: AppColors.danger,
                              size: 21,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              if (_activeState != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _activeState!.isDirectoryFresh
                            ? (isArabic
                                  ? 'دليل المطابقة محدّث (${_activeState!.directory.length})'
                                  : 'Directory fresh (${_activeState!.directory.length} entries)')
                            : (isArabic
                                  ? 'دليل المطابقة منتهي — يلزم التحديث'
                                  : 'Directory expired — refresh required'),
                        style: TextStyle(
                          fontSize: 12,
                          color: _activeState!.isDirectoryFresh
                              ? AppColors.success
                              : const Color(0xFFFA8900),
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _refreshDirectory,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(isArabic ? 'تحديث' : 'Refresh'),
                    ),
                  ],
                ),
              ],
              if (_activeState != null &&
                  widget.callLogSupported &&
                  !widget.isDefaultPhone &&
                  _modes.contains('standard')) ...[
                Divider(color: borderColor, height: 18),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _standardIncoming,
                  onChanged: _busy ? null : _toggleStandardIncoming,
                  title: Text(
                    isArabic
                        ? 'تتبّع الوارد في الوضع القياسي (Standard)'
                        : 'Track incoming in Standard mode',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  subtitle: Text(
                    isArabic
                        ? 'يرسل تقارير الوارد المطابق بعد موافقتك فقط.'
                        : 'Syncs matched incoming work reports after you agree.',
                    style: TextStyle(fontSize: 11.5, color: textSecondary),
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
