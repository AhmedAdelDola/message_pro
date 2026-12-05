import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/message.dart';
import 'package:message_pro/ui/screens/chat/widgets/message_bubble.dart';
import 'package:message_pro/ui/widgets/media_viewers/audio_player_bubble.dart';

void main() {
  testWidgets(
    'Simulate 15-minute voice notes exchanged between agent and user',
    (tester) async {
      final parseSw = Stopwatch()..start();

      // 1. Incoming 15-minute (900s) voice note
      final incomingMsg = Message.fromJson({
        'id': 9001,
        'conversation_id': 500,
        'account_id': 1,
        'inbox_id': 5,
        'content': '',
        'message_type': 0,
        'private': false,
        'status': 'sent',
        'created_at': DateTime(2026, 12, 5, 11, 15).toIso8601String(),
        'sender': {
          'id': 101,
          'name': 'Customer',
          'type': 'contact',
        },
        'attachments': [
          {
            'id': 5001,
            'file_type': 'audio',
            'data_url': 'https://cdn.example.com/voice_15m_in.ogg',
            'file_name': 'voice_15m_in.ogg',
            'file_size': 10800000, // ~10.8 MB for 15 min
            'duration': 900, // 15 minutes
          },
        ],
      });

      // 2. Outgoing 15-minute (900000ms) voice note from agent
      final outgoingMsg = Message.fromJson({
        'id': 9002,
        'conversation_id': 500,
        'account_id': 1,
        'inbox_id': 5,
        'content': '',
        'message_type': 1,
        'private': false,
        'status': 'read',
        'created_at': DateTime(2026, 12, 5, 11, 30).toIso8601String(),
        'sender': {
          'id': 202,
          'name': 'Agent',
          'type': 'user',
        },
        'attachments': [
          {
            'id': 5002,
            'file_type': 'audio',
            'data_url': 'https://cdn.example.com/voice_15m_out.m4a',
            'file_name': 'voice_15m_out.m4a',
            'file_size': 11500000,
            'metadata': {'duration': 900000}, // 15 minutes in ms
          },
        ],
      });

      parseSw.stop();

      expect(incomingMsg.attachments.single.duration, 900.0);
      expect(outgoingMsg.attachments.single.duration, 900.0);

      final buildSw = Stopwatch()..start();
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  MessageBubble(
                    message: incomingMsg,
                    contactName: 'Customer',
                  ),
                  MessageBubble(
                    message: outgoingMsg,
                    contactName: 'Customer',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      buildSw.stop();

      expect(find.byType(AudioPlayerBubble), findsNWidgets(2));
      expect(find.text('15:00'), findsNWidgets(2));

      // ignore: avoid_print
      print('=== 15-Min Voice Exchange Simulation ===');
      // ignore: avoid_print
      print('Parse 2x 15m voice payloads: ${parseSw.elapsedMilliseconds} ms');
      // ignore: avoid_print
      print('Render 2x 15m voice bubbles: ${buildSw.elapsedMilliseconds} ms');
      // ignore: avoid_print
      print('Displayed durations: 15:00 & 15:00 (lazy player, zero overflow)');
    },
  );
}
