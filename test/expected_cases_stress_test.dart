import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/data/models/message.dart';
import 'package:message_pro/ui/screens/chat/widgets/bubble/bubble_ad_referral_card.dart';
import 'package:message_pro/ui/screens/chat/widgets/bubble/bubble_attachments_view.dart';
import 'package:message_pro/ui/screens/chat/widgets/chat_message_list.dart';

void main() {
  group('All Expected User Cases', () {
    testWidgets(
      'Case 1: Facebook meta_ad_referral card renders headline and Ad ID',
      (tester) async {
        final msg = Message.fromJson({
          'id': 7423331,
          'conversation_id': 5077,
          'account_id': 339,
          'content': 'هل يمكنك إخباري بالمزيد عن إعلانك؟',
          'message_type': 0,
          'private': false,
          'created_at': 1796219391,
          'content_attributes': {
            'meta_ad_referral': {
              'platform': 'facebook',
              'source_type': 'OPEN_THREAD',
              'source_id': '120253451301990229',
              'referral_source': 'ADS',
              'headline': 'مبيعات جسر ومدينة نصر 11/28',
              'video_url': 'https://cdn.example.com/thumb.jpg',
            },
          },
        });

        expect(msg.referral, isNotNull);
        expect(msg.referral!.hasContent, isTrue);
        expect(msg.referral!.sourceId, '120253451301990229');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BubbleAdReferralCard(
                referral: msg.referral!,
                messageContent: msg.cleanContent,
                isDark: true,
                isArabic: true,
              ),
            ),
          ),
        );

        expect(find.text('مبيعات جسر ومدينة نصر 11/28'), findsOneWidget);
        expect(find.text('Ad ID: 120253451301990229'), findsOneWidget);
      },
    );

    testWidgets(
      'Case 2: 2x2 Image Grid with +2 overlay for 6 consecutive images',
      (tester) async {
        final baseTime = DateTime(2026, 12, 5, 11, 0);
        final conv = Conversation.fromJson({
          'id': 10,
          'account_id': 339,
          'inbox_id': 5,
          'status': 'open',
          'updated_at': baseTime.toIso8601String(),
          'meta': {
            'sender': {'id': 99, 'name': 'Test Customer'},
          },
        });

        final msgs = <Message>[
          for (int i = 1; i <= 6; i++)
            Message.fromJson({
              'id': 800 + i,
              'conversation_id': 10,
              'account_id': 339,
              'content': '',
              'message_type': 0,
              'private': false,
              'created_at': baseTime
                  .add(Duration(seconds: i * 5))
                  .toIso8601String(),
              'sender': {'id': 99, 'name': 'Test Customer', 'type': 'contact'},
              'attachments': [
                {
                  'id': 900 + i,
                  'file_type': 'image',
                  'data_url': 'https://cdn.example.com/img_$i.jpg',
                },
              ],
            }),
        ];

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        var listItemsCalculatedCount = 0;
        final chatList = ChatMessageList(
          messages: msgs,
          scrollController: scrollController,
          highlightedMessageId: null,
          conversation: conv,
          currentUser: null,
          onReply: (_) {},
          onScrollToMessage: (_, [_]) {},
          onEditMessage: (_) {},
          onReact: (_, _) {},
          onViewReactions: (_) {},
          onRetry: (_) {},
          onRefresh: () async {},
          onItemsCalculated: (_) => listItemsCalculatedCount++,
        );

        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(home: Scaffold(body: chatList)),
          ),
        );

        expect(listItemsCalculatedCount, 1);
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(home: Scaffold(body: chatList)),
          ),
        );
        expect(listItemsCalculatedCount, 1);

        // All 6 consecutive image-only messages collapse into 1 BubbleAttachmentsView with 2x2 grid + '+2'
        expect(find.byType(BubbleAttachmentsView), findsOneWidget);
        expect(find.text('+2'), findsOneWidget);
      },
    );

    test(
      'Case 3: Conversation unreplied logic handles private notes, templates, resolved, and waiting_since',
      () {
        final privateNoteAfterCustomer = Conversation.fromJson({
          'id': 1,
          'account_id': 339,
          'inbox_id': 357,
          'status': 'open',
          'unread_count': 0,
          'waiting_since': 1796266224,
          'updated_at': 1796266245,
          'created_at': 1796266224,
          'meta': {
            'sender': {'id': 1, 'name': 'A'},
          },
          'last_non_activity_message': {
            'id': 2,
            'conversation_id': 1,
            'content': 'Internal note',
            'message_type': 1,
            'private': true,
            'created_at': 1796266245,
          },
          'last_public_message': {
            'id': 1,
            'conversation_id': 1,
            'content': 'Hello',
            'message_type': 0,
            'private': false,
            'created_at': 1796266224,
          },
        });
        expect(privateNoteAfterCustomer.isUnreplied(), isTrue);

        final templateReplied = Conversation.fromJson({
          'id': 2,
          'account_id': 339,
          'inbox_id': 357,
          'status': 'open',
          'unread_count': 2,
          'updated_at': 1796266245,
          'created_at': 1796266224,
          'meta': {
            'sender': {'id': 2, 'name': 'B'},
          },
          'last_public_message': {
            'id': 3,
            'conversation_id': 2,
            'content': 'Template',
            'message_type': 3,
            'private': false,
            'created_at': 1796266245,
          },
        });
        expect(templateReplied.isUnreplied(), isFalse);
      },
    );
  });
}
