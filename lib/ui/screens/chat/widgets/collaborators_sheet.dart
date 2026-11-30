import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../../data/models/contact.dart';
import '../../../../data/models/user.dart';
import '../../../../logic/chat/chat_cubit.dart';
import '../../../widgets/avatar_widget.dart';

class CollaboratorsSheet extends StatefulWidget {
  final int conversationId;
  final List<User> workspaceAgents;
  final User? assignee;
  final VoidCallback? onCollaboratorsChanged;
  final ChatCubit? chatCubit;

  const CollaboratorsSheet({
    super.key,
    required this.conversationId,
    required this.workspaceAgents,
    this.assignee,
    this.onCollaboratorsChanged,
    this.chatCubit,
  });

  @override
  State<CollaboratorsSheet> createState() => _CollaboratorsSheetState();
}

class _CollaboratorsSheetState extends State<CollaboratorsSheet> {
  bool _isLoading = true;
  final Set<int> _pendingUserIds = {};
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  List<Collaborator> _collaborators = [];
  bool _canManageCollaborators = true;

  ChatCubit get _cubit => widget.chatCubit ?? context.read<ChatCubit>();

  @override
  void initState() {
    super.initState();
    _loadCollaborators();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCollaborators() async {
    setState(() => _isLoading = true);
    final res = await _cubit.fetchCollaborators();
    if (!mounted) return;
    res.fold(
      (failure) {
        setState(() => _isLoading = false);
      },
      (contact) {
        setState(() {
          _collaborators = List.from(contact.collaborators);
          _canManageCollaborators = contact.canManageCollaborators;
          _isLoading = false;
        });
      },
    );
  }

  Future<void> _toggleCollaborator(int userId, bool currentlySelected) async {
    if (!_canManageCollaborators || _pendingUserIds.contains(userId)) return;

    if (!currentlySelected && _collaborators.length >= 9) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الحد الأقصى للمتعاونين هو 9'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _pendingUserIds.add(userId));
    final res = currentlySelected
        ? await _cubit.removeCollaboratorAction(userId)
        : await _cubit.addCollaboratorAction(userId);
    if (!mounted) return;

    setState(() => _pendingUserIds.remove(userId));

    res.fold(
      (failure) {
        final fallback = currentlySelected ? 'تعذر إزالة المتعاون' : 'تعذر إضافة المتعاون';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failure.message.isNotEmpty ? failure.message : fallback),
            backgroundColor: Colors.redAccent,
          ),
        );
      },
      (contact) {
        setState(() {
          _collaborators = List.from(contact.collaborators);
          _canManageCollaborators = contact.canManageCollaborators;
        });
        widget.onCollaboratorsChanged?.call();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    final bgColor = isDark ? const Color(0xFF161616) : Colors.white;
    final surfaceColor = isDark ? const Color(0xFF1E1F23) : const Color(0xFFF4F4F6);
    final borderColor = isDark ? const Color(0xFF2B2E35) : const Color(0xFFE5E7EB);
    final textPrimary = isDark ? const Color(0xFFEDEEF0) : const Color(0xFF282E34);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF626F7F);

    final collaboratorIds = _collaborators.map((c) => c.id).toSet();

    // Build unified list of workspace agents (excluding current assignee & bots)
    final allAgents = widget.workspaceAgents
        .where((agent) =>
            (widget.assignee == null || agent.id != widget.assignee!.id) &&
            (!agent.isBot || collaboratorIds.contains(agent.id)))
        .toList();

    // Ensure any existing collaborator missing from workspaceAgents is still shown
    final knownAgentIds = allAgents.map((a) => a.id).toSet();
    final knownAgentNames = allAgents.map((a) => a.name.trim().toLowerCase()).toSet();
    for (final collab in _collaborators) {
      final hasValidId = collab.id > 0;
      final normalizedName = collab.name.trim().toLowerCase();
      final alreadyKnown = hasValidId
          ? knownAgentIds.contains(collab.id)
          : (normalizedName.isNotEmpty && knownAgentNames.contains(normalizedName));
      if (!alreadyKnown && (hasValidId || normalizedName.isNotEmpty)) {
        allAgents.add(
          User(
            id: collab.id,
            name: collab.name.isNotEmpty ? collab.name : '#${collab.id}',
            email: '',
            avatarUrl: collab.avatarUrl ?? collab.thumbnail,
            accountId: 0,
          ),
        );
        if (hasValidId) knownAgentIds.add(collab.id);
        if (normalizedName.isNotEmpty) knownAgentNames.add(normalizedName);
      }
    }

