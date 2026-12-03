import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../lib/features/fixtures/deleted_fixture_bookings_screen.dart';

void main() {
  var restores = 0;
  var loads = 0;
  var empty = false;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/deleted_fixture_bookings')) {
          loads++;
          expect(jsonDecode(request.body)['p_club_id'], 'club');
          return http.Response(
            jsonEncode(
              empty
                  ? []
                  : [
                      {
                        'id': 'fixture',
                        'label': 'Coaching session',
                        'start_at': '2041-01-01T10:00:00Z',
                        'end_at': '2041-01-01T12:00:00Z',
                        'expires_at': '2041-01-02T12:00:00Z',
                        'is_home': true,
                        'rinks': ['R1', 'R2'],
                      },
                    ],
            ),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/restore_deleted_fixture_booking')) {
          restores++;
          expect(jsonDecode(request.body)['p_fixture_id'], 'fixture');
          return http.Response(
            jsonEncode({
              'code': 'P0001',
              'message':
                  'Cannot restore: rinks R1 are no longer available at the original time. No bookings have been changed. Create a new booking with another time or rinks.',
            }),
            400,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        throw StateError('Unexpected request: ${request.url}');
      }),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  setUp(() {
    restores = 0;
    loads = 0;
    empty = false;
  });
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DeletedFixtureBookingsScreen(clubId: 'club')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists recoverable booking and cancellation does not restore', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Coaching session'), findsOneWidget);
    expect(find.text('Home rinks: R1, R2'), findsOneWidget);
    await tester.tap(find.text('Check and restore'));
    await tester.pumpAndSettle();
    expect(find.text('Restore this booking?'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(restores, 0);
  });
  testWidgets('conflict is explained and does not navigate to fixture', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Check and restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Check and restore'));
    await tester.pumpAndSettle();
    expect(restores, 1);
    expect(find.text('Booking not restored'), findsOneWidget);
    expect(find.textContaining('Create a new booking'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('Deleted bookings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('empty recovery list explains there is nothing to restore', (
    tester,
  ) async {
    empty = true;
    await open(tester);
    expect(
      find.text('No deleted bookings are available to restore.'),
      findsOneWidget,
    );
    expect(find.text('Check and restore'), findsNothing);
  });
}
