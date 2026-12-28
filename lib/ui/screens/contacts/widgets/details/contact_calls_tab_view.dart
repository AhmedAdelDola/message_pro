import 'package:flutter/material.dart';
import '../../../calls/calls_screen.dart';

class ContactCallsTabView extends StatelessWidget {
  final bool isDark, isArabic;
  final int contactId;
  final String? phoneNumber;
  const ContactCallsTabView({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.contactId,
    this.phoneNumber,
  });
  @override
  Widget build(BuildContext context) =>
      CallsScreen(contact: contactId, phone: phoneNumber);
}
