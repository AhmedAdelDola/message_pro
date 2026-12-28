import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../../data/models/sim_call.dart';
import '../../../logic/auth/auth_cubit.dart';
import 'ios_work_call.dart';

class IOSDiagnostics extends StatefulWidget {
  final CallScope scope;
  const IOSDiagnostics(this.scope, {super.key});
  @override
  State<IOSDiagnostics> createState() => _DiagnosticsState();
}

class _DiagnosticsState extends State<IOSDiagnostics>
    with WidgetsBindingObserver {
  late final calls = iosCalls(widget.scope);
  List<Json> rows = [];
  bool loading = true, failed = false, busy = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    read();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => read());
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) read();
  }

  Future<void> read() async {
    if (busy ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    busy = true;
    try {
      rows = await calls.diagnostics();
      failed = false;
    } catch (_) {
      failed = true;
      rows = [];
    } finally {
      busy = false;
      if (mounted) setState(() => loading = false);
    }
  }

  String time(Object? value) {
    final date = DateTime.tryParse(value.toString())?.toLocal();
    return date == null ? '—' : DateFormat('dd/MM HH:mm:ss').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final user = context.select((AuthCubit c) => c.currentUser);
    if (user?.id != widget.scope.agent ||
        user?.accountId != widget.scope.account) {
      return const Scaffold();
    }
    final labels = {
      'waiting': ar ? 'بانتظار إشارة من الهاتف' : 'Waiting for Phone',
      'outgoing': ar ? 'تم رصد اتصال صادر' : 'Outgoing call observed',
      'connected': ar ? 'تم رصد اتصال قائم' : 'Connection observed',
      'ended': ar ? 'تم رصد اتصال وانتهاء' : 'Connection and end observed',
      'no_connection_observed': ar
          ? 'انتهت دون رصد اتصال مؤكد'
          : 'Ended without an observed connection',
      'ambiguous': ar
          ? 'تداخل مكالمات • غير مؤكدة'
          : 'Overlapping calls • uncertain',
      'incomplete': ar ? 'إشارات غير كافية' : 'Insufficient evidence',
      'interrupted': ar ? 'توقفت المراقبة' : 'Observation interrupted',
      'not_opened': ar ? 'لم يفتح الهاتف' : 'Phone did not open',
      'cleared': ar ? 'تم مسح القياسات' : 'Measurements cleared',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('iOS Standard')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              ar ? 'تشخيص محاولات العمل' : 'Work attempt diagnostics',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              ar
                  ? 'آخر ٣٠ محاولة على الجهاز فقط. iOS لا يكشف الرقم المتصل به. التوقيت تقريبي وقد يتأخر في الخلفية. السجل الرسمي من الخادم فقط.'
                  : 'Last 30 local attempts. iOS does not identify the dialed number. Times are estimates and may be delayed in the background. Official history comes only from the server.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: loading
                      ? null
                      : () async {
                          setState(() => loading = true);
                          await calls.retry(force: true);
                          if (mounted) await read();
                        },
                  icon: const Icon(Icons.sync),
                  label: Text(ar ? 'مزامنة المحاولات' : 'Sync attempts'),
                ),
                if (rows.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(
                            ar
                                ? 'مسح التشخيص المحلي؟'
                                : 'Clear local diagnostics?',
                          ),
                          content: Text(
                            ar
                                ? 'ستبقى المحاولات المعلقة للمزامنة وسجل الخادم.'
                                : 'Pending uploads and server history are retained.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: Text(ar ? 'إلغاء' : 'Cancel'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: Text(ar ? 'مسح' : 'Clear'),
                            ),
                          ],
                        ),
                      );
                      if (yes == true && mounted) {
                        try {
                          await calls.clearDiagnostics();
                          if (mounted) await read();
                        } catch (_) {
                          if (mounted) setState(() => failed = true);
                        }
                      }
                    },
                    child: Text(ar ? 'مسح التشخيص' : 'Clear diagnostics'),
                  ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (failed)
              Text(ar ? 'تعذّر قراءة بيانات الجهاز' : 'Device data unavailable')
            else if (!loading && rows.isEmpty)
              Text(
                ar
                    ? 'ابدأ اتصال عمل من محادثة العميل.'
                    : 'Start a work call from a customer chat.',
              ),
            for (final r in rows)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${time(r['time'])}   •   …${r['suffix'] ?? '—'}',
                        textDirection: TextDirection.ltr,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        labels[r['state']] ?? '—',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (r['connectedAt'] != null)
                        Text(
                          "${ar ? 'بداية الاتصال' : 'Connected'}  ${time(r['connectedAt'])}",
                        ),
                      if (r['endedAt'] != null)
                        Text(
                          "${ar ? 'الانتهاء' : 'Ended'}  ${time(r['endedAt'])}",
                        ),
                      if (r['seconds'] != null)
                        Text(
                          ar
                              ? 'المدة المرصودة تقريبًا ${r['seconds']} ثانية'
                              : 'Observed duration ~${r['seconds']}s',
                        ),
                      const Divider(),
                      Text(
                        r['synced'] == true
                            ? (ar ? 'تمت مزامنة المحاولة' : 'Attempt synced')
                            : r['blocked'] == true
                            ? (ar
                                  ? 'رفض الخادم بيانات المحاولة'
                                  : 'Attempt rejected by server')
                            : (ar
                                  ? 'محفوظة محليًا • بانتظار دعم الخادم أو الاتصال'
                                  : 'Saved locally • waiting for server support or network'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
