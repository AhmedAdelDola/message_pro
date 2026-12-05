import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:message_pro/core/storage/local_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDirectory;
  late List<dynamic> boxes;
  late LazyBox<dynamic> messagesBox;
  late LocalCacheService cache;

  setUp(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'message_pro_cache_test',
    );
    Hive.init(hiveDirectory.path);
    final conversationsBox = await Hive.openBox<dynamic>(
      'mp_conversations_cache',
    );
    messagesBox = await Hive.openLazyBox<dynamic>('mp_messages_cache');
    final metadataBox = await Hive.openBox<dynamic>('mp_metadata_cache');
    final contactsBox = await Hive.openBox<dynamic>('mp_contacts_cache');
    final agentsBox = await Hive.openBox<dynamic>('mp_agents_cache');
    boxes = [
      conversationsBox,
      messagesBox,
      metadataBox,
      contactsBox,
      agentsBox,
    ];
    cache = LocalCacheService.forTesting(
      conversationsBox: conversationsBox,
      messagesBox: messagesBox,
      metadataBox: metadataBox,
      contactsBox: contactsBox,
      agentsBox: agentsBox,
    );
    for (var i = 0; i < boxes.length; i++) {
      await boxes[i].put('workspace_data_$i', {'account_id': 10 + i});
    }
  });

  tearDown(() async {
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  test('clearAll removes data from every account-scoped cache box', () async {
    await cache.clearAll();

    expect(boxes.map((box) => box.length), everyElement(0));
  });

  test('message cache keeps only the newest 100 conversations', () async {
    for (var id = 1; id <= 101; id++) {
      await cache.saveRawMessages(id, [
        {'id': id, 'content': 'message $id'},
      ]);
    }

    expect(messagesBox.containsKey('conv_1'), isFalse);
    expect(messagesBox.containsKey('conv_2'), isTrue);
    expect(messagesBox.containsKey('conv_101'), isTrue);
  });

  test('reading a cached conversation refreshes its LRU position', () async {
    for (var id = 1; id <= 100; id++) {
      await cache.saveRawMessages(id, [
        {'id': id, 'content': 'message $id'},
      ]);
    }
    await cache.getCachedMessages(1);
    await cache.saveRawMessages(101, [
      {'id': 101, 'content': 'message 101'},
    ]);

    // Accessing conversation 1 made conversation 2 the least recently used.
    expect(messagesBox.containsKey('conv_1'), isTrue);
    expect(messagesBox.containsKey('conv_2'), isFalse);
  });
}
