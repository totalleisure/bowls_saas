import 'dart:convert';
import 'package:bowls_saas/features/fixtures/steward_volunteer_section.dart';
import 'package:bowls_saas/features/fixtures/fixture_official_labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

late http.Request activeRequest;
http.Response jsonResponse(String body, int status) => http.Response(
  body,
  status,
  headers: {'content-type': 'application/json'},
  request: activeRequest,
);

Future<void> settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });
  await tester.pumpAndSettle();
}

void main() {
  test('Steward terminology is confined to enabled Fixture Types', () {
    final standard = FixtureOfficialLabels.forFixture({});
    final steward = FixtureOfficialLabels.forFixture({
      'competition_type': {'uses_stewards': true, 'selection_mode': 'open'},
    });
    expect(standard.heading, 'Captain & Vice-captain');
    expect(steward.heading, 'Steward & Vice-Steward');
    expect(FixtureOfficialLabels.forFixture({
      'competition_type': {'uses_stewards': true, 'selection_mode': 'rsvp'},
    }).heading, 'Captain & Vice-captain');
    expect(FixtureOfficialLabels.forFixture({
      'participation_mode': 'open',
      'competition_type': {'uses_stewards': true, 'selection_mode': 'rsvp'},
    }).heading, 'Steward & Vice-Steward');
  });

  for (final usesStewards in [true, false]) {
  for (final role in ['captain', 'vice_captain']) {
    testWidgets(
      'confirms replacing $role (Steward labels: $usesStewards) and sends the displayed holder only',
      (tester) async {
        final writes = <Map<String, dynamic>>[];
        var reloaded = 0;
        final client = SupabaseClient(
          'https://example.invalid',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((request) async {
            activeRequest = request;
            if (request.url.path.endsWith('/fixture_steward_options')) {
              return jsonResponse(
                jsonEncode({
                  'captain': true,
                  'vice_captain': true,
                  'captain_id': 'captain-old',
                  'vice_captain_id': 'vice-old',
                  'captain_name': 'Alex Example',
                  'vice_captain_name': 'Robin Example',
                }),
                200,
              );
            }
            expect(request.url.path, endsWith('/volunteer_fixture_captain'));
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            return jsonResponse('{}', 200);
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StewardVolunteerSection(
                fixtureId: 'fixture',
                labels: FixtureOfficialLabels(usesStewards),
                client: client,
                onAssigned: () async {
                  reloaded++;
                },
              ),
            ),
          ),
        );
        await settle(tester);
        final labels = FixtureOfficialLabels(usesStewards);
        final label = role == 'captain' ? labels.captain : labels.vice;
        await tester.tap(find.text('Volunteer as $label'));
        await settle(tester);
        expect(find.text('Replace the $label?'), findsOneWidget);
        expect(
          find.textContaining(
            role == 'captain' ? 'Alex Example' : 'Robin Example',
          ),
          findsOneWidget,
        );
        expect(writes, isEmpty);
        await tester.tap(find.text('Cancel'));
        await settle(tester);
        expect(writes, isEmpty);
        await tester.tap(find.text('Volunteer as $label'));
        await settle(tester);
        await tester.tap(find.text('Volunteer'));
        await settle(tester);
        expect(writes, [
          {
            'p_fixture_id': 'fixture',
            'p_position': role,
            'p_expected_member_profile_id': role == 'captain'
                ? 'captain-old'
                : 'vice-old',
          },
        ]);
        expect(reloaded, 1);
        expect(find.text('Volunteer as $label'), findsNothing);
      },
    );
  }

  }

  testWidgets(
    'vacant position passes null incumbent and does not request a member id',
    (tester) async {
      Map<String, dynamic>? sent;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          activeRequest = request;
          if (request.url.path.endsWith('/fixture_steward_options')) {
            return jsonResponse('{"captain":true,"vice_captain":false}', 200);
          }
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return jsonResponse('{}', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StewardVolunteerSection(
              fixtureId: 'fixture',
              client: client,
              onAssigned: () async {},
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Volunteer as Steward'));
      await settle(tester);
      expect(find.text('Volunteer as Steward?'), findsOneWidget);
      await tester.tap(find.text('Volunteer'));
      await settle(tester);
      expect(sent, {
        'p_fixture_id': 'fixture',
        'p_position': 'captain',
        'p_expected_member_profile_id': null,
      });
    },
  );

  testWidgets('unavailable options do not offer self-assignment', (
    tester,
  ) async {
    final client = SupabaseClient(
      'https://example.invalid',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        activeRequest = request;
        expect(request.url.path, endsWith('/fixture_steward_options'));
        return jsonResponse('{"captain":false,"vice_captain":false}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StewardVolunteerSection(
            fixtureId: 'fixture',
            client: client,
            onAssigned: () async {},
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets(
    'stale-holder rejection rechecks without retrying or granting controls',
    (tester) async {
      var reads = 0, writes = 0, reloads = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          activeRequest = request;
          if (request.url.path.endsWith('/fixture_steward_options')) {
            reads++;
            return jsonResponse(
              jsonEncode({
                'captain': true,
                'vice_captain': false,
                'captain_id': reads == 1 ? 'old' : 'new',
                'captain_name': reads == 1 ? 'Alex Example' : 'Robin Example',
              }),
              200,
            );
          }
          writes++;
          return jsonResponse(
            '{"message":"The Steward has changed. Refresh the fixture before confirming a replacement.","code":"P0001"}',
            400,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StewardVolunteerSection(
              fixtureId: 'fixture',
              client: client,
              onAssigned: () async {
                reloads++;
              },
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Volunteer as Steward'));
      await settle(tester);
      await tester.tap(find.text('Volunteer'));
      await settle(tester);
      expect(reads, 2);
      expect(writes, 1);
      expect(reloads, 0);
      expect(find.textContaining('The Steward has changed.'), findsOneWidget);
      await tester.tap(find.text('Volunteer as Steward'));
      await settle(tester);
      expect(find.textContaining('Robin Example'), findsOneWidget);
    },
  );
}
