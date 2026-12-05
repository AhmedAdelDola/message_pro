import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/services/sound_service.dart';

class _FakeAudioPlayer implements AudioPlayer {
  int playCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    playCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('preview and outgoing sounds reuse players and dispose once', () async {
    final players = <_FakeAudioPlayer>[];
    final service = SoundService.forTesting(
      playerFactory: () {
        final player = _FakeAudioPlayer();
        players.add(player);
        return player;
      },
    );

    await service.playPreview('pop');
    await service.playPreview('note');
    await service.playOutgoingSound();
    await service.playOutgoingSound();

    expect(players, hasLength(2));
    expect(players[0].playCalls, 2);
    expect(players[0].stopCalls, 2);
    expect(players[1].playCalls, 2);
    expect(players[1].stopCalls, 2);

    await service.dispose();

    expect(players.map((player) => player.disposeCalls), [1, 1]);
  });
}
