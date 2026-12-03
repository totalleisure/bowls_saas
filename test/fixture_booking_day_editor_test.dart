import 'dart:convert';
import 'package:bowls_saas/features/competitions/screens/fixture_booking_start_times_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  Map<String, dynamic>? saved;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.queryParameters['club_id'], 'eq.club');
        if (request.method == 'PATCH') {
          expect(request.url.queryParameters['updated_at'], 'eq.revision');
          saved = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            '[{"club_id":"club"}]',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          jsonEncode({
            'updated_at': 'revision',
            'windows': [
              {
                'from': 840,
                'until': 1200,
                'starts': [840],
                'days': [6, 7],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
  });
  tearDownAll(() async => Supabase.instance.dispose());
  testWidgets(
    'day selection validates, separates overlapping clocks and saves selected days',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(home: FixtureBookingStartTimesScreen(clubId: 'club')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sat, Sun'), findsOneWidget);
      await tester.tap(find.text('Add booking window'));
      await tester.pumpAndSettle();
      Future<void> day(String name) async {
        await tester.tap(find.widgetWithText(CheckboxListTile, name));
        await tester.pumpAndSettle();
      }

      await day('Sat');
      await day('Sun');
      await tester.tap(find.text('Use window'));
      await tester.pumpAndSettle();
      expect(find.text('Select at least one day.'), findsOneWidget);
      await day('Sat');
      expect(find.text('Select at least one day.'), findsNothing);
      await tester.tap(find.text('Add start time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use window'));
      await tester.pumpAndSettle();
      expect(
        find.text('This overlaps another booking window on a selected day.'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' | '),
      );
      await day('Sat');
      await day('Mon');
      await day('Wed');
      await tester.tap(find.text('Use window'));
      await tester.pumpAndSettle();
      expect(find.text('Mon, Wed'), findsOneWidget);
      expect(find.text('Sat, Sun'), findsOneWidget);
      await tester.tap(find.text('Save timetable'));
      await tester.pumpAndSettle();
      final windows = saved!['windows'] as List;
      expect(windows, hasLength(2));
      expect((windows[0] as Map)['days'], [6, 7]);
      expect((windows[1] as Map)['days'], [1, 3]);
      expect((windows[1] as Map)['starts'], [840]);
    },
  );
}
