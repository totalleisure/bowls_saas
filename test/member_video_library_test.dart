import 'package:bowls_saas/features/help/video_guides_screen.dart';
import 'dart:async';
import 'package:bowls_saas/secrets.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:bowls_saas/features/help/video_downloads_io.dart';
import 'package:bowls_saas/features/help/video_downloads_base.dart';
import 'package:bowls_saas/features/help/video_guides_repository.dart';
import 'package:bowls_saas/features/help/video_guide_detail_screen.dart';

VideoGuideFormat format({
  String name = 'landscape',
  String host = 'staging.example',
  bool captions = true,
}) => VideoGuideFormat(
  name: name,
  video: Uri.parse('https://$host/video-$name.mp4'),
  poster: Uri.parse('https://$host/poster.jpg'),
  seconds: 27,
  bytes: 4,
  captions: captions ? Uri.parse('https://$host/captions.vtt') : null,
);

class StreamingClient extends http.BaseClient {
  StreamingClient(this.handler);
  final Future<http.StreamedResponse> Function(http.BaseRequest) handler;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) => handler(r);
}

class ReadyDownloads extends VideoDownloads {
  ReadyDownloads(this.format);
  final VideoGuideFormat format;
  bool ready = true;
  @override
  bool get supported => true;
  @override
  String? get activeKey => null;
  @override
  double get progress => 0;
  @override
  int get totalBytes => ready ? 4 : 0;
  @override
  int get savedCount => ready ? 1 : 0;
  @override
  String? get error => null;
  @override
  SavedVideo? saved(VideoGuideFormat f) => ready && f.key == format.key
      ? SavedVideo(Uri.file('/saved.mp4'), null, 4)
      : null;
  @override
  Future<void> refresh(Iterable<VideoGuideFormat> f) async {}
  @override
  Future<void> download(VideoGuideFormat f) async {}
  @override
  void cancel() {}
  @override
  Future<void> remove(VideoGuideFormat f) async {
    ready = false;
    notifyListeners();
  }
}

