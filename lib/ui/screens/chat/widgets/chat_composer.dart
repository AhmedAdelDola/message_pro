import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/services/app_diagnostics_service.dart';
import '../../../../data/models/message_template_registry.dart';
import '../../../../data/models/user.dart';
import '../../../../data/models/message.dart';
import '../../../../logic/chat/chat_cubit.dart';
import 'send_template_modal.dart';
import 'composer/composer_recording_bar.dart';
import 'composer/composer_reply_banner.dart';
import 'composer/composer_restricted_banner.dart';
import 'composer/composer_suggestions_popup.dart';
import 'composer/composer_attachment_menu.dart';
import 'composer/composer_emoji_picker.dart';
import 'composer/composer_attachment_preview_bar.dart';
import 'composer/composer_snippet_service.dart';
import 'composer/composer_ai_summary_modal.dart';
import 'composer/composer_standard_input.dart';
import 'composer/schedule_message_sheet.dart';

class ChatComposer extends StatefulWidget {
  final Function(
    String text,
    bool isPrivate,
    List<String>? attachments, [
    int? inReplyToId,
  ])
  onSend;
  final Future<String?> Function(
    String requestId,
    DateTime scheduledAt,
    String text,
    List<String> attachments,
    int? inReplyToId,
  )?
  onSchedule;
  final VoidCallback onOpenCannedResponses;
  final bool isSending;
  final bool isScheduling;
  final String channelName;
  final String channelType;
  final bool canReply;
  final VoidCallback? onOpenTemplates;
  final List<Map<String, String>> cannedResponses;
  final List<User> agents;
  final Message? replyingToMessage;
  final VoidCallback? onCancelReply;
  final int? conversationId;

  const ChatComposer({
    super.key,
    required this.onSend,
    this.onSchedule,
    required this.onOpenCannedResponses,
    this.isSending = false,
    this.isScheduling = false,
    this.channelName = 'WhatsApp',
    this.channelType = 'whatsapp',
    this.canReply = true,
    this.onOpenTemplates,
    this.cannedResponses = const [],
    this.agents = const [],
    this.replyingToMessage,
    this.onCancelReply,
    this.conversationId,
  });

  @override
  State<ChatComposer> createState() => ChatComposerState();
}

class ChatComposerState extends State<ChatComposer> {
  final _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<String> _attachedPaths = [];
  final ImagePicker _picker = ImagePicker();
  final ComposerSnippetService _snippetService = ComposerSnippetService();

  bool _isPrivateNote = false;
  bool _isSubmitting = false;
  AudioRecorder? _audioRecorder;
  bool _isRecording = false;
  int _recordDuration = 0;
  Timer? _recordTimer;
  String? _currentRecordingPath;
  bool _isAttachingSnippet = false;
  bool _showEmojiPanel = false;
  bool _isSuggestingReply = false;
  bool _isSummarizing = false;
  bool _hasLoggedDraftInput = false;
  String? _pendingScheduleRequestId;
  String? _pendingScheduleSignature;

  String? _suggestionTrigger;
  String _suggestionQuery = '';
  int _triggerStartPos = -1;

  static const int maxAttachmentsLimit = 10;

  void focusInput() {
    _focusNode.requestFocus();
  }

  @override
  void didUpdateWidget(ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.replyingToMessage != null &&
        oldWidget.replyingToMessage?.id != widget.replyingToMessage?.id) {
      _focusNode.requestFocus();
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    AppDiagnosticsService.log(
      _focusNode.hasFocus
          ? 'chat.composer.focus_gained'
          : 'chat.composer.focus_lost',
    );
    if (_focusNode.hasFocus && _showEmojiPanel) {
      setState(() => _showEmojiPanel = false);
    }
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _audioRecorder?.dispose();
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final text = _controller.text;
    if (text.isEmpty) {
      _hasLoggedDraftInput = false;
    } else if (!_hasLoggedDraftInput) {
      _hasLoggedDraftInput = true;
      AppDiagnosticsService.log('chat.composer.draft_started');
    }
    final selection = _controller.selection;

    if (!selection.isValid || selection.baseOffset < 0) {
      if (_suggestionTrigger != null) {
        setState(() => _suggestionTrigger = null);
      }
      return;
    }

    final cursor = selection.baseOffset;
    final textBefore = text.substring(0, cursor);

    final lastWhitespace = textBefore.lastIndexOf(RegExp(r'\s'));
    final startOfToken = lastWhitespace == -1 ? 0 : lastWhitespace + 1;
    final currentToken = textBefore.substring(startOfToken);

    if (currentToken.startsWith('/') && !_isPrivateNote) {
      setState(() {
        _suggestionTrigger = '/';
        _suggestionQuery = currentToken.substring(1).toLowerCase().trim();
        _triggerStartPos = startOfToken;
      });
    } else if (currentToken.startsWith('@')) {
      setState(() {
        _suggestionTrigger = '@';
        _suggestionQuery = currentToken.substring(1).toLowerCase().trim();
        _triggerStartPos = startOfToken;
      });
    } else {
      if (_suggestionTrigger != null) {
        setState(() {
          _suggestionTrigger = null;
          _suggestionQuery = '';
          _triggerStartPos = -1;
        });
      }
    }
  }

