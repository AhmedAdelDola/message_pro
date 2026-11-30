import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/user.dart';
import '../../../../logic/auth/auth_cubit.dart';
import '../../../../logic/auth/auth_state.dart';
import '../../../../logic/conversation/conversation_cubit.dart';
import 'workspace/workspace_group_header.dart';
import 'workspace/workspace_account_tile.dart';

/// Clean bottom sheet for switching active workspace/account.
/// Follows Single Responsibility Principle by orchestrating WorkspaceGroupHeader and WorkspaceAccountTile.
class WorkspacesBottomSheet extends StatelessWidget {
  final VoidCallback onWorkspaceSwitched;

  const WorkspacesBottomSheet({super.key, required this.onWorkspaceSwitched});

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onWorkspaceSwitched,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkCard : Colors.white;

    return showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) =>
          WorkspacesBottomSheet(onWorkspaceSwitched: onWorkspaceSwitched),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;
    final borderColor = isDark
        ? AppColors.darkBorder
        : AppColors.lightBorder;

    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        final user = authState is Authenticated ? authState.user : null;
        final accounts = user?.accounts ?? [];
        final currentAccountId = user?.accountId;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF333333)
                          : const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isArabic ? 'مساحات العمل' : 'Workspaces',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isArabic
                                ? 'اختر مساحة العمل التي ترغب بالتبديل إليها'
                                : 'Select the workspace you want to switch to',
                            style: TextStyle(
                              fontSize: 12,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: textSecondary,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (accounts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        isArabic
                            ? 'لا توجد مساحات عمل إضافية'
                            : 'No workspaces available',
                        style: TextStyle(color: textSecondary, fontSize: 13.5),
                      ),
                    ),
                  )
                else
                  _buildGroupedWorkspaces(
                    context,
                    accounts,
                    currentAccountId,
                    isDark,
                    isArabic,
                    borderColor,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGroupedWorkspaces(
    BuildContext context,
    List<Account> accounts,
    int? currentAccountId,
    bool isDark,
    bool isArabic,
    Color borderColor,
  ) {
    final hasExplicitOrg = accounts.any(
      (a) =>
          (a.organizationName != null &&
              a.organizationName!.trim().isNotEmpty) ||
          [
            ' - ',
            ' | ',
            ' / ',
            ' : ',
            ' — ',
          ].any((sep) => a.name.contains(sep)),
    );

    final defaultOrgName = hasExplicitOrg
        ? (isArabic ? 'مساحات عمل أخرى' : 'Other Workspaces')
        : (isArabic ? 'المؤسسة الرئيسية' : 'Main Organization');

    final Map<String, List<Account>> groupedAccounts = {};
    for (final account in accounts) {
      final org = account.getEffectiveOrgName(defaultOrgName);
      groupedAccounts.putIfAbsent(org, () => []).add(account);
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final entry in groupedAccounts.entries) ...[
            WorkspaceGroupHeader(
              title: entry.key,
              count: entry.value.length,
              isDark: isDark,
              isArabic: isArabic,
            ),
            for (final account in entry.value)
              WorkspaceAccountTile(
                account: account,
                isActive: account.id == currentAccountId,
                isDark: isDark,
                isArabic: isArabic,
                borderColor: borderColor,
                onTap: () async {
                  if (account.id != currentAccountId) {
                    final authCubit = context.read<AuthCubit>();
                    final convCubit = context.read<ConversationCubit>();
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.pop(context);
                    onWorkspaceSwitched();
                    await authCubit.switchAccount(account.id);
                    await convCubit.onWorkspaceSwitched(account.id);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          isArabic
                              ? 'تم التبديل إلى ${account.name}'
                              : 'Switched to ${account.name}',
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  } else {
                    Navigator.pop(context);
                  }
                },
              ),
          ],
        ],
      ),
    );
  }
}
