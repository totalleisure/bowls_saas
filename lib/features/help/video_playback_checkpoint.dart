import 'package:media_kit/media_kit.dart';

/// Shared by rotation and retry: replacing a media source must not reset place.
class VideoPlaybackCheckpoint {
  const VideoPlaybackCheckpoint(this.position, this.playing);
  factory VideoPlaybackCheckpoint.capture(Player player) =>
      VideoPlaybackCheckpoint(player.state.position, player.state.playing);
  final Duration position;
  final bool playing;

  static Future<void> waitForReady(Player player) async {
    // open() accepts the file before the decoder has loaded it. Seeking before
    // the new duration is reported can silently leave playback at zero.
    if (player.state.duration > Duration.zero) return;
    await player.stream.duration
        .firstWhere((d) => d > Duration.zero)
        .timeout(const Duration(seconds: 30));
  }

  Future<void> restorePosition(Player player, {required Duration limit}) async {
    final target = position < limit ? position : limit;
    if (target > Duration.zero) await player.seek(target);
  }

  Future<void> resume(Player player, {required bool foreground}) async {
    if (playing && foreground) {
      await player.play();
    } else {
      await player.pause();
    }
  }
}
