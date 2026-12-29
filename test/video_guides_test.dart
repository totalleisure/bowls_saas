import 'package:bowls_saas/features/help/video_downloads_stub.dart';
import 'dart:convert';
import 'package:bowls_saas/features/help/video_guides_repository.dart';
import 'package:bowls_saas/features/help/video_guides_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final base = Uri.parse(
  'https://staging.example/storage/v1/object/public/video-guides/',
);
Map<String, dynamic> catalogue({String video = 'booking/final.mp4'}) => {
  'version': 1,
  'guides': [
    {
      'id': bookingVideoGuideId,
      'title': 'Find and book a rink',
      'description': 'Book a rink with an opponent and request a marker.',
      'duration_seconds': 441,
      'video_path': video,
      'caption_path': 'booking/final.vtt',
      'poster_path': 'booking/final.jpg',
    },
  ],
};

void main() {
  test('catalogue resolves all media in the current environment', () async {
    final repository = VideoGuidesRepository(
      baseUri: base,
      client: MockClient((request) async {
        expect(request.url, base.resolve('catalog.json'));
        return http.Response(jsonEncode(catalogue()), 200);
      }),
    );
    final guide = (await repository.load()).single;
    expect(guide.durationLabel, '7:21');
    expect(guide.video, base.resolve('booking/final.mp4'));
    expect(guide.captions.host, 'staging.example');
    expect(guide.poster.host, 'staging.example');
  });

  for (final path in [
    'https://another.example/video.mp4',
    '../other.mp4',
    '%2e%2e/other.mp4',
    '//another.example/video.mp4',
    'booking/video.mp4?token=bad',
  ]) {
    test('catalogue rejects media outside the guide bucket: $path', () async {
      final repository = VideoGuidesRepository(
        baseUri: base,
        client: MockClient(
          (_) async => http.Response(jsonEncode(catalogue(video: path)), 200),
        ),
      );
      await expectLater(repository.load(), throwsFormatException);
    });
  }

  testWidgets('members can retry a failed catalogue without technical errors', (
    tester,
  ) async {
    var attempts = 0;
    final repository = VideoGuidesRepository(
      baseUri: base,
      client: MockClient((_) async {
        attempts++;
        return attempts == 1
            ? http.Response('unavailable', 503)
            : http.Response(jsonEncode(catalogue()), 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VideoGuidesScreen(
          repository: repository,
          downloads: BrowserVideoDownloads(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Find and book a rink'), findsOneWidget);
    expect(find.text('7:21 · British narration'), findsOneWidget);
    expect(find.text('English captions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'guide list fits a phone and reports unavailable requested guides',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = VideoGuidesRepository(
        baseUri: base,
        client: MockClient(
          (_) async => http.Response(jsonEncode(catalogue()), 200),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: VideoGuidesScreen(
            guideId: 'retired',
            repository: repository,
            downloads: BrowserVideoDownloads(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('not currently available'), findsOneWidget);
      expect(find.text('Search videos'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('video-guide-book-a-rink')),
        180,
        scrollable: find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.byKey(const ValueKey('video-guide-book-a-rink')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