  void _selectCannedResponse(Map<String, String> item) {
    final content = item['content'] ?? '';
    final rawFiles = item['files'] ?? '';
    final imageUrl = item['image_url'];
    final fileUrls = rawFiles.isNotEmpty
        ? rawFiles.split('|||').where((u) => u.trim().isNotEmpty).toList()
        : (imageUrl != null && imageUrl.isNotEmpty ? [imageUrl] : <String>[]);

    final text = _controller.text;
    final cursor = _controller.selection.baseOffset;
    final prefix = _triggerStartPos >= 0
        ? text.substring(0, _triggerStartPos)
        : '';
    final suffix = (cursor >= 0 && cursor <= text.length)
        ? text.substring(cursor)
        : '';

    final newText = '$prefix$content $suffix'.trim();
    _controller.text = newText;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(
        offset: (prefix.length + content.length + 1).clamp(0, newText.length),
      ),
    );

    setState(() {
      _suggestionTrigger = null;
      _suggestionQuery = '';
      _triggerStartPos = -1;
    });

    if (fileUrls.isNotEmpty) {
      insertSnippet(text: '', fileUrls: fileUrls);
    }
  }

  void _selectAgentMention(User agent) {
    final mentionText = '@${agent.name} ';
    final text = _controller.text;
    final cursor = _controller.selection.baseOffset;
    final prefix = _triggerStartPos >= 0
        ? text.substring(0, _triggerStartPos)
        : '';
    final suffix = (cursor >= 0 && cursor <= text.length)
        ? text.substring(cursor)
        : '';

    final newText = '$prefix$mentionText$suffix';
    _controller.text = newText;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(
        offset: (prefix.length + mentionText.length).clamp(0, newText.length),
      ),
    );

    setState(() {
      _suggestionTrigger = null;
      _suggestionQuery = '';
      _triggerStartPos = -1;
    });
  }

  void insertText(String text) {
    final current = _controller.text;
    _controller.text = current.isEmpty ? text : '$current $text';
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
    setState(() {});
  }

  Future<void> insertSnippet({
    required String text,
    List<String> fileUrls = const [],
  }) async {
    if (_isAttachingSnippet) return;

    final trimmed = text.trim();
    if (trimmed.isNotEmpty) {
      final current = _controller.text.trimRight();
      if (current != trimmed && !current.endsWith(trimmed)) {
        insertText(text);
      }
    }
    if (fileUrls.isEmpty) return;

    setState(() => _isAttachingSnippet = true);

    final paths = await _snippetService.downloadSnippetFiles(
      fileUrls: fileUrls,
      currentAttachedCount: _attachedPaths.length,
      maxLimit: maxAttachmentsLimit,
    );

    if (mounted) {
      setState(() {
        for (final p in paths) {
          if (!_attachedPaths.contains(p) &&
              _attachedPaths.length < maxAttachmentsLimit) {
            _attachedPaths.add(p);
          }
        }
        _isAttachingSnippet = false;
      });
      if (paths.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Localizations.localeOf(context).languageCode == 'ar'
                  ? 'تعذر تحميل مرفقات الرد الجاهز'
                  : 'Failed to download snippet attachment',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      } else if (_attachedPaths.length >= maxAttachmentsLimit) {
        _showLimitReachedNotice();
      }
    }
  }

  void _showLimitReachedNotice() {
    if (!mounted) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isArabic
              ? 'الحد الأقصى للإرسال هو $maxAttachmentsLimit ملفات أو صور في المرة الواحدة'
              : 'Maximum $maxAttachmentsLimit files or images allowed per message',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showLimitExceededWarning(int selectedCount, int addedCount) {
    if (!mounted) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isArabic
              ? 'تم إضافة أول $addedCount فقط للوصول للحد الأقصى ($maxAttachmentsLimit ملفات)'
              : 'Only first $addedCount items added to reach limit ($maxAttachmentsLimit max)',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickMedia() async {
    final remaining = maxAttachmentsLimit - _attachedPaths.length;
    if (remaining <= 0) {
      _showLimitReachedNotice();
      return;
    }

    try {
      final pickedList = await _picker.pickMultipleMedia(
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 80,
        limit: remaining,
      );

      if (pickedList.isNotEmpty) {
        final toAdd = pickedList.take(remaining).map((f) => f.path).toList();
        if (pickedList.length > remaining) {
          _showLimitExceededWarning(pickedList.length, toAdd.length);
        }
        setState(() {
          for (final path in toAdd) {
            if (!_attachedPaths.contains(path)) _attachedPaths.add(path);
          }
        });
      }
    } catch (_) {
      try {
        final images = await _picker.pickMultiImage(
          maxWidth: 1920,
          maxHeight: 1920,
          imageQuality: 80,
          limit: remaining,
        );
        if (images.isNotEmpty) {
          final toAdd = images.take(remaining).map((f) => f.path).toList();
          setState(() {
            for (final path in toAdd) {
              if (!_attachedPaths.contains(path)) _attachedPaths.add(path);
            }
          });
        }
      } catch (_) {}
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final remaining = maxAttachmentsLimit - _attachedPaths.length;
    if (remaining <= 0) {
      _showLimitReachedNotice();
      return;
    }
    final XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 80,
      );
    } on PlatformException catch (error) {
      // Declining camera permission is a normal user choice, not an app crash.
      if (source == ImageSource.camera &&
          (error.code == 'camera_access_denied' ||
              error.code == 'camera_access_denied_without_prompt')) {
        return;
      }
      rethrow;
    }
    if (picked == null) return;
    final path = picked.path;
    setState(() {
      if (!_attachedPaths.contains(path)) {
        _attachedPaths.add(path);
      }
    });
  }

  Future<void> _pickFile() async {
    final remaining = maxAttachmentsLimit - _attachedPaths.length;
    if (remaining <= 0) {
      _showLimitReachedNotice();
      return;
    }

    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (result != null && result.files.isNotEmpty) {
        final validPaths = result.files
            .map((f) => f.path)
            .whereType<String>()
            .toList();
        final toAdd = validPaths.take(remaining).toList();
        if (validPaths.length > remaining) {
          _showLimitExceededWarning(validPaths.length, toAdd.length);
        }
        setState(() {
          for (final path in toAdd) {
            if (!_attachedPaths.contains(path)) _attachedPaths.add(path);
          }
        });
      }
    } catch (_) {}
  }

  void _showAttachmentMenu() {
    if (_attachedPaths.length >= maxAttachmentsLimit) {
      _showLimitReachedNotice();
      return;
    }
    ComposerAttachmentMenu.show(
      context: context,
      onPickMedia: _pickMedia,
      onPickCamera: () => _pickImage(ImageSource.camera),
      onPickFile: _pickFile,
    );
  }

  void _toggleEmojiPicker() {
    if (_showEmojiPanel) {
      setState(() => _showEmojiPanel = false);
      _focusNode.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
      setState(() => _showEmojiPanel = true);
    }
  }

  void _handleEmojiBackspace() {
    final text = _controller.text;
    if (text.isEmpty) return;

    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;

    if (start != end && start >= 0 && end <= text.length) {
      final newText = text.replaceRange(start, end, '');
      _controller.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: start),
      );
      setState(() {});
      return;
    }

    if (start <= 0) return;
    final before = text.substring(0, start);
    final runes = before.runes.toList();
    if (runes.isEmpty) return;
    // Strip trailing variation selector (FE0F) together with base rune
    if (runes.length >= 2 && runes.last == 0xFE0F) {
      runes.removeLast();
    }
    runes.removeLast();
    final updatedBefore = String.fromCharCodes(runes);
    final newText = '$updatedBefore${text.substring(start)}';
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: updatedBefore.length),
    );
    setState(() {});
  }

  Future<void> _handleSmartReplyPrediction() async {
    if (_isSuggestingReply) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    ChatCubit? chatCubit;
    try {
      chatCubit = context.read<ChatCubit>();
    } catch (_) {}
    if (chatCubit == null) return;

    setState(() => _isSuggestingReply = true);
    try {
      final result = await chatCubit.suggestReply();
      if (!mounted) return;

      result.fold(
        (_) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isArabic
                    ? 'تعذر جلب الرد المقترح'
                    : 'Failed to fetch reply suggestion',
              ),
              backgroundColor: const Color(0xFFEF4444),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        (suggested) {
          if (suggested != null && suggested.isNotEmpty) {
            _controller.text = suggested;
            _controller.selection = TextSelection.collapsed(
              offset: _controller.text.length,
            );
            setState(() {});
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic
                      ? 'لم يتم العثور على رد مقترح'
                      : 'No reply suggestion returned',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        },
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تعذر جلب الرد المقترح'
                : 'Failed to fetch reply suggestion',
          ),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSuggestingReply = false);
      }
    }
  }

  Future<void> _startRecording() async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    try {
      AppDiagnosticsService.log('chat.composer.recording_requested');
      // AudioRecorder creates a native MethodChannel session in its constructor.
      // Keep that work out of the normal text-composition path; create it only
      // after the user explicitly starts a recording.
      _audioRecorder ??= AudioRecorder();
      final hasPermission = await _audioRecorder!.hasPermission();
      if (!hasPermission) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isArabic
                    ? 'يرجى منح إذن استخدام الميكروفون لتسجيل الصوت'
                    : 'Microphone permission required to record audio',
              ),
            ),
          );
        }
        return;
      }

      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

      await _audioRecorder!.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );

      setState(() {
        _isRecording = true;
        _recordDuration = 0;
        _currentRecordingPath = path;
      });

      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _isRecording) {
          setState(() => _recordDuration++);
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'فشل بدء التسجيل: $e'
                  : 'Failed to start recording: $e',
            ),
          ),
        );
      }
    }
  }

  Future<void> _cancelRecording() async {
    try {
      _recordTimer?.cancel();
      if (_isRecording && _audioRecorder != null) {
        await _audioRecorder!.stop();
      }
      if (_currentRecordingPath != null) {
        final f = File(_currentRecordingPath!);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isRecording = false;
        _recordDuration = 0;
        _currentRecordingPath = null;
      });
    }
  }

  Future<void> _stopAndSendRecording() async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    try {
      _recordTimer?.cancel();
      String? finalPath;
      if (_audioRecorder != null) {
        finalPath = await _audioRecorder!.stop();
      }
      finalPath ??= _currentRecordingPath;

      if (finalPath != null && await File(finalPath).exists()) {
        if (_recordDuration < 1) {
          await File(finalPath).delete();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic ? 'التسجيل قصير جداً' : 'Recording too short',
                ),
                duration: const Duration(seconds: 1),
              ),
            );
          }
        } else {
          widget.onSend('', _isPrivateNote, [
            finalPath,
          ], widget.replyingToMessage?.id);
          widget.onCancelReply?.call();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic ? 'فشل حفظ التسجيل: $e' : 'Failed to save recording: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRecording = false;
          _recordDuration = 0;
          _currentRecordingPath = null;
        });
      }
    }
  }

  void _showTemplatesSheet() {
    SendTemplateModal.show(
      context: context,
      templates: MessageTemplateRegistry.approvedTemplates,
      onSend: (template) {
        widget.onSend(template.fullText, false, null, null);
      },
    );
  }

  Future<void> _handleSummarize() async {
    if (_isSummarizing) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    ChatCubit? chatCubit;
    try {
      chatCubit = context.read<ChatCubit>();
    } catch (_) {}
    if (chatCubit == null) return;

    setState(() => _isSummarizing = true);
    try {
      final result = await chatCubit.summarizeConversation();
      if (!mounted) return;
      result.fold(
        (failure) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                failure.message.isNotEmpty
                    ? failure.message
                    : (isArabic
                          ? 'تعذر تلخيص المحادثة'
                          : 'Failed to summarize conversation'),
              ),
              backgroundColor: const Color(0xFFEF4444),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        (summary) {
          if (summary == null || summary.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic
                      ? 'لم يرجع التلخيص أي محتوى'
                      : 'The summary response was empty',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
            return;
          }
          ComposerAiSummaryModal.show(
            context: context,
            summary: summary,
            onAddPrivateNote: (summary) {
              setState(() => _isPrivateNote = true);
              insertText(summary);
            },
          );
        },
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'تعذر تلخيص المحادثة'
                : 'Failed to summarize conversation',
          ),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSummarizing = false);
    }
  }

  Future<void> _handleSchedule() async {
    if (_isSubmitting || widget.isScheduling || widget.onSchedule == null) {
      return;
    }
    HapticFeedback.mediumImpact();
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    if (_isPrivateNote) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'لا يمكن جدولة الملاحظات الخاصة'
                : 'Private notes cannot be scheduled',
          ),
        ),
      );
      return;
    }

    if (_isAttachingSnippet) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'جاري تجهيز المرفق، يرجى الانتظار...'
                : 'Preparing attachment, please wait...',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final text = _controller.text.trim();
    if (text.isEmpty && _attachedPaths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'اكتب رسالة أو أرفق ملفاً لجدولته'
                : 'Write a message or attach a file to schedule',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final pickedTime = await ScheduleMessageSheet.show(context);
    if (pickedTime == null || !mounted) return;

    await _submitSchedule(pickedTime);
  }

  Future<void> _submitSchedule(DateTime scheduledAt) async {
    if (widget.onSchedule == null) return;
    final text = _controller.text.trim();
    if (text.isEmpty && _attachedPaths.isEmpty) return;

    final signature =
        '$text|${_attachedPaths.join(',')}|${scheduledAt.toIso8601String()}';
    if (_pendingScheduleRequestId == null ||
        _pendingScheduleSignature != signature) {
      _pendingScheduleRequestId = const Uuid().v4();
      _pendingScheduleSignature = signature;
    }

    final reqId = _pendingScheduleRequestId!;
    final attachments = List<String>.from(_attachedPaths);
    final inReplyToId = widget.replyingToMessage?.id;

    final error = await widget.onSchedule!(
      reqId,
      scheduledAt,
      text,
      attachments,
      inReplyToId,
    );

    if (!mounted) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    if (error == null) {
      _controller.clear();
      setState(() {
        _attachedPaths.clear();
        _pendingScheduleRequestId = null;
        _pendingScheduleSignature = null;
      });
      widget.onCancelReply?.call();
    } else {
      // Keep draft and _pendingScheduleRequestId so retrying avoids duplicates
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: const Color(0xFFEF4444),
          action: SnackBarAction(
            label: isArabic ? 'إعادة المحاولة' : 'Retry',
            textColor: Colors.white,
            onPressed: () => _submitSchedule(scheduledAt),
          ),
        ),
      );
    }
  }

  void _handleSend() {
    if (_isSubmitting || widget.isScheduling) return;
    if (_isAttachingSnippet) {
      final isArabic = Localizations.localeOf(context).languageCode == 'ar';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic ? 'جاري تجهيز المرفق...' : 'Preparing attachment...',
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 1),
        ),
      );
      return;
    }

    final text = _controller.text.trim();
    if (text.isEmpty && _attachedPaths.isEmpty) {
      if (!widget.canReply && !_isPrivateNote) {
        if (widget.onOpenTemplates != null) {
          widget.onOpenTemplates!();
        } else {
          _showTemplatesSheet();
        }
      }
      return;
    }

    _isSubmitting = true;
    try {
      AppDiagnosticsService.log('chat.composer.send_started');
      final pathsToSend = _attachedPaths.isNotEmpty
          ? List<String>.from(_attachedPaths.take(maxAttachmentsLimit))
          : null;
      final inReplyTo = widget.replyingToMessage?.id;
      final isPrivate = _isPrivateNote;

      _controller.clear();
      setState(() {
        _attachedPaths.clear();
        _isPrivateNote = false;
      });

      widget.onSend(text, isPrivate, pathsToSend, inReplyTo);
      widget.onCancelReply?.call();
    } finally {
      _isSubmitting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bool isRestricted = !widget.canReply && !_isPrivateNote;

    final containerBg = isDark
        ? const Color(0xFF0F1012)
        : const Color(0xFFF9FAFB);
    final borderColor = isDark
        ? const Color(0xFF23252A)
        : const Color(0xFFE5E7EB);
    final textPrimary = isDark
        ? const Color(0xFFEDEEF0)
        : const Color(0xFF282E34);
    final textSecondary = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF626F7F);

    final hasContent =
        _controller.text.trim().isNotEmpty || _attachedPaths.isNotEmpty;

    return PopScope(
      canPop: !_showEmojiPanel,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _showEmojiPanel) {
          setState(() => _showEmojiPanel = false);
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: containerBg,
          border: Border(top: BorderSide(color: borderColor, width: 1)),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ComposerSuggestionsPopup(
                suggestionTrigger: _suggestionTrigger,
                suggestionQuery: _suggestionQuery,
                cannedResponses: widget.cannedResponses,
                agents: widget.agents,
                isDark: isDark,
                isArabic: isArabic,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                onSelectCannedResponse: _selectCannedResponse,
                onSelectAgentMention: _selectAgentMention,
              ),
              if (widget.replyingToMessage != null)
                ComposerReplyBanner(
                  replyingToMessage: widget.replyingToMessage,
                  isDark: isDark,
                  isArabic: isArabic,
                  onCancelReply: widget.onCancelReply,
                ),
              ComposerAttachmentPreviewBar(
                attachedPaths: _attachedPaths,
                maxAttachmentsLimit: maxAttachmentsLimit,
                isAttachingSnippet: _isAttachingSnippet,
                onRemove: (index) =>
                    setState(() => _attachedPaths.removeAt(index)),
              ),
              if (isRestricted)
                ComposerRestrictedBanner(
                  channelType: widget.channelType,
                  channelName: widget.channelName,
                  isDark: isDark,
                  isArabic: isArabic,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  onOpenTemplates:
                      widget.onOpenTemplates ?? _showTemplatesSheet,
                )
              else
                ComposerStandardInput(
                  isDark: isDark,
                  isArabic: isArabic,
                  isPrivateNote: _isPrivateNote,
                  channelName: widget.channelName,
                  channelType: widget.channelType,
                  controller: _controller,
                  focusNode: _focusNode,
                  isRecording: _isRecording,
                  recordingBar: ComposerRecordingBar(
                    recordDuration: _recordDuration,
                    isDark: isDark,
                    isArabic: isArabic,
                    onCancel: _cancelRecording,
                    onSend: _stopAndSendRecording,
                  ),
                  isSending: widget.isSending,
                  isScheduling: widget.isScheduling,
                  hasContent: hasContent,
                  isEmojiPickerOpen: _showEmojiPanel,
                  isSuggestingReply: _isSuggestingReply,
                  onSmartReply: _handleSmartReplyPrediction,
                  onOpenCannedResponses: widget.onOpenCannedResponses,
                  onOpenEmojiPicker: _toggleEmojiPicker,
                  onOpenAttachmentMenu: _showAttachmentMenu,
                  onStartRecording: _startRecording,
                  onSchedule: widget.onSchedule != null
                      ? _handleSchedule
                      : null,
                  onSend: _handleSend,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
                child: Row(
                  children: [
                    InkWell(
                      onTap: () =>
                          setState(() => _isPrivateNote = !_isPrivateNote),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            HugeIcon(
                              icon: HugeIcons.strokeRoundedNote01,
                              size: 14,
                              color: _isPrivateNote
                                  ? const Color(0xFFD97706)
                                  : textPrimary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _isPrivateNote
                                  ? (isArabic
                                        ? 'إلغاء الملاحظة'
                                        : 'Cancel note')
                                  : (isArabic ? 'إضافة ملاحظة' : 'Add note'),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: _isPrivateNote
                                    ? const Color(0xFFD97706)
                                    : textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _isSummarizing ? null : _handleSummarize,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_isSummarizing)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                  color: Color(0xFF8B5CF6),
                                ),
                              )
                            else
                              const HugeIcon(
                                icon: HugeIcons.strokeRoundedSparkles,
                                size: 14,
                                color: Color(0xFF8B5CF6),
                              ),
                            const SizedBox(width: 4),
                            Text(
                              isArabic ? 'تلخيص' : 'Summarize',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF8B5CF6),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showEmojiPanel && !isRestricted)
                ComposerEmojiPicker(
                  onSelectEmoji: insertText,
                  onBackspace: _handleEmojiBackspace,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
