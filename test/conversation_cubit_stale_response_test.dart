import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/error/failures.dart';
import 'package:message_pro/core/network/websocket_client.dart';
import 'package:message_pro/core/storage/secure_storage_service.dart';
import 'package:message_pro/data/models/contact.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/data/models/conversation_filter_options.dart';
import 'package:message_pro/data/models/user.dart';
import 'package:message_pro/data/repositories/conversation_repository.dart';
import 'package:message_pro/logic/conversation/conversation_cubit.dart';

class _DelayedConversationRepository implements IConversationRepository {
  final calls = <Completer<Either<Failure, List<Conversation>>>>[];
  final secondRequestStarted = Completer<void>();

  @override
  Future<Either<Failure, List<Conversation>>> getConversations({
    String status = 'open',
    String assigneeType = 'me',
    int? inboxId,
    int? teamId,
    String? label,
    int? assigneeId,
    int? assigneeAgentBotId,
    int? lifecycleStageId,
    String sortBy = 'last_activity_at_desc',
    bool unrepliedOnly = false,
    int page = 1,
  }) {
    final request = Completer<Either<Failure, List<Conversation>>>();
    calls.add(request);
    if (calls.length == 2) secondRequestStarted.complete();
    return request.future;
  }

  @override
  Future<Either<Failure, ConversationFilterOptions>>
  fetchFilterOptions() async => const Right(ConversationFilterOptions());

  @override
  Future<Either<Failure, List<Inbox>>> fetchInboxes() async => const Right([]);

  @override
  Future<Either<Failure, List<Label>>> fetchLabels() async => const Right([]);

  @override
  Future<Either<Failure, List<Team>>> fetchTeams() async => const Right([]);

  @override
  Future<Either<Failure, List<User>>> fetchAgents() async => const Right([]);

  @override
  Future<Either<Failure, List<User>>> fetchAssignableAgents({
    int? inboxId,
    List<int>? inboxIds,
    bool forceRefresh = false,
  }) async => const Right([]);

  @override
  Future<Either<Failure, List<LifecycleStage>>> fetchLifecycleStages() async =>
      const Right([]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSecureStorage implements SecureStorageService {
  @override
  int? get activeAccountId => null;

  @override
  Future<int?> getActiveAccountId() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Conversation _conversation(int id) => Conversation.fromJson({
  'id': id,
  'account_id': 1,
  'inbox_id': 2,
  'status': 'open',
  'updated_at': DateTime(2026, 1, id).toIso8601String(),
  'meta': {
    'sender': {'id': id, 'name': 'Customer $id'},
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('late response from an older inbox request is ignored', () async {
    final repository = _DelayedConversationRepository();
    final cubit = ConversationCubit(
      repo: repository,
      ws: ActionCableClient(),
      storage: _FakeSecureStorage(),
    );
    addTearDown(cubit.close);

    while (repository.calls.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    final newestRequest = cubit.loadConversations();
    await repository.secondRequestStarted.future;

    repository.calls[1].complete(Right([_conversation(2)]));
    await newestRequest;
    repository.calls[0].complete(Right([_conversation(1)]));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.conversations.map((conversation) => conversation.id), [
      2,
    ]);
  });
}
