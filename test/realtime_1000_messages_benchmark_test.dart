import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/data/models/message.dart';
import 'package:message_pro/logic/conversation/services/conversation_filter_helper.dart';

void main() {
  test('Simulate 5000 existing + 5000 new customers + consecutive team media replies', () {
    final baseTime = DateTime(2026, 12, 2, 11, 30, 0);

    // 1. Seed 5,000 existing conversations in memory
    final initialConvs = <Conversation>[
      for (int i = 1; i <= 5000; i++)
        Conversation.fromJson({
          'id': i,
          'account_id': 1,
          'inbox_id': 5,
          'status': 'open',
          'unread_count': 0,
          'updated_at': baseTime.subtract(Duration(minutes: i)).toIso8601String(),
          'meta': {
            'sender': {
              'id': 1000 + i,
              'name': 'Existing Customer $i',
              'phone_number': '+20100000${i.toString().padLeft(4, '0')}',
            },
          },
        }),
    ];

    // 2. Build 13,250 mixed realtime events:
    // - 5,000 incoming messages from existing customers
    // - 5,000 incoming messages from brand new customers
    // - 3,250 consecutive team replies (text, multi-image, audio, video)
    final payloads = <Map<String, dynamic>>[];
    int msgSeq = 1;
    final replyKinds = ['text', 'images', 'audio', 'video'];

    for (int i = 1; i <= 5000; i++) {
      final ts = baseTime.add(Duration(milliseconds: i * 3)).toIso8601String();
      payloads.add({
        'id': msgSeq++,
        'conversation_id': i,
        'account_id': 1,
        'inbox_id': 5,
        'content': 'Existing customer follow-up #$i',
        'message_type': 0,
        'private': false,
        'created_at': ts,
        'sender': {'id': 1000 + i, 'name': 'Existing Customer $i', 'type': 'contact'},
      });

      if (i % 5 == 0) {
        // Team sends 2 consecutive replies (text + media)
        for (int step = 0; step < 2; step++) {
          final kind = replyKinds[(i + step) % replyKinds.length];
          final rTs = baseTime
              .add(Duration(milliseconds: i * 3 + step + 1))
              .toIso8601String();
          final attachments = <Map<String, dynamic>>[];
          String? content;
          if (kind == 'text') {
            content = 'Quick reply #$i-$step';
          } else if (kind == 'images') {
            content = 'Catalog batch';
            for (int img = 0; img < 4; img++) {
              attachments.add({
                'id': msgSeq * 10 + img,
                'file_type': 'image',
                'data_url': 'https://cdn.example.com/c_${i}_$img.jpg',
              });
            }
          } else if (kind == 'audio') {
            attachments.add({
              'id': msgSeq * 10,
              'file_type': 'audio',
              'data_url': 'https://cdn.example.com/v_$i.ogg',
            });
          } else {
            attachments.add({
              'id': msgSeq * 10,
              'file_type': 'video',
              'data_url': 'https://cdn.example.com/vid_$i.mp4',
            });
          }

          payloads.add({
            'id': msgSeq++,
            'conversation_id': i,
            'account_id': 1,
            'inbox_id': 5,
            'content': content,
            'message_type': 1,
            'private': false,
            'created_at': rTs,
            'attachments': attachments,
            'sender': {'id': 200 + (i % 15), 'name': 'Agent ${i % 15}', 'type': 'user'},
          });
        }
      }
    }

    for (int j = 5001; j <= 10000; j++) {
      final ts = baseTime.add(Duration(milliseconds: j * 3)).toIso8601String();
      payloads.add({
        'id': msgSeq++,
        'conversation_id': j,
        'account_id': 1,
        'inbox_id': 5,
        'content': 'New customer inquiry #$j',
        'message_type': 0,
        'private': false,
        'created_at': ts,
        'sender': {'id': 10000 + j, 'name': 'New Customer $j', 'type': 'contact'},
        'conversation': {
          'id': j,
          'account_id': 1,
          'inbox_id': 5,
          'status': 'open',
          'unread_count': 1,
          'updated_at': ts,
          'meta': {
            'sender': {'id': 10000 + j, 'name': 'New Customer $j'},
          },
        },
      });

      if (j % 4 == 0) {
        final rTs = baseTime.add(Duration(milliseconds: j * 3 + 1)).toIso8601String();
        payloads.add({
          'id': msgSeq++,
          'conversation_id': j,
          'account_id': 1,
          'inbox_id': 5,
          'content': 'Welcome reply #$j',
          'message_type': 1,
          'private': false,
          'created_at': rTs,
          'sender': {'id': 200 + (j % 15), 'name': 'Agent ${j % 15}', 'type': 'user'},
        });
      }
    }

    // Parse all payloads
    final parseSw = Stopwatch()..start();
    final parsed = <(int convId, Message msg, Conversation? newConv)>[];
    for (final p in payloads) {
      final msg = Message.fromJson(p);
      final convMap = p['conversation'];
      final newConv = convMap is Map
          ? Conversation.fromJson(Map<String, dynamic>.from(convMap))
              .copyWith(lastMessage: msg)
          : null;
      parsed.add((p['conversation_id'] as int, msg, newConv));
    }
    parseSw.stop();

    // A) Old unbatched approach (emit + filter + sort per event across 1500->2500 convs)
    final oldSw = Stopwatch()..start();
    var oldList = List<Conversation>.from(initialConvs);
    int oldEmits = 0;
    for (final (convId, msg, newConv) in parsed) {
      final idx = oldList.indexWhere((c) => c.id == convId);
      if (idx >= 0) {
        final updated = oldList[idx].copyWith(
          lastMessage: msg,
          unreadCount: msg.isIncoming ? oldList[idx].unreadCount + 1 : oldList[idx].unreadCount,
          updatedAt: msg.createdAt,
        );
        oldList = List<Conversation>.from(oldList)
          ..removeAt(idx)
          ..insert(0, updated);
        oldEmits++;
      } else if (newConv != null) {
        oldList = [newConv, ...oldList];
        oldEmits++;
      }
      final filtered = ConversationFilterHelper.applyFiltersAndSorting(
        oldList,
        isAllTab: true,
      );
      filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }
    oldSw.stop();

    // B) New Leading + Trailing batched Map-backed approach (batches of ~100 events / 80ms)
    final newSw = Stopwatch()..start();
    final convMap = <int, Conversation>{for (final c in initialConvs) c.id: c};
    int newEmits = 0;
    const batchSize = 100;
    for (int offset = 0; offset < parsed.length; offset += batchSize) {
      final end = (offset + batchSize).clamp(0, parsed.length);
      for (int k = offset; k < end; k++) {
        final (convId, msg, newConv) = parsed[k];
        final existing = convMap[convId];
        if (existing != null) {
          convMap[convId] = existing.copyWith(
            lastMessage: msg,
            unreadCount: msg.isIncoming ? existing.unreadCount + 1 : existing.unreadCount,
            updatedAt: msg.createdAt,
          );
        } else if (newConv != null) {
          convMap[convId] = newConv;
        }
      }
      final filtered = ConversationFilterHelper.applyFiltersAndSorting(
        convMap.values.toList(),
        isAllTab: true,
      );
      filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      newEmits++;
    }
    newSw.stop();

    // ignore: avoid_print
    print('=== Heavy Load Simulation (5000 Existing + 5000 New + Consecutive Media Replies) ===');
    // ignore: avoid_print
    print('Total events: ${payloads.length} | Final conversations: ${convMap.length}');
    // ignore: avoid_print
    print('Parse time (${payloads.length} events): ${parseSw.elapsedMilliseconds} ms');
    // ignore: avoid_print
    print('OLD Unbatched ($oldEmits UI rebuilds/sorts): ${oldSw.elapsedMilliseconds} ms');
    // ignore: avoid_print
    print('NEW Batched ($newEmits UI rebuilds/sorts): ${newSw.elapsedMilliseconds} ms');

    expect(convMap.length, 10000);
    expect(oldList.length, 10000);
  });
}
