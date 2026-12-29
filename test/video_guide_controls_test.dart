import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/help/video_guide_controls.dart';

void main() {
  testWidgets(
    'ready controls stay visible without hover and after the pointer leaves',
    (t) async {
      var play = 0, back = 0, forward = 0, sound = 0, fullscreen = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: VideoGuideControlBar(
                preparing: false,
                downloaded: false,
                buffering: false,
                playing: false,
                position: Duration.zero,
                duration: const Duration(seconds: 46),
                muted: false,
                fullscreen: false,
                onPlayPause: () => play++,
                onBack: () => back++,
                onForward: () => forward++,
                onMute: () => sound++,
                onFullscreen: () => fullscreen++,
                onSeekChanged: (_) {},
                onSeekEnd: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Ready to play — press Play'), findsOneWidget);
      expect(find.byTooltip('Play'), findsOneWidget);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(100, 550));
      await mouse.moveTo(const Offset(1, 1));
      await mouse.removePointer();
      await t.pump(const Duration(seconds: 10));
      expect(
        t
            .widget<IconButton>(find.byKey(const Key('video-play-pause')))
            .onPressed,
        isNotNull,
      );
      await t.tap(find.byTooltip('Play'));
      await t.tap(find.byTooltip('Back 10 seconds'));
      await t.tap(find.byTooltip('Forward 10 seconds'));
      await t.tap(find.byTooltip('More controls'));
      await t.pumpAndSettle();
      await t.tap(find.text('Mute video'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Full screen'));
      expect([play, back, forward, sound, fullscreen], [1, 1, 1, 1, 1]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'preparing video is clearly labelled and playback is disabled until ready',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: VideoGuideControlBar(
                preparing: true,
                downloaded: false,
                buffering: true,
                playing: false,
                position: Duration.zero,
                duration: Duration.zero,
                muted: false,
                fullscreen: false,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Preparing video…'), findsOneWidget);
      expect(
        t
            .widget<IconButton>(find.byKey(const Key('video-play-pause')))
            .onPressed,
        isNull,
      );
      expect(
        t.widget<Slider>(find.byKey(const Key('video-seek'))).onChanged,
        isNull,
      );
      expect(find.text('Ready to play — press Play'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'small-screen full-screen controls distinguish local buffering, paused and playing',
    (t) async {
      t.view.physicalSize = const Size(320, 240);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      Widget view({bool playing = false, bool buffering = false}) =>
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: VideoGuideControlBar(
                  preparing: false,
                  downloaded: true,
                  buffering: buffering,
                  playing: playing,
                  position: const Duration(seconds: 12),
                  duration: const Duration(seconds: 46),
                  muted: true,
                  fullscreen: true,
                  onPlayPause: () {},
                  onFullscreen: () {},
                  onMute: () {},
                  onBack: () {},
                  onForward: () {},
                  onSeekChanged: (_) {},
                  onSeekEnd: (_) {},
                ),
              ),
            ),
          );
      await t.pumpWidget(view());
      expect(find.text('Paused — press Play to continue'), findsOneWidget);
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      await t.tap(find.byTooltip('More controls'));
      await t.pumpAndSettle();
      expect(find.text('Unmute video'), findsOneWidget);
      await t.tap(find.text('Unmute video'));
      await t.pumpAndSettle();
      await t.pumpWidget(view(playing: true, buffering: true));
      expect(find.text('Reading downloaded video…'), findsOneWidget);
      await t.pumpWidget(view(playing: true));
      expect(find.text('Playing downloaded video'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final size in [const Size(320, 640), const Size(800, 360)]) {
    testWidgets(
      'compact controls reserve space outside the entire picture at $size',
      (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VideoGuidePlaybackLayout(
                video: const ColoredBox(color: Colors.blue),
                controls: VideoGuideControlBar(
                  preparing: false,
                  downloaded: true,
                  buffering: false,
                  playing: false,
                  position: Duration.zero,
                  duration: const Duration(seconds: 46),
                  muted: false,
                  fullscreen: true,
                  onPlayPause: () {},
                  onBack: () {},
                  onForward: () {},
                  onMute: () {},
                  onFullscreen: () {},
                  onSeekChanged: (_) {},
                  onSeekEnd: (_) {},
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final picture = t.getRect(find.byKey(const Key('video-picture-area')));
        final controls = t.getRect(
          find.byKey(const Key('video-controls-area')),
        );
        expect(picture.bottom, lessThanOrEqualTo(controls.top));
        expect(picture.overlaps(controls), isFalse);
        expect(controls.height, lessThanOrEqualTo(90));
        expect(picture.height, greaterThan(size.height - 91));
        expect(find.byTooltip('Play'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('captions and sound remain available in the compact More menu', (
    t,
  ) async {
    var captions = false, muteCalls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: VideoGuideControlBar(
              preparing: false,
              downloaded: true,
              buffering: false,
              playing: false,
              position: Duration.zero,
              duration: const Duration(seconds: 46),
              muted: false,
              fullscreen: false,
              captionsAvailable: true,
              captionsEnabled: false,
              onCaptions: (value) => captions = value,
              onMute: () => muteCalls++,
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('More controls'));
    await t.pumpAndSettle();
    expect(find.text('English captions'), findsOneWidget);
    expect(find.text('Mute video'), findsOneWidget);
    await t.tap(find.byType(CheckedPopupMenuItem<String>));
    await t.pumpAndSettle();
    expect(captions, isTrue);
    expect(muteCalls, 0);
    expect(t.takeException(), isNull);
  });
}
