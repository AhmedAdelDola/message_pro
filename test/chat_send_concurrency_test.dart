import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/error/failures.dart';
import 'package:message_pro/core/network/websocket_client.dart';
import 'package:message_pro/data/models/message.dart';
import 'package:message_pro/data/repositories/conversation_repository.dart';
import 'package:message_pro/data/repositories/services/scheduled_message_service.dart';
import 'package:message_pro/logic/chat/chat_cubit.dart';

class DeferredSendRepository implements IConversationRepository {
  final List<Completer<Either<Failure, Message>>> sends = [];
  int sendCallCount = 0;
  Map<String, dynamic>? receivedTemplateParams;

  @override
  Future<Either<Failure, Message>> sendMessage({
    required int conversationId,
    required String content,
    bool isPrivate = false,
    List<String>? attachmentPaths,
    int? inReplyToId,
    String? echoId,
  }) {
    sendCallCount++;
    final completer = Completer<Either<Failure, Message>>();
    sends.add(completer);
    return completer.future;
  }

  @override
  Future<Either<Failure, Message>> sendTemplateMessage({
    required int conversationId,
    required String templateName,
    required String category,
    required String language,
    required String content,
    Map<String, dynamic>? processedParams,
  }) async {
    receivedTemplateParams = processedParams;
    return const Left(ServerFailure('offline'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeScheduledMessageService implements ScheduledMessageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Message failedTemplate() => Message(
  id: -77,
  content: 'Hello',
  createdAt: DateTime.utc(2026),
  messageType: 3,
  status: 'failed',
  contentAttributes: {
    'template_params': {
      'name': 'welcome_customer',
      'processed_params': {'1': 'Amina'},
    },
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DeferredSendRepository repository;
  late ChatCubit cubit;

  setUp(() {
    repository = DeferredSendRepository();
    cubit = ChatCubit(
      conversationId: 0,
      repo: repository,
      ws: ActionCableClient(),
      scheduledService: FakeScheduledMessageService(),
    );
  });

  tearDown(() async => cubit.close());

  test(
    'one completed send does not clear the other in-flight send state',
    () async {
      final first = cubit.sendMessage(content: 'same text');
      final second = cubit.sendMessage(content: 'same text');
      expect(repository.sends, hasLength(2));

      repository.sends[0].complete(const Left(ServerFailure('offline')));
      await first;
      expect(cubit.state.isSending, isTrue);

      repository.sends[1].complete(const Left(ServerFailure('offline')));
      await second;
      expect(cubit.state.isSending, isFalse);
    },
  );

  test('two rapid retries of one failed message issue one send', () async {
    final message = Message(
      id: -12,
      content: 'retry me',
      createdAt: DateTime.utc(2026),
      messageType: 1,
      status: 'failed',
    );

    final first = cubit.retryMessage(message);
    final second = cubit.retryMessage(message);
    expect(repository.sendCallCount, 1);

    repository.sends.single.complete(const Left(ServerFailure('offline')));
    await Future.wait([first, second]);
    expect(repository.sendCallCount, 1);
  });

  test('template retry preserves processed parameters', () async {
    await cubit.retryMessage(failedTemplate());

    expect(repository.receivedTemplateParams, {'1': 'Amina'});
  });
}