    final filteredAgents = allAgents.where((agent) {
      if (_searchQuery.isEmpty) return true;
      return agent.name.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    // Sort so selected collaborators appear first
    filteredAgents.sort((a, b) {
      final aSel = collaboratorIds.contains(a.id) ? 0 : 1;
      final bSel = collaboratorIds.contains(b.id) ? 0 : 1;
      if (aSel != bSel) return aSel.compareTo(bSel);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle bar
            Center(
              child: Container(
                margin: EdgeInsets.only(top: 10.h, bottom: 8.h),
                width: 36.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color: textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),

            // Header
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isArabic ? 'المتعاونين' : 'Collaborators',
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          '${_collaborators.length} / 9 ${isArabic ? 'متعاونين' : 'collaborators'}',
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 20.r, color: textSecondary),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            // Content
            Flexible(
              child: _isLoading
                  ? const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(
                        child: LinearProgressIndicator(
                          color: Color(0xFF4162E3),
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                    )
                  : _buildAgentCheckboxList(
                      agents: filteredAgents,
                      collaboratorIds: collaboratorIds,
                      isArabic: isArabic,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                      surfaceColor: surfaceColor,
                      borderColor: borderColor,
                    ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildAgentCheckboxList({
    required List<User> agents,
    required Set<int> collaboratorIds,
    required bool isArabic,
    required Color textPrimary,
    required Color textSecondary,
    required Color surfaceColor,
    required Color borderColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 6.h),
          child: TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _searchQuery = val),
            style: TextStyle(fontSize: 13.5.sp, color: textPrimary),
            decoration: InputDecoration(
              hintText: isArabic ? 'بحث بالاسم...' : 'Search by name...',
              hintStyle: TextStyle(fontSize: 12.5.sp, color: textSecondary),
              prefixIcon: Icon(Icons.search_rounded, size: 18.r, color: textSecondary),
              isDense: true,
              filled: true,
              fillColor: surfaceColor,
              contentPadding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10.r),
                borderSide: BorderSide(color: borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10.r),
                borderSide: BorderSide(color: borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10.r),
                borderSide: BorderSide(color: borderColor),
              ),
            ),
          ),
        ),
        if (agents.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 28.h, horizontal: 16.w),
            child: Text(
              isArabic ? 'لا يوجد أعضاء متاحين' : 'No agents available',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.sp, color: textSecondary),
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.symmetric(vertical: 6.h),
              itemCount: agents.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                indent: 62.w,
                endIndent: 16.w,
                color: borderColor,
              ),
              itemBuilder: (ctx, index) {
                final agent = agents[index];
                final isSelected = collaboratorIds.contains(agent.id);
                final isPending = _pendingUserIds.contains(agent.id);

                return InkWell(
                  onTap: _canManageCollaborators && !isPending
                      ? () => _toggleCollaborator(agent.id, isSelected)
                      : null,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                    child: Row(
                      children: [
                        AvatarWidget(
                          avatarUrl: agent.avatarUrl,
                          name: agent.name,
                          size: 36,
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: Text(
                            agent.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        SizedBox(width: 8.w),
                        if (isPending)
                          SizedBox(
                            width: 20.r,
                            height: 20.r,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF4162E3),
                            ),
                          )
                        else
                          Checkbox(
                            value: isSelected,
                            activeColor: const Color(0xFF4162E3),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5.r),
                            ),
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                            onChanged: _canManageCollaborators
                                ? (_) => _toggleCollaborator(agent.id, isSelected)
                                : null,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
