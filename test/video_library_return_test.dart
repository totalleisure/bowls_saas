import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/help/video_guides_screen.dart';
import 'package:bowls_saas/features/help/video_guides_repository.dart';
import 'package:bowls_saas/features/help/video_downloads_stub.dart';
import 'package:bowls_saas/features/help/video_guide_detail_screen.dart';
import 'package:bowls_saas/features/help/video_playback_end.dart';

class FixedCatalogue extends VideoGuidesRepository {
  final guides = VideoGuidesRepository().parse(
    File('assets/video-guides/catalog.json').readAsStringSync(),
  );
  @override
  Future<List<VideoGuide>> load() async => guides;
}

Widget playback(BuildContext context, Stream<bool> completed) =>
    VideoPlaybackEnd(
      completed: completed,
      enabled: () => true,
      onCompleted: () async =>
          Navigator.of(context).pop(VideoPlaybackResult.completed),
      child: const Scaffold(body: Center(child: Text('Review playback'))),
    );

void main() {
  test('all member guide cards have a small embedded screenshot', () {
    final guides = FixedCatalogue().guides;
    var bytes = 0;
    for (final g in guides) {
      final image = File('assets/video-guides/thumbnails/${g.id}.jpg');
      expect(image.existsSync(), isTrue, reason: g.title);
      bytes += image.lengthSync();
    }
    expect(bytes, lessThan(1000000));
  });

  testWidgets(
    'completion returns past the detail page, restores the card after rotation and highlights its title',
    (t) async {
      t.view.physicalSize = const Size(1000, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final ended = StreamController<bool>.broadcast();
      addTearDown(ended.close);
      await t.pumpWidget(
        MaterialApp(
          home: VideoGuidesScreen(
            repository: FixedCatalogue(),
            downloads: BrowserVideoDownloads(),
            playerBuilder: (context, _, _) => playback(context, ended.stream),
          ),
        ),
      );
      await t.pumpAndSettle();
      final card = find.byKey(const ValueKey('video-guide-guide-18'));
      await t.ensureVisible(card);
      await t.pumpAndSettle();
      await t.tap(card);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('play-video')));
      await t.pumpAndSettle();
      expect(find.text('Review playback'), findsOneWidget);
      t.view.physicalSize = const Size(600, 950);
      await t.pumpAndSettle();
      ended.add(true);
      await t.pumpAndSettle();
      expect(find.byType(VideoGuideDetailScreen), findsNothing);
      expect(find.text('Video guides'), findsOneWidget);
      expect(find.text('Just watched'), findsOneWidget);
      final rect = t.getRect(card);
      expect(rect.top, greaterThan(55));
      expect(rect.bottom, lessThan(950));
      final title = t.widget<Text>(
        find.text('18. Arrange your competition match'),
      );
      expect(title.style!.fontWeight, FontWeight.w800);
      final image = t.widget<Image>(
        find.descendant(of: card, matching: find.byType(Image)),
      );
      expect(
        (image.image as AssetImage).assetName,
        'assets/video-guides/thumbnails/guide-18.jpg',
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'completion from booking shortcut opens the library at the booking video',
    (t) async {
      final ended = StreamController<bool>.broadcast();
      addTearDown(ended.close);
      await t.pumpWidget(
        MaterialApp(
          home: VideoGuidesScreen(
            guideId: bookingVideoGuideId,
            repository: FixedCatalogue(),
            downloads: BrowserVideoDownloads(),
            playerBuilder: (context, _, _) => playback(context, ended.stream),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(VideoGuideDetailScreen), findsOneWidget);
      await t.tap(find.byKey(const Key('play-video')));
      await t.pumpAndSettle();
      ended.add(true);
      await t.pumpAndSettle();
      expect(find.text('Video guides'), findsOneWidget);
      expect(find.text('Just watched'), findsOneWidget);
      expect(
        t.getRect(find.byKey(const ValueKey('video-guide-book-a-rink'))).top,
        greaterThan(50),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'opening or replacing a source does not trigger completion navigation twice',
    (t) async {
      final ended = StreamController<bool>.broadcast();
      addTearDown(ended.close);
      var ready = false, calls = 0;
      await t.pumpWidget(
        MaterialApp(
          home: VideoPlaybackEnd(
            completed: ended.stream,
            enabled: () => ready,
            onCompleted: () async {
              calls++;
            },
            child: const SizedBox(),
          ),
        ),
      );
      ended.add(true);
      await t.pump();
      expect(calls, 0);
      ready = true;
      ended.add(false);
      ended.add(true);
      ended.add(true);
      await t.pump();
      expect(calls, 1);
      await t.pumpWidget(const SizedBox());
      ended.add(true);
      await t.pump();
      expect(calls, 1);
    },
  );
}
