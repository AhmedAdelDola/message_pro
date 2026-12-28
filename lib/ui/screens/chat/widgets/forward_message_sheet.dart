import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../data/models/message.dart';
import '../../../../data/models/message_forward.dart';
import '../../../../logic/chat/message_forward_cubit.dart';
import '../../../widgets/avatar_widget.dart';

class ForwardMessageSheet extends StatelessWidget {
  final Message message;
  const ForwardMessageSheet({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cubit = context.read<MessageForwardCubit>();
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return BlocConsumer<MessageForwardCubit, ForwardState>(
      listener: (context, state) {
        if (state.phase == ForwardPhase.sent) {
          Navigator.pop(context, state.selected);
        }
      },
      builder: (context, state) => PopScope(
        canPop: !state.sending,
        child: Padding(
          padding: EdgeInsets.only(bottom: inset),
          child: FractionallySizedBox(
            heightFactor: inset > 0 ? 1 : 0.82,
            child: Material(
              color: dark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(22),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                top: false,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final compact = box.maxHeight < 400;
                    return Column(
                      children: [
                        if (!compact) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: dark
                                  ? AppColors.darkSolid3
                                  : AppColors.lightBorder,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 18,
                            end: 6,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.forward_rounded,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  ar
                                      ? 'إعادة توجيه الرسالة'
                                      : 'Forward message',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: MaterialLocalizations.of(
                                  context,
                                ).closeButtonTooltip,
                                onPressed: state.sending
                                    ? null
                                    : () => Navigator.pop(context),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                        if (!compact) _Preview(message: message, ar: ar),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                          child: TextField(
                            enabled: !state.sending,
                            onChanged: cubit.search,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: dark
                                  ? AppColors.darkSurface2
                                  : AppColors.lightSolid3,
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 21,
                              ),
                              hintText: ar
                                  ? 'الاسم أو الهاتف أو رقم المحادثة'
                                  : 'Name, phone or conversation ID',
                              hintStyle: const TextStyle(fontSize: 13),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: _Targets(state: state, ar: ar),
                        ),
                        if (state.selected != null)
                          _ConfirmBar(state: state, ar: ar),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  final Message message;
  final bool ar;
  const _Preview({required this.message, required this.ar});
  @override
  Widget build(BuildContext context) {
    final files = message.attachments;
    final text = message.cleanContent.trim();
    final preview = [
      if (files.isNotEmpty)
        files.length == 1
            ? files.first.fileName ?? (ar ? 'مرفق' : 'Attachment')
            : (ar ? '${files.length} مرفقات' : '${files.length} attachments'),
      if (text.isNotEmpty) text,
    ].join(' · ');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(10),
        border: const BorderDirectional(
          start: BorderSide(color: AppColors.primary, width: 3),
        ),
      ),
      child: Text(
        preview,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13),
      ),
    );
  }
}

String _errorText(ForwardFailure? error, bool ar) {
  if (error == ForwardFailure.unavailable) {
    return ar
        ? 'تعذّر التحويل. راجع صلاحية الرسالة والمحادثة.'
        : 'Message or destination is no longer available.';
  }
  if (error == ForwardFailure.network) {
    return ar
        ? 'تعذّر الاتصال. راجع الإنترنت وحاول تاني.'
        : 'Check your connection and retry.';
  }
  return ar ? 'تعذّر إتمام الطلب. حاول تاني.' : 'Request failed. Please retry.';
}

class _Targets extends StatelessWidget {
  final ForwardState state;
  final bool ar;
  const _Targets({required this.state, required this.ar});
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MessageForwardCubit>();
    final failed = state.phase == ForwardPhase.loadFailed;
    if (state.phase == ForwardPhase.loading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (state.targets.isEmpty && !failed && !state.hasMore) {
      return Center(
        child: Text(
          ar
              ? 'مفيش محادثات واتساب QR مطابقة'
              : 'No matching WhatsApp QR conversations',
        ),
      );
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.zero,
      itemCount: state.targets.length + ((failed || state.hasMore) ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == state.targets.length) {
          if (state.loading) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator.adaptive(),
              ),
            );
          }
          return Column(
            children: [
              if (!failed && state.targets.isEmpty)
                Text(
                  ar
                      ? 'مفيش محادثات واتساب QR في النتائج دي'
                      : 'No WhatsApp QR conversations on these pages',
                ),
              if (failed)
                Text(
                  _errorText(state.failure, ar),
                  textAlign: TextAlign.center,
                ),
              TextButton(
                onPressed: state.sending ? null : cubit.load,
                child: Text(
                  failed
                      ? (ar ? 'إعادة المحاولة' : 'Retry')
                      : (ar ? 'عرض المزيد' : 'Load more'),
                ),
              ),
            ],
          );
        }
        final target = state.targets[index];
        final selected = target.id == state.selected?.id;
        final subtitle = [
          if (target.inbox.isNotEmpty) target.inbox,
          if (target.phone.isNotEmpty && target.name.isNotEmpty) target.phone,
          '#${target.id}',
        ].join(' · ');
        return ListTile(
          key: ValueKey(target.id),
          selected: selected,
          selectedColor: AppColors.primary,
          selectedTileColor: AppColors.primary.withValues(alpha: 0.08),
          enabled: target.available && !state.sending && !state.loading,
          leading: AvatarWidget(name: target.label, size: 42),
          title: Text(
            target.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          trailing: target.available
              ? Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? AppColors.primary : AppColors.textDarkMuted,
                )
              : Text(
                  ar ? 'غير متاحة' : 'Unavailable',
                  style: const TextStyle(fontSize: 12),
                ),
          onTap: () {
            FocusScope.of(context).unfocus();
            cubit.select(target);
          },
        );
      },
    );
  }
}

class _ConfirmBar extends StatelessWidget {
  final ForwardState state;
  final bool ar;
  const _ConfirmBar({required this.state, required this.ar});
  @override
  Widget build(BuildContext context) {
    final failed = state.phase == ForwardPhase.sendFailed;
    final target = state.selected!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        children: [
          if (failed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _errorText(state.failure, ar),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13,
                ),
              ),
            ),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: state.canSend
                  ? context.read<MessageForwardCubit>().send
                  : null,
              child: state.sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.forward_rounded, size: 21),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            failed
                                ? (ar ? 'إعادة المحاولة' : 'Retry')
                                : (ar
                                      ? 'تحويل إلى ${target.label}'
                                      : 'Forward to ${target.label}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
