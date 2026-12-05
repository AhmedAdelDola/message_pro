import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/network/websocket_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'WebSocket becomes online only after RoomChannel confirmation',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final connections = <WebSocket>[];
      final serverSubscription = server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        connections.add(socket);
        socket.listen((raw) {
          final message = jsonDecode(raw.toString()) as Map<String, dynamic>;
          if (message['command'] == 'subscribe') {
            Timer(const Duration(milliseconds: 150), () {
              if (socket.readyState == WebSocket.open) {
                socket.add(jsonEncode({'type': 'confirm_subscription'}));
              }
            });
          }
        });
      });
      addTearDown(() async {
        for (final socket in connections) {
          await socket.close();
        }
        await serverSubscription.cancel();
        await server.close(force: true);
      });

      final client = ActionCableClient.forTesting(
        channelFactory: WebSocketChannel.connect,
      );
      addTearDown(() => client.disconnect(clearSession: true));
      final confirmed = client.isConnectedStream
          .firstWhere((connected) => connected)
          .timeout(const Duration(seconds: 3));

      await client.connect(
        pubSubToken: 'test-token',
        accountId: 20,
        userId: 30,
        customWsUrl: 'ws://${server.address.address}:${server.port}',
      );

      expect(client.isConnected, isFalse);
      expect(client.isConnecting, isTrue);

      await confirmed;

      expect(client.isConnected, isTrue);
      expect(client.isConnecting, isFalse);
    },
  );
}
