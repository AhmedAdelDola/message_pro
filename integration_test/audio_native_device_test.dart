import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android audio player starts, pauses, resumes, stops and disposes', (
    tester,
  ) async {
    final player = AudioPlayer();
    final started = player.onPlayerStateChanged
        .firstWhere((state) => state == PlayerState.playing)
        .timeout(const Duration(seconds: 10));

    await player.play(
      AssetSource('sounds/message_sent.wav'),
      mode: PlayerMode.lowLatency,
    );
    await started;
    await player.pause();
    await player.resume();
    await player.stop();
    await player.dispose();
  });
}
