import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';

class DialpadSheet extends StatefulWidget {
  final String? initialNumber;
  final bool trackedWorkCall;
  final Future<void> Function(String number) onCall;

  const DialpadSheet({
    super.key,
    this.initialNumber,
    required this.trackedWorkCall,
    required this.onCall,
  });

  static Future<void> show({
    required BuildContext context,
    String? initialNumber,
    required bool trackedWorkCall,
    required Future<void> Function(String number) onCall,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DialpadSheet(
        initialNumber: initialNumber,
        trackedWorkCall: trackedWorkCall,
        onCall: onCall,
      ),
    );
  }

  @override
  State<DialpadSheet> createState() => _DialpadSheetState();
}

class _DialpadSheetState extends State<DialpadSheet> {
  late String _number;
  bool _calling = false;

  static const _keys = [
    [('1', ''), ('2', 'ABC'), ('3', 'DEF')],
    [('4', 'GHI'), ('5', 'JKL'), ('6', 'MNO')],
    [('7', 'PQRS'), ('8', 'TUV'), ('9', 'WXYZ')],
    [('*', ''), ('0', '+'), ('#', '')],
  ];

  @override
  void initState() {
    super.initState();
    _number = widget.initialNumber?.trim() ?? '';
  }

  void _append(String value) {
    if (_number.length >= 20) return;
    HapticFeedback.lightImpact();
    setState(() => _number += value);
  }

  void _backspace() {
    if (_number.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _number = _number.substring(0, _number.length - 1));
  }

  void _clear() {
    if (_number.isEmpty) return;
    HapticFeedback.mediumImpact();
    setState(() => _number = '');
  }

  Future<void> _submitCall() async {
    final trimmed = _number.trim();
    if (trimmed.isEmpty || _calling) return;
    HapticFeedback.mediumImpact();
    setState(() => _calling = true);
    try {
      await widget.onCall(trimmed);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _calling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final sheetBg = isDark
        ? AppColors.darkBackground
        : AppColors.lightBackground;
    final keyBg = isDark ? AppColors.darkSurface2 : AppColors.lightSolid3;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;
    final canCall = _number.trim().isNotEmpty && !_calling;

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSolid3 : AppColors.lightBorder,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 18),

              // Number Display
              SizedBox(
                height: 56,
                child: Center(
                  child: _number.isEmpty
                      ? Text(
                          isArabic ? 'أدخل الرقم' : 'Enter number',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            color: textSecondary.withValues(alpha: 0.6),
                          ),
                        )
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _number,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 1.4,
                              color: textPrimary,
                            ),
                          ),
                        ),
                ),
              ),

              if (!widget.trackedWorkCall)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    isArabic
                        ? 'اتصال سريع عبر الهاتف'
                        : 'Quick call via phone dialer',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                )
              else
                const SizedBox(height: 14),

              // Native-style 3x4 Keypad Grid (always LTR like real phone dialers)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Column(
                  children: [
                    for (final row in _keys)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final key in row)
                              _DialKey(
                                digit: key.$1,
                                letters: key.$2,
                                background: keyBg,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                onTap: () => _append(key.$1),
                                onLongPress: key.$1 == '0'
                                    ? () => _append('+')
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),

                    // Bottom Action Row: Spacer | Green Call Button | Backspace
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        const SizedBox(width: 74, height: 74),
                        Material(
                          color: canCall
                              ? AppColors.success
                              : AppColors.success.withValues(alpha: 0.45),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: canCall ? _submitCall : null,
                            child: SizedBox(
                              width: 70,
                              height: 70,
                              child: Center(
                                child: _calling
                                    ? const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.call_rounded,
                                        color: Colors.white,
                                        size: 32,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 74,
                          height: 74,
                          child: _number.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: isArabic ? 'حذف' : 'Delete',
                                  onPressed: _backspace,
                                  icon: GestureDetector(
                                    onLongPress: _clear,
                                    child: Icon(
                                      Icons.backspace_outlined,
                                      color: textSecondary,
                                      size: 24,
                                    ),
                                  ),
                                ),
                        ),
                      ],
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
}

class _DialKey extends StatelessWidget {
  final String digit;
  final String letters;
  final Color background;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _DialKey({
    required this.digit,
    required this.letters,
    required this.background,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: 74,
          height: 74,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                digit,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w400,
                  height: 1.05,
                  color: textPrimary,
                ),
              ),
              if (letters.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    letters,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.1,
                      color: textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
