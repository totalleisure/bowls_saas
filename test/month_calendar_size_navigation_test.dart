import 'dart:convert';

import 'package:bowls_saas/features/diary/diary_list_screen.dart';
import 'package:bowls_saas/features/diary/month_calendar.dart';
import 'package:bowls_saas/features/diary/month_calendar_size_preference.dart';
import 'package:bowls_saas/features/diary/month_overview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final token =
        '${base64Url.encode(utf8.encode('{"alg":"HS256"}'))}.'
        '${base64Url.encode(utf8.encode('{"sub":"member-a","exp":2000000000}'))}'
        '.signature';
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'anon',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/token')) {
          return http.Response(
            jsonEncode({
              'access_token': token,
              'refresh_token': 'refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'member-a',
                'aud': 'authenticated',
                'created_at': '2026-01-01T00:00:00Z',
                'app_metadata': {},
                'user_metadata': {},
              },
            }),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/member_profiles')) {
          return http.Response(
            '{"id":"profile-a"}',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json', 'content-range': '*/0'},
        );
      }),
    );
    await Supabase.instance.client.auth.signInWithPassword(
      email: 'test@example.invalid',
      password: 'test-only',
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Month size survives List, returning to Month and a fresh screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Widget screen(String clubId) => MaterialApp(
        home: MonthOverviewScreen(
          clubId: clubId,
          clubName: 'Test club',
          initialDate: DateTime(2026, 10),
        ),
      );
      double zoom() =>
          tester.widget<MonthCalendar>(find.byType(MonthCalendar)).zoom;

      await tester.pumpWidget(screen('club-a'));
      await tester.pumpAndSettle();
      expect(
        find.byType(MonthCalendar),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' | '),
      );
      expect(zoom(), 1);
      await tester.ensureVisible(find.byTooltip('Larger calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Larger calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Larger calendar'));
      await tester.pumpAndSettle();
      expect(zoom(), closeTo(1.2, .0001));

      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryListScreen), findsOneWidget);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(zoom(), closeTo(1.2, .0001));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      final stored = {for (final key in prefs.getKeys()) key: prefs.get(key)!};
      SharedPreferences.setMockInitialValues(stored);
      await tester.pumpWidget(screen('club-a'));
      await tester.pumpAndSettle();
      expect(zoom(), closeTo(1.2, .0001));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(screen('club-b'));
      await tester.pumpAndSettle();
      expect(zoom(), 1);
      expect(
        await MonthCalendarSizePreference.load('member-a', 'club-a'),
        closeTo(1.2, .0001),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