class CatalogueRepository extends VideoGuidesRepository {
  CatalogueRepository(this.guides);
  final List<VideoGuide> guides;
  @override
  Future<List<VideoGuide>> load() async => guides;
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tlb-video-test-');
  });
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });
  http.Client good() => MockClient(
    (request) async => request.url.path.endsWith('.vtt')
        ? http.Response('WEBVTT\n\n00:00.000 --> 00:01.000\nHello', 200)
        : http.Response.bytes([0, 1, 2, 3], 200),
  );

  test(
    'complete download persists with captions, reloads without network, removes one format only',
    () async {
      final landscape = format();
      final portrait = format(name: 'portrait');
      final store = NativeVideoDownloads(directory: root, clientFactory: good);
      await store.download(landscape);
      await store.download(portrait);
      expect(store.savedCount, 2);
      expect(store.totalBytes, 8);
      expect(store.error, isNull);
      expect(await File.fromUri(store.saved(landscape)!.video).readAsBytes(), [
        0,
        1,
        2,
        3,
      ]);
      expect(
        await File.fromUri(store.saved(landscape)!.captions!).readAsString(),
        contains('Hello'),
      );
      final restarted = NativeVideoDownloads(
        directory: root,
        clientFactory: () => throw StateError('No network is allowed'),
      );
      await restarted.refresh([landscape, portrait]);
      expect(restarted.savedCount, 2);
      expect(restarted.saved(landscape)!.video.scheme, 'file');
      await restarted.remove(landscape);
      expect(restarted.saved(landscape), isNull);
      expect(
        await File.fromUri(restarted.saved(portrait)!.video).exists(),
        isTrue,
      );
      await restarted.refresh([format(host: 'production.example')]);
      expect(restarted.saved(format(host: 'production.example')), isNull);
    },
  );

  test(
    'truncated video, missing captions and invalid captions never become available offline',
    () async {
      for (final mode in ['truncated', 'caption failure', 'invalid captions']) {
        final store = NativeVideoDownloads(
          directory: root,
          clientFactory: () => StreamingClient((r) async {
            if (r.url.path.endsWith('.vtt')) {
              return http.StreamedResponse(
                Stream.value(utf8.encode('not captions')),
                mode == 'caption failure' ? 503 : 200,
              );
            }
            return http.StreamedResponse(
              Stream.value(mode == 'truncated' ? [0, 1] : [0, 1, 2, 3]),
              200,
              contentLength: 4,
            );
          }),
        );
        await store.download(format());
        expect(store.saved(format()), isNull, reason: mode);
        expect(store.activeKey, isNull);
        expect(store.error, isNotNull);
        expect(
          await root.list(recursive: true).where((f) => f is File).isEmpty,
          isTrue,
        );
      }
    },
  );

  test(
    'cancel and overlapping requests leave no completed or partial video',
    () async {
      final stream = StreamController<List<int>>();
      final started = Completer<void>();
      final store = NativeVideoDownloads(
        directory: root,
        clientFactory: () => StreamingClient((r) async {
          started.complete();
          return http.StreamedResponse(stream.stream, 200, contentLength: 4);
        }),
      );
      final pending = store.download(format());
      await started.future;
      await expectLater(
        store.download(format(name: 'portrait')),
        throwsStateError,
      );
      store.cancel();
      stream.add([0, 1]);
      await stream.close();
      await pending;
      expect(store.savedCount, 0);
      expect(store.error, isNull);
      expect(store.activeKey, isNull);
      expect(
        await root.list(recursive: true).where((f) => f is File).isEmpty,
        isTrue,
      );
      // A subsequent attempt can use the same location safely.
      final retry = NativeVideoDownloads(directory: root, clientFactory: good);
      await retry.download(format());
      expect(retry.savedCount, 1);
    },
  );

  test(
    'damaged or missing saved media is not offered as an offline copy',
    () async {
      final store = NativeVideoDownloads(directory: root, clientFactory: good);
      await store.download(format());
      await File.fromUri(store.saved(format())!.video).writeAsBytes([1]);
      await store.refresh([format()]);
      expect(store.saved(format()), isNull);
      await store.download(format());
      await File.fromUri(store.saved(format())!.captions!).delete();
      await store.refresh([format()]);
      expect(store.saved(format()), isNull);
    },
  );

  test(
    'bundled catalogue has all approved formats and preserves booking link',
    () async {
      final guides = VideoGuidesRepository().parse(
        await File('assets/video-guides/catalog.json').readAsString(),
      );
      expect(guides.length, 22);
      expect(guides.expand((g) => g.availableFormats).length, 39);
      expect(
        guides.where((g) => g.id == bookingVideoGuideId).single.title,
        'Find and book a rink',
      );
      expect(
        guides.any((g) => g.title.toLowerCase().contains('setting up a club')),
        isFalse,
      );
      for (final f in guides.expand((g) => g.availableFormats)) {
        expect(f.video.host, Uri.parse(Secrets.supabaseUrl).host);
        expect(f.bytes, lessThan(50000000));
      }
    },
  );

  test(
    'automatic orientation uses the correct version, single-format and downloaded fallback',
    () {
      final landscape = format();
      final portrait = format(name: 'portrait');
      final guide = VideoGuide(
        id: 'both',
        title: 'Guide',
        description: '',
        durationSeconds: 27,
        video: landscape.video,
        captions: landscape.captions!,
        poster: landscape.poster,
        formats: [landscape, portrait],
      );
      expect(guide.formatForOrientation(portrait: true), same(portrait));
      expect(guide.formatForOrientation(portrait: false), same(landscape));
      expect(
        guide.playbackFormatForOrientation(
          portrait: true,
          isDownloaded: (_) => false,
        ),
        same(portrait),
      );
      expect(
        guide.playbackFormatForOrientation(
          portrait: false,
          isDownloaded: (f) => f == portrait,
        ),
        same(portrait),
      );
      expect(
        guide.playbackFormatForOrientation(
          portrait: false,
          isDownloaded: (_) => true,
        ),
        same(landscape),
      );
      final single = VideoGuide(
        id: 'one',
        title: 'Guide',
        description: '',
        durationSeconds: 27,
        video: landscape.video,
        captions: landscape.captions!,
        poster: landscape.poster,
        formats: [landscape],
      );
      expect(single.formatForOrientation(portrait: true), same(landscape));
    },
  );

  testWidgets(
    'full library search, topic and downloaded filter stay inside the App',
    (t) async {
      t.view.physicalSize = const Size(1200, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final f = format(name: 'portrait');
      final guide = VideoGuide(
        id: 'team',
        title: 'Check your team',
        description: 'See your position',
        category: 'Team matches',
        durationSeconds: 27,
        video: f.video,
        captions: f.captions!,
        poster: f.poster,
        formats: [f],
      );
      final other = VideoGuide(
        id: 'diary',
        title: 'Use the Diary',
        description: 'Browse dates',
        category: 'Diary',
        durationSeconds: 27,
        video: format().video,
        captions: f.captions!,
        poster: f.poster,
      );
      final store = ReadyDownloads(f);
      await t.pumpWidget(
        MaterialApp(
          home: VideoGuidesScreen(
            repository: CatalogueRepository([guide, other]),
            downloads: store,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'team');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-guide-diary')), findsNothing);
      expect(find.byKey(const ValueKey('video-guide-team')), findsOneWidget);
      await t.enterText(find.byType(TextField), '');
      await t.pumpAndSettle();
      await t.tap(find.text('Downloaded only'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('video-guide-diary')), findsNothing);
      await t.ensureVisible(find.byKey(const ValueKey('video-guide-team')));
      await t.tap(find.byKey(const ValueKey('video-guide-team')));
      await t.pumpAndSettle();
      expect(find.byType(VideoGuideDetailScreen), findsOneWidget);
      expect(find.text('Play downloaded video'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Downloaded only'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'video page follows device rotation and keeps an offline copy available',
    (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final f = format(name: 'portrait');
      final store = ReadyDownloads(f);
      final guide = VideoGuide(
        id: 'test',
        title: 'Check your team',
        description: 'See your position',
        durationSeconds: 27,
        video: f.video,
        captions: f.captions!,
        poster: f.poster,
        formats: [format(), f],
      );
      await t.pumpWidget(
        MaterialApp(
          home: VideoGuideDetailScreen(guide: guide, downloads: store),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Play downloaded video'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Portrait · 0.0 MB'), findsOneWidget);
      t.view.physicalSize = const Size(800, 360);
      await t.pumpAndSettle();
      expect(find.text('Landscape · 0.0 MB'), findsOneWidget);
      expect(find.text('Play downloaded video'), findsOneWidget);
      expect(
        find.textContaining('Your downloaded portrait copy'),
        findsOneWidget,
      );
      // A portrait tablet must use portrait too, even when wider than 600px.
      t.view.physicalSize = const Size(800, 1200);
      await t.pumpAndSettle();
      expect(find.text('Portrait · 0.0 MB'), findsOneWidget);
      await t.ensureVisible(find.text('Remove download'));
      await t.tap(find.text('Remove download'));
      await t.pumpAndSettle();
      expect(find.text('Remove downloaded video?'), findsOneWidget);
      await t.tap(find.text('Keep video'));
      await t.pumpAndSettle();
      expect(store.saved(f), isNotNull);
      expect(t.takeException(), isNull);
    },
  );
}
