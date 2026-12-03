import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bowls_saas/services/backgrounds/app_background_service.dart';
import 'package:bowls_saas/services/backgrounds/background_cache_memory.dart';

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFUlEQVR4nGP8//P9fwYGBgYmEAHCADyoA+qy0GftAAAAAElFTkSuQmCC',
);
Map<String, dynamic> row(
  String id, {
  int? brand,
  String purpose = 'both',
  int priority = 0,
  bool seasonal = false,
  String? start,
  String? end,
}) => {
  'id': id,
  'name': id,
  'branding_set_no': brand,
  'purpose': purpose,
  'priority': priority,
  'is_seasonal': seasonal,
  'enabled': true,
  'starts_on': start,
  'ends_on': end,
  'phone_path': '${id}_phone.png',
  'tablet_path': '${id}_tablet.png',
  'pc_path': '${id}_pc.png',
  'revision': 1,
  'updated_at': '2026-12-01T00:00:00Z',
};
void liveAsyncTest(String name, Future<void> Function() body) {
  testWidgets(name, (tester) async {
    await tester.runAsync(body);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  liveAsyncTest(
    'Seasonal window is inclusive and standard sets respect club branding and purpose',
    () async {
      var now = DateTime(2026, 12, 1);
      final svc = AppBackgroundService(
        clock: () => now,
        client: MockClient(
          (_) async => http.Response.bytes(
            png,
            200,
            headers: {'content-type': 'image/png'},
          ),
        ),
        cache: DeviceBackgroundCache('test'),
      );
      addTearDown(svc.dispose);
      await svc.start(
        projectUrl: 'https://staging.invalid',
        poll: false,
        fetchConfiguration: () async => [
          row('tl_auth', brand: 0, purpose: 'auth'),
          row('lew_auth', brand: 2, purpose: 'auth'),
          row('tl_blank', brand: 0, purpose: 'blank'),
          row('lew_blank', brand: 2, purpose: 'blank'),
          row(
            'christmas',
            priority: 100,
            seasonal: true,
            start: '2026-12-01',
            end: '2026-12-31',
          ),
        ],
      );
      expect(svc.choose(0, 'auth')!.id, 'tl_auth');
      expect(svc.choose(2, 'auth')!.id, 'lew_auth');
      expect(svc.choose(2, 'blank')!.id, 'christmas');
      now = DateTime(2026, 12, 31, 23, 59);
      expect(svc.choose(0, 'blank')!.id, 'christmas');
      expect(svc.choose(2, 'auth')!.id, 'lew_auth');
      now = DateTime(2027, 1, 1);
      expect(svc.choose(0, 'blank')!.id, 'tl_blank');
      expect(svc.choose(2, 'blank')!.id, 'lew_blank');
      expect(svc.choose(0, 'auth')!.id, 'tl_auth');
      expect(svc.choose(99, 'blank'), isNull);
    },
  );
  liveAsyncTest('Seasonal-only configuration leaves original sign-in assets available', () async {
    final svc=AppBackgroundService(clock:()=>DateTime(2026,12,3),cache:DeviceBackgroundCache('test'));
    addTearDown(svc.dispose);
    await svc.start(projectUrl:'https://staging.invalid',poll:false,fetchConfiguration:()async=>[
      row('christmas_both',seasonal:true,priority:100),
      row('christmas_auth',seasonal:true,purpose:'auth',priority:200),
    ]);
    for(final branding in [0,2]) {
      expect(svc.choose(branding,'auth'),isNull);
      expect(svc.choose(branding,'blank')!.id,'christmas_both');
      for(final item in [(const Size(390,844),'phone'),(const Size(800,1100),'tablet'),(const Size(1100,800),'desktop'),(const Size(844,390),'desktop')]) {
        expect(builtinBackgroundForSize(item.$1,branding:branding,auth:true),'assets/images/auth_bg_${item.$2}_$branding.png');
      }
    }
  });
  liveAsyncTest(
    'Only requested device downloads; cache reused offline across service restart',
    () async {
      var downloads = 0;
      final cache = DeviceBackgroundCache('test');
      final config = [row('standard', brand: 0)];
      final client = MockClient((r) async {
        downloads++;
        expect(r.url.path, endsWith('standard_phone.png'));
        return http.Response.bytes(
          png,
          200,
          headers: {'content-type': 'image/png'},
        );
      });
      final svc = AppBackgroundService(client: client, cache: cache);
      await svc.start(
        projectUrl: 'https://staging.invalid',
        poll: false,
        fetchConfiguration: () async => config,
      );
      final d = svc.choose(0, 'blank')!;
      await Future.wait([
        svc.ensureImage(d, 'phone'),
        svc.ensureImage(d, 'phone'),
      ]);
      expect(downloads, 1);
      expect(svc.bytesFor(d, 'phone'), isNotNull, reason: svc.lastError);
      expect(svc.bytesFor(d, 'tablet'), isNull);
      expect(svc.availableBytesFor(d, 'tablet'), same(svc.bytesFor(d, 'phone')),
          reason: 'Resizing must retain the current artwork during download');
      expect(svc.availableBytesFor(AppBackgroundDefinition({...d.data, 'revision': 2}), 'tablet'), isNull,
          reason: 'Do not retain artwork from a superseded revision');
      expect(svc.availableBytesFor(AppBackgroundDefinition(row('different')), 'tablet'), isNull,
          reason: 'Do not borrow artwork from another theme');
      svc.dispose();
      final offline = AppBackgroundService(
        client: MockClient((_) async => throw Exception('offline')),
        cache: cache,
      );
      addTearDown(offline.dispose);
      await offline.start(
        projectUrl: 'https://staging.invalid',
        poll: false,
        fetchConfiguration: () async => throw Exception('offline'),
      );
      final saved = offline.choose(0, 'blank')!;
      await offline.ensureImage(saved, 'phone');
      expect(offline.bytesFor(saved, 'phone'), isNotNull);
    },
  );
  liveAsyncTest(
    'Changing revision downloads new artwork; disabling clears cached configuration',
    () async {
      var downloads = 0;
      var config = [row('standard', brand: 0)];
      final svc = AppBackgroundService(
        client: MockClient((r) async {
          downloads++;
          return http.Response.bytes(
            png,
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
        cache: DeviceBackgroundCache('test'),
      );
      addTearDown(svc.dispose);
      await svc.start(
        projectUrl: 'https://staging.invalid',
        poll: false,
        fetchConfiguration: () async => config,
      );
      var d = svc.choose(0, 'blank')!;
      await svc.ensureImage(d, 'pc');
      final first = svc.url(d, 'pc');
      config = [
        {...config.single, 'revision': 2},
      ];
      await svc.refresh();
      d = svc.choose(0, 'blank')!;
      expect(svc.url(d, 'pc'), isNot(first));
      await svc.ensureImage(d, 'pc');
      expect(downloads, 2);
      config = [];
      await svc.refresh();
      expect(svc.choose(0, 'blank'), isNull);
    },
  );
  liveAsyncTest(
    'Invalid artwork is rejected and retries are throttled; bad remote paths ignored',
    () async {
      var downloads = 0;
      final svc = AppBackgroundService(
        client: MockClient((_) async {
          downloads++;
          return http.Response(
            'not a picture',
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
        cache: DeviceBackgroundCache('test'),
      );
      addTearDown(svc.dispose);
      await svc.start(
        projectUrl: 'https://staging.invalid',
        poll: false,
        fetchConfiguration: () async => [
          row('standard'),
          {...row('unsafe'), 'phone_path': '../secret.png'},
        ],
      );
      expect(svc.definitions.length, 1);
      final d = svc.choose(0, 'blank')!;
      await svc.ensureImage(d, 'pc');
      await svc.ensureImage(d, 'pc');
      expect(downloads, 1);
      expect(svc.bytesFor(d, 'pc'), isNull);
    },
  );
  liveAsyncTest(
    'Offline refresh still expires seasonal artwork and notifies the screen',
    () async {
      var now = DateTime(2026, 12, 31);
      var offline = false;
      var notices = 0;
      final svc = AppBackgroundService(
        clock: () => now,
        cache: DeviceBackgroundCache('test'),
      );
      addTearDown(svc.dispose);
      await svc.start(
        projectUrl: 'https://staging.invalid',
        poll: false,
        fetchConfiguration: () async {
          if (offline) throw Exception('offline');
          return [row('christmas', seasonal: true, end: '2026-12-31')];
        },
      );
      svc.addListener(() => notices++);
      now = DateTime(2027, 1, 1);
      offline = true;
      await svc.refresh();
      expect(svc.choose(0, 'blank'), isNull);
      expect(notices, greaterThan(0));
    },
  );
  test('Phone tablet and PC use distinct device images', () {
    expect(AppBackgroundService.deviceFor(const Size(390, 844)), 'phone');
    expect(AppBackgroundService.deviceFor(const Size(768, 1024)), 'tablet');
    expect(AppBackgroundService.deviceFor(const Size(1440, 900)), 'pc');
    expect(AppBackgroundService.deviceFor(const Size(844, 390)), 'pc');
    expect(AppBackgroundService.deviceFor(const Size(1024, 768)), 'pc');
    expect(AppBackgroundService.deviceFor(const Size(420, 900)), 'phone');
    expect(AppBackgroundService.deviceFor(const Size(700, 1000)), 'tablet');
    expect(builtinBackgroundForSize(const Size(844,390),branding:2), 'assets/images/blank_bg_desktop_2.png');
  });
  liveAsyncTest('Editor save wins over an in-flight stale refresh and persists offline', () async {
    final stale = Completer<List<Map<String, dynamic>>>();
    var calls = 0;
    final standard = row('standard');
    final christmas = row('christmas', priority: 100);
    final svc = AppBackgroundService(cache: DeviceBackgroundCache('test'));
    addTearDown(svc.dispose);
    await svc.start(projectUrl: 'https://save.invalid', poll: false,
      fetchConfiguration: () async => calls++ == 0 ? [standard, christmas] : stale.future);
    final refreshing = svc.refresh();
    await svc.applySavedDefinition({...christmas, 'enabled': false});
    expect(svc.choose(0, 'blank')!.id, 'standard');
    stale.complete([standard, christmas]);
    await refreshing;
    expect(svc.choose(0, 'blank')!.id, 'standard');
    final offline = AppBackgroundService(cache: DeviceBackgroundCache('test'));
    addTearDown(offline.dispose);
    await offline.start(projectUrl: 'https://save.invalid', poll: false,
      fetchConfiguration: () async => throw Exception('offline'));
    expect(offline.choose(0, 'blank')!.id, 'standard');
    await svc.applySavedDefinition({...christmas, 'revision': 2});
    expect(svc.choose(0, 'blank')!.data['revision'], 2);
  });
}
