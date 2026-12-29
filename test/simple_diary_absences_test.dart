import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:bowls_saas/features/diary/absences/diary_away.dart';
import 'package:bowls_saas/features/diary/month_calendar.dart';
import 'package:bowls_saas/features/fixtures/fixture_availability_service.dart';

void main() {
  final writes = <Map<String, dynamic>>[];
  var periods = <Map<String, dynamic>>[];
  var enabled = true;
  late SupabaseClient api;
  final away = {
    'id': 'away',
    'from_date': '2027-01-05',
    'to_date': '2027-01-05',
    'revision': 1,
  };
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final decoded = request.body.isEmpty ? null : jsonDecode(request.body);
        final args = Map<String, dynamic>.from((decoded as Map?) ?? const {});
        dynamic result;
        switch (request.url.pathSegments.last) {
          case 'get_my_diary_absences':
            result = {'enabled': enabled, 'periods': periods};
          case 'save_my_diary_absence':
            writes.add(args);
            periods = args['p_remove'] == true
                ? []
                : [
                    {
                      'id': 'away',
                      'from_date': args['p_from'],
                      'to_date': args['p_to'],
                      'revision': 1,
                    },
                  ];
            result = {'saved': true, 'id': 'away', 'selected_fixtures': 0};
          case 'fixture_diary_absences':
            result = [
              {
                'member_id': 'player',
                'name': 'Pat Player',
                'token': 'current',
                'included': false,
                'dates': [away],
              },
            ];
          case 'include_diary_absent_player':
            writes.add(args);
            result = null;
          case 'check_my_diary_booking':
            if (args['p_allow'] == true) writes.add(args);
            result = {
              'dates': [away],
              'token': 'current',
            };
          case 'set_my_fixture_availability':
            result = {
              'saved': false,
              'away': true,
              'dates': [away],
            };
          default:
            throw StateError(request.url.toString());
        }
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    api = Supabase.instance.client;
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    writes.clear();
    periods = [];
    enabled = true;
  });
  testWidgets(
    'Choose away dates and Save: one write, no notes, season or reason forms',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: DiaryAwayPage(
            client: api,
            initialDate: DateTime(2027, 1, 5),
            addOnOpen: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await t.tap(find.text('Save dates'));
      await t.pumpAndSettle();
      expect(writes.length, 1);
      expect(writes.single['p_from'], '2027-01-05');
      expect(writes.single['p_to'], '2027-01-05');
      expect(writes.single.containsKey('p_member'), isFalse);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('5 Jan 2027 – 5 Jan 2027'), findsOneWidget);
    },
  );
  testWidgets(
    'Remove dates is explicit and does not silently restore availability',
    (t) async {
      periods = [away];
      await t.pumpWidget(MaterialApp(home: DiaryAwayPage(client: api)));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(writes, isEmpty);
      expect(
        find.textContaining('will not be restored automatically'),
        findsOneWidget,
      );
      await t.tap(find.text('Remove dates'));
      await t.pumpAndSettle();
      expect(writes.single['p_remove'], isTrue);
      expect(find.text('No away dates recorded.'), findsOneWidget);
    },
  );
  testWidgets(
    'Captain gets Yes/No; No changes nothing and Yes needs no reason',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    confirmAwayPlayers(ctx, api, 'fixture', ['player']),
                child: const Text('Select'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Select'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Are you sure you want to include them?'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      await t.tap(find.text('No'));
      await t.pumpAndSettle();
      expect(writes, isEmpty);
      await t.tap(find.text('Select'));
      await t.pumpAndSettle();
      await t.tap(find.text('Yes'));
      await t.pumpAndSettle();
      expect(writes.single, {
        'p_fixture': 'fixture',
        'p_member': 'player',
        'p_token': 'current',
      });
    },
  );
  testWidgets('Fixture creation can be cancelled or explicitly overridden', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => confirmAwayBooking(
                ctx,
                api,
                DateTime.utc(2027, 1, 5, 10),
                DateTime.utc(2027, 1, 5, 12),
              ),
              child: const Text('Create'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
    await t.tap(find.text('No'));
    await t.pumpAndSettle();
    expect(writes, isEmpty);
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Please check your absence dates'),
      findsOneWidget,
    );
    await t.tap(find.text('Create anyway'));
    await t.pumpAndSettle();
    expect(writes.single['p_allow'], isTrue);
    expect(writes.single['p_token'], 'current');
  });
  testWidgets('Member sign-up is blocked without any override button', (
    t,
  ) async {
    Map<String, String>? saved;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                saved = await saveFixtureAvailability(
                  ctx,
                  fixtureId: 'fixture',
                  status: 'yes',
                  client: api,
                );
              },
              child: const Text('Available'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Available'));
    await t.pumpAndSettle();
    expect(find.textContaining('You cannot sign up'), findsOneWidget);
    expect(find.text('Create anyway'), findsNothing);
    expect(find.text('Yes'), findsNothing);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(saved, isNull);
    expect(writes, isEmpty);
  });
  testWidgets(
    'Accept selection explains the absence without a database error',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showAwaySignupBlocked(ctx, acceptingSelection: true),
                child: const Text('Accept selection'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Accept selection'));
      await t.pumpAndSettle();
      expect(find.text('You’re away on this date'), findsOneWidget);
      expect(
        find.textContaining('You cannot accept this selection'),
        findsOneWidget,
      );
      expect(find.text('Check away dates'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.text('Create anyway'), findsNothing);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
    },
  );
  testWidgets(
    'Own away days are visible on the calendar without adding fixtures',
    (t) async {
      periods = [away];
      t.view.physicalSize = const Size(1200, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MonthCalendar(
              month: DateTime(2027, 1),
              selectedDate: DateTime(2027, 1, 5),
              items: const [],
              onDayTap: (_) {},
              zoom: 1,
              onZoomChanged: (_) {},
              showOwnAwayDates: true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Away'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Captain Managed accounts have no date-entry control', (t) async {
    enabled = false;
    await t.pumpWidget(MaterialApp(home: DiaryAwayPage(client: api)));
    await t.pumpAndSettle();
    expect(find.text('Add away dates'), findsNothing);
    expect(writes, isEmpty);
  });
  test('Both dates inclusive; other dates remain free', () {
    expect(awayOnDate([away], DateTime(2027, 1, 5)), isTrue);
    expect(awayOnDate([away], DateTime(2027, 1, 6)), isFalse);
  });
}
