import 'package:dio/dio.dart';
import '../models/message_forward.dart';
import '../models/contact.dart';

abstract interface class MessageForwardRepository {
  void cancel();
  Future<ForwardPage> targets(ForwardSource source, String query, int page);
  Future<void> forward(ForwardSource source, int targetId, String requestId);
}

class ApiMessageForwardRepository implements MessageForwardRepository {
  final Dio _dio;
  final _cancelToken = CancelToken();
  @override
  void cancel() => _cancelToken.cancel();
  ApiMessageForwardRepository(this._dio);

  String _path(ForwardSource source) =>
      'conversations/${source.conversationId}/messages/${source.messageId}';

  // Pin the request to the workspace that opened the picker.
  Options _options(ForwardSource source) =>
      Options(extra: {'account_id_override': source.accountId});

  Future<T> _request<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      if (const {401, 403, 404, 422}.contains(code)) {
        throw ForwardFailure.unavailable;
      }
      throw code == null ? ForwardFailure.network : ForwardFailure.unexpected;
    } on FormatException {
      throw ForwardFailure.unexpected;
    } on TypeError {
      throw ForwardFailure.unexpected;
    }
  }

  // /forward_targets only gives an inbox name. Resolve it against the
  // authenticated inbox directory and check actual IDs before any write.
  final _directories = <int, List<Inbox>>{};

  Future<List<Inbox>> _directory(ForwardSource source) async {
    if (source.accountId <= 0 ||
        source.inboxId <= 0 ||
        source.conversationId <= 0 ||
        source.messageId <= 0) {
      throw ForwardFailure.unavailable;
    }
    final cached = _directories[source.accountId];
    if (cached != null) return cached;
    final response = await _dio.get<Map<String, dynamic>>(
      'inboxes',
      options: _options(source),
      cancelToken: _cancelToken,
    );
    final rows = response.data?['payload'] as List;
    return _directories[source.accountId] = rows
        .cast<Map<String, dynamic>>()
        .map(Inbox.fromJson)
        .toList();
  }

  Future<int?> _qrInbox(
    ForwardSource source,
    int id,
    List<Inbox> inboxes,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      'conversations/$id',
      options: _options(source),
      cancelToken: _cancelToken,
    );
    final data = response.data;
    if (data == null ||
        data['account_id'] != source.accountId ||
        data['id'] != id) {
      return null;
    }
    final inbox = inboxes.where((i) => i.id == data['inbox_id']).firstOrNull;
    if (inbox == null || !inbox.isWhatsAppQr) return null;
    final channel = data['meta']?['channel'];
    if (channel != null && channel != inbox.channelType) return null;
    return inbox.id;
  }

  @override
  Future<ForwardPage> targets(ForwardSource source, String query, int page) =>
      _request(() async {
        final inboxes = await _directory(source);
        if (!inboxes.any((i) => i.id == source.inboxId && i.isWhatsAppQr)) {
          throw ForwardFailure.unavailable;
        }
        final response = await _dio.get<Map<String, dynamic>>(
          '${_path(source)}/forward_targets',
          queryParameters: {'page': page, if (query.isNotEmpty) 'q': query},
          options: _options(source),
          cancelToken: _cancelToken,
        );
        final data = response.data;
        if (data == null || data['payload'] is! List) {
          throw const FormatException();
        }
        final rows = (data['payload'] as List).cast<Map<String, dynamic>>();
        final targets = <ForwardTarget>[];
        for (final row in rows) {
          final target = ForwardTarget.fromJson(row);
          if (target.id == source.conversationId) continue;
          final matches = inboxes.where((i) => i.name.trim() == target.inbox);
          if (!matches.any((i) => i.isWhatsAppQr)) continue;
          if (matches.any((i) => !i.isWhatsAppQr) &&
              await _qrInbox(source, target.id, inboxes) == null) {
            continue;
          }
          targets.add(target);
        }
        return (
          targets: targets,
          hasMore: data['has_more'] == true && rows.isNotEmpty,
        );
      });

  @override
  Future<void> forward(ForwardSource source, int targetId, String requestId) =>
      _request(() async {
        if (targetId <= 0 || targetId == source.conversationId) {
          throw ForwardFailure.unavailable;
        }
        final inboxes = await _directory(source);
        final verified = await Future.wait([
          _qrInbox(source, source.conversationId, inboxes),
          _qrInbox(source, targetId, inboxes),
        ]);
        if (verified.first != source.inboxId || verified.last == null) {
          throw ForwardFailure.unavailable;
        }
        final response = await _dio.post<Map<String, dynamic>>(
          '${_path(source)}/forward',
          data: {'target_conversation_id': targetId, 'request_id': requestId},
          options: _options(source),
          cancelToken: _cancelToken,
        );
        final data = response.data;
        if (response.statusCode != 201 ||
            data?['id'] is! int ||
            data?['conversation_id'] is! int) {
          throw const FormatException();
        }
      });
}
