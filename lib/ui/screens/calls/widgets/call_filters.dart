import 'package:flutter/material.dart';
import '../../../../data/models/sim_call.dart';

class CallDates {
  static String day(DateTime date) => date.toIso8601String().split('T').first;
  static DateTime shift(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);
  static Json query(DateTimeRange range) => {
    'from': day(range.start),
    'to': day(shift(range.end, 1)),
  };
  static DateTimeRange? range(Json values) {
    final start = DateTime.tryParse(values['from']?.toString() ?? '');
    final end = DateTime.tryParse(values['to']?.toString() ?? '');
    if (start == null || end == null || !start.isBefore(end)) return null;
    return DateTimeRange(start: start, end: shift(end, -1));
  }

  static String label(Json values, {bool isArabic = true}) {
    final r = range(values);
    if (r == null) return isArabic ? 'كل الأوقات' : 'All time';
    return r.start == r.end
        ? day(r.start)
        : '\u2066${day(r.start)} – ${day(r.end)}\u2069';
  }
}

class CallFilters extends StatefulWidget {
  final Json initial;
  final bool datesOnly;
  final bool iosEnabled;
  const CallFilters(this.initial, {super.key, this.datesOnly = false, this.iosEnabled = false});
  @override
  State<CallFilters> createState() => _CallFiltersState();
}

class _CallFiltersState extends State<CallFilters> {
  final form = GlobalKey<FormState>();
  late final values = Json.of(widget.initial);
  final today = DateUtils.dateOnly(DateTime.now());

  void dates(DateTimeRange? r) => setState(() {
    values.remove('from');
    values.remove('to');
    if (r != null) values.addAll(CallDates.query(r));
  });

  Future<void> calendar(bool isArabic) async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDateRange: CallDates.range(values),
      helpText: isArabic ? 'تحديد الفترة' : 'Select date range',
      saveText: isArabic ? 'اختيار' : 'Select',
    );
    if (mounted && r != null) dates(r);
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final range = CallDates.range(values);
    final theme = Theme.of(context);
    final fields = <String, String>{
      'contact_id': isArabic ? 'معرّف العميل' : 'Contact ID',
      'agent_id': isArabic ? 'معرّف الموظف' : 'Agent ID',
      'conversation_id': isArabic ? 'رقم المحادثة' : 'Conversation ID',
    };

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Material(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.dividerColor,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.datesOnly
                              ? (isArabic ? 'فترة المكالمات' : 'Call period')
                              : (isArabic ? 'تصفية المكالمات' : 'Filter calls'),
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            Navigator.pop(context, <String, dynamic>{}),
                        child: Text(isArabic ? 'مسح الكل' : 'Clear all'),
                      ),
                    ],
                  ),
                  if (!widget.datesOnly) ...[
                    Text(isArabic ? 'الاتجاه' : 'Direction'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final item in <String, String>{
                          '': isArabic ? 'الكل' : 'All',
                          'outgoing': isArabic ? 'صادر' : 'Outgoing',
                          'incoming': isArabic ? 'وارد' : 'Incoming',
                        }.entries)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(item.value),
                            selected: (values['direction'] ?? '') == item.key,
                            onSelected: (_) => setState(() {
                              if (item.key.isEmpty) {
                                values.remove('direction');
                              } else {
                                values['direction'] = item.key;
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(isArabic ? 'وضع المكالمة' : 'Call mode'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final item in <String, String>{
                          '': isArabic ? 'الكل' : 'All',
                          if (widget.iosEnabled) 'ios_standard': 'iOS Standard',
                          'advanced': isArabic
                              ? 'متقدم (Advanced)'
                              : 'Advanced',
                          'standard': isArabic
                              ? 'قياسي (Standard)'
                              : 'Standard',
                        }.entries)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(item.value),
                            selected: (values['mode'] ?? '') == item.key,
                            onSelected: (_) => setState(() {
                              if (item.key.isEmpty) {
                                values.remove('mode');
                              } else {
                                values['mode'] = item.key;
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(isArabic ? 'حالة الاتصال' : 'Connection status'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final item in <String, String>{
                          '': isArabic ? 'الكل' : 'All',
                          'connected': isArabic ? 'تم الرد' : 'Answered',
                          'unknown': isArabic ? 'غير مؤكدة' : 'Unconfirmed',
                        }.entries)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(item.value),
                            selected:
                                (values['connection_status'] ?? '') == item.key,
                            onSelected: (_) => setState(() {
                              if (item.key.isEmpty) {
                                values.remove('connection_status');
                              } else {
                                values['connection_status'] = item.key;
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(isArabic ? 'الفترة' : 'Date range'),
                  ],
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final item in <int, String>{
                        0: isArabic ? 'الكل' : 'All',
                        1: isArabic ? 'اليوم' : 'Today',
                        7: isArabic ? 'آخر ٧ أيام' : 'Last 7 days',
                        30: isArabic ? 'آخر ٣٠ يوم' : 'Last 30 days',
                      }.entries)
                        ChoiceChip(
                          showCheckmark: false,
                          label: Text(item.value),
                          selected: item.key == 0
                              ? range == null
                              : range?.end == today &&
                                    range?.start ==
                                        CallDates.shift(today, 1 - item.key),
                          onSelected: (_) => dates(
                            item.key == 0
                                ? null
                                : DateTimeRange(
                                    start: CallDates.shift(today, 1 - item.key),
                                    end: today,
                                  ),
                          ),
                        ),
                    ],
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      range == null
                          ? (isArabic
                                ? 'اختيار فترة محددة'
                                : 'Pick custom range')
                          : CallDates.label(values, isArabic: isArabic),
                    ),
                    onPressed: () => calendar(isArabic),
                  ),
                  if (!widget.datesOnly)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        isArabic
                            ? 'العميل والموظف والمحادثة'
                            : 'Contact, agent & conversation',
                      ),
                      maintainState: true,
                      initiallyExpanded: fields.keys.any(values.containsKey),
                      children: [
                        for (final entry in fields.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: TextFormField(
                              initialValue: values[entry.key]?.toString(),
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: entry.value,
                                border: const OutlineInputBorder(),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) return null;
                                final id = int.tryParse(v.trim());
                                return id == null || id < 1 || id > 2147483647
                                    ? (isArabic
                                          ? 'أدخل رقمًا من 1 إلى 2147483647'
                                          : 'Enter a number from 1 to 2147483647')
                                    : null;
                              },
                              onSaved: (v) {
                                final id = int.tryParse(v?.trim() ?? '');
                                if (id == null) {
                                  values.remove(entry.key);
                                } else {
                                  values[entry.key] = id;
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate()) {
                        form.currentState!.save();
                        Navigator.pop(context, values);
                      }
                    },
                    child: Text(isArabic ? 'تطبيق الفلاتر' : 'Apply filters'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
