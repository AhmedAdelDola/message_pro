import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/user.dart';

String workAgentLabel(User agent) =>
    agent.name.trim().isEmpty ? agent.email : agent.name.trim();

class WorkLineApprovalDialog extends StatefulWidget {
  final List<User> agents;
  final Future<void> Function(int, String) approve;
  const WorkLineApprovalDialog({
    super.key,
    required this.agents,
    required this.approve,
  });

  @override
  State<WorkLineApprovalDialog> createState() => _WorkLineApprovalDialogState();
}

class _WorkLineApprovalDialogState extends State<WorkLineApprovalDialog> {
  final _phone = TextEditingController();
  User? _selected;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _choose(bool ar) async {
    FocusScope.of(context).unfocus();
    var query = '';
    final agent = await showModalBottomSheet<User>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .65,
          child: StatefulBuilder(
            builder: (context, refresh) {
              final matches = widget.agents
                  .where(
                    (a) => '${a.name} ${a.email}'.toLowerCase().contains(query),
                  )
                  .toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded),
                        hintText: ar
                            ? 'بحث بالاسم أو البريد الإلكتروني'
                            : 'Search by name or email',
                      ),
                      onChanged: (value) =>
                          refresh(() => query = value.trim().toLowerCase()),
                    ),
                  ),
                  Expanded(
                    child: matches.isEmpty
                        ? Center(
                            child: Text(ar ? 'لا توجد نتائج' : 'No results'),
                          )
                        : ListView.builder(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              final a = matches[index];
                              final selected = a.id == _selected?.id;
                              return ListTile(
                                leading: const CircleAvatar(
                                  child: Icon(Icons.person_outline_rounded),
                                ),
                                title: Text(workAgentLabel(a)),
                                subtitle:
                                    a.email.isEmpty || a.name.trim().isEmpty
                                    ? null
                                    : Text(
                                        a.email,
                                        textDirection: TextDirection.ltr,
                                      ),
                                selected: selected,
                                trailing: selected
                                    ? const Icon(Icons.check_rounded)
                                    : null,
                                onTap: () => Navigator.pop(ctx, a),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (mounted && agent != null) {
      setState(() {
        _selected = agent;
        _error = null;
      });
    }
  }

  Future<void> _save(bool ar) async {
    final agent = _selected;
    if (agent == null || _saving) return;
    final number = _phone.text.replaceAll(RegExp(r'[\s()-]'), '');
    if (!RegExp(r'^\+[1-9][0-9]{1,14}$').hasMatch(number)) {
      setState(
        () => _error = ar
            ? 'اكتب رقم الخط مع + وكود الدولة'
            : 'Enter the number with + and country code',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.approve(agent.id, number);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final status = e is DioException ? e.response?.statusCode : null;
      setState(() {
        _saving = false;
        _error = switch (status) {
          409 =>
            ar
                ? 'الرقم معتمد بالفعل في مساحة العمل'
                : 'This number is already approved.',
          403 =>
            ar
                ? 'ليس لديك صلاحية اعتماد الخط'
                : 'You cannot approve this line.',
          _ =>
            ar
                ? 'تعذّر اعتماد الخط. راجع البيانات وحاول مرة أخرى.'
                : 'Could not approve this line. Check the details and retry.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(ar ? 'اعتماد خط عمل مخصص' : 'Approve work line'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: _saving ? null : () => _choose(ar),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: ar ? 'الموظف' : 'Employee',
                  suffixIcon: const Icon(Icons.expand_more_rounded),
                ),
                child: Text(
                  _selected == null
                      ? (ar ? 'اختر موظفًا' : 'Select employee')
                      : workAgentLabel(_selected!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _phone,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: ar ? 'رقم خط العمل' : 'Work line number',
                hintText: '+2010XXXXXXXX',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.danger),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: _saving || _selected == null ? null : () => _save(ar),
            child: Text(ar ? 'اعتماد' : 'Approve'),
          ),
        ],
      ),
    );
  }
}
