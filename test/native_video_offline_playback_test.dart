import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_kit/media_kit.dart';
import 'package:bowls_saas/features/help/video_guides_repository.dart';
import 'package:bowls_saas/features/help/video_downloads_io.dart';
import 'package:bowls_saas/features/help/video_playback_checkpoint.dart';

Future<void> nearPosition(Player player, Duration target) async {
  bool close(Duration p) =>
      (p.inMilliseconds - target.inMilliseconds).abs() < 700;
  if (close(player.state.position)) return;
  await player.stream.position
      .firstWhere(close)
      .timeout(const Duration(seconds: 8));
}

void main() {
  final mpv = File('build/windows/x64/runner/Release/libmpv-2.dll').absolute;
  final supported = Platform.isWindows && mpv.existsSync();
  test(
    'native decoder preserves place on orientation replacement and completes using offline files only',
    () async {
      MediaKit.ensureInitialized(libmpv: mpv.path);
      final guides = VideoGuidesRepository().parse(
        await File('assets/video-guides/catalog.json').readAsString(),
      );
      final guide = guides.singleWhere((g) => g.id == 'guide-08');
      final root = await Directory.systemTemp.createTemp('tlb-native-offline-');
      Player? player;
      try {
        final downloads = NativeVideoDownloads(
          directory: root,
          clientFactory: () => MockClient((request) async {
            final file = File(
              'output/videos/hosted/member-library/${request.url.pathSegments.last}',
            );
            return http.Response.bytes(await file.readAsBytes(), 200);
          }),
        );
        for (final f in guide.availableFormats) {
          await downloads.download(f);
        }
        expect(downloads.savedCount, 2);
        // Restart with network access forbidden in the download service.
        final restarted = NativeVideoDownloads(
          directory: root,
          clientFactory: () => throw StateError('Network is unavailable'),
        );
        await restarted.refresh(guide.availableFormats);
        expect(restarted.savedCount, 2);
        // The actual decoder is also restricted to file URLs; no HTTP/TLS protocol.
        player = Player(
          configuration: const PlayerConfiguration(
            muted: true,
            protocolWhitelist: ['file'],
            title: 'Staging offline video check',
          ),
        );
        final landscape = guide.playbackFormatForOrientation(
          portrait: false,
          isDownloaded: (f) => restarted.saved(f) != null,
        );
        final portrait = guide.playbackFormatForOrientation(
          portrait: true,
          isDownloaded: (f) => restarted.saved(f) != null,
        );
        expect(landscape.name, 'landscape');
        expect(portrait.name, 'portrait');
        final landscapeFile = restarted.saved(landscape)!;
        final portraitFile = restarted.saved(portrait)!;
        expect(landscapeFile.video.scheme, 'file');
        expect(portraitFile.video.scheme, 'file');
        await player.open(Media(landscapeFile.video.toString()), play: false);
        await VideoPlaybackCheckpoint.waitForReady(player);
        await player.seek(const Duration(seconds: 8));
        await nearPosition(player, const Duration(seconds: 8));
        final paused = VideoPlaybackCheckpoint.capture(player);
        expect(paused.playing, isFalse);
        await player.open(Media(portraitFile.video.toString()), play: false);
        await VideoPlaybackCheckpoint.waitForReady(player);
        await paused.restorePosition(
          player,
          limit: Duration(seconds: portrait.seconds),
        );
        await paused.resume(player, foreground: true);
        await nearPosition(player, paused.position);
        expect(player.state.playing, isFalse);
        await player.play();
        await player.stream.position
            .firstWhere(
              (p) => p > paused.position + const Duration(milliseconds: 500),
            )
            .timeout(const Duration(seconds: 8));
        final playing = VideoPlaybackCheckpoint.capture(player);
        expect(playing.playing, isTrue);
        await player.open(Media(landscapeFile.video.toString()), play: false);
        await VideoPlaybackCheckpoint.waitForReady(player);
        await playing.restorePosition(
          player,
          limit: Duration(seconds: landscape.seconds),
        );
        await playing.resume(player, foreground: true);
        await nearPosition(player, playing.position);
        expect(player.state.playing, isTrue);
        if (landscapeFile.captions != null) {
          expect(landscapeFile.captions!.scheme, 'file');
          await player.setSubtitleTrack(
            SubtitleTrack.uri(landscapeFile.captions.toString()),
          );
        }
        final end = player.stream.completed
            .firstWhere((v) => v)
            .timeout(const Duration(seconds: 8));
        await player.seek(const Duration(seconds: 25));
        await player.play();
        expect(await end, isTrue);
        print(
          'PASS: local landscape → portrait at ${paused.position.inMilliseconds}ms (paused), portrait → landscape at ${playing.position.inMilliseconds}ms (playing), local captions and natural completion; network protocols disabled.',
        );
      } finally {
        await player?.dispose();
        await root.delete(recursive: true);
      }
    },
    skip: supported ? false : 'Requires the Windows staging decoder build',
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
