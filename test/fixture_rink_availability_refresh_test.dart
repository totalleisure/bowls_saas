import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:bowls_saas/features/fixtures/fixture_details_page.dart';

void main() {
  String? physicalLabel;
  int availabilityReads = 0;
  final fixtureYear = DateTime.now().year + 1;
  Map<String, dynamic> fixture() => {
    'id': 'fixture',
    'club_id': 'club',
    'created_by_user_id': 'user',
    'captain_member_profile_id': 'member',
    'start_at': '${fixtureYear}-11-19T10:00:00Z',
    'end_at': '${fixtureYear}-11-19T12:00:00Z',
    'cancelled_at': null,
    'cancellation_reason': 'Cancelled test',
    'is_home': true,
    'venue_id': 'venue',
    'green_area_id': 'green',
    'section': 'mixed',
    'rinks_required': 1,
    'players_per_rink': 1,
    'team_name': 'Demonstration booking',
    'requires_rsvp': false,
    'competition_type_id': 'type',
    'competition_type': {
      'id': 'type',
      'name': 'Club Competition',
      'is_internal': true,
      'uses_rinks': true,
      'selection_mode': 'preselect',
    },
    'fixture_rinks': [],
  };
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final token =
        '${base64Url.encode(utf8.encode('{"alg":"HS256"}'))}.${base64Url.encode(utf8.encode('{"sub":"user","exp":2000000000}'))}.signature';
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        final path = r.url.path;
        final sel = r.url.queryParameters['select'] ?? '';
        dynamic data;
        if (path.endsWith('/token')) {
          data = {
            'access_token': token,
            'refresh_token': 'refresh',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': {
              'id': 'user',
              'aud': 'authenticated',
              'created_at': '2026-01-01T00:00:00Z',
              'app_metadata': {},
              'user_metadata': {},
            },
          };
        } else if (path.endsWith('/fixture_deletion_preview')) {
          data = {
            'can_delete': true,
            'can_force_delete': true,
            'captain_member_delete': true,
            'is_home': false,
            'fixture_label': 'External Fixture',
            'start_at': '2032-01-14T10:00Z',
            'end_at': '2032-01-14T12:00Z',
          };
        } else if (path.endsWith('/my_member_profile_id'))
          data = 'member';
        else if (path.endsWith('/get_green_rink_availability')) {
          availabilityReads++;
          data = List.generate(
            6,
            (i) => {
              'rink_label': '${i + 1}',
              'is_booked': physicalLabel == '${i + 1}',
              'booked_fixture_id': physicalLabel == '${i + 1}'
                  ? 'fixture'
                  : null,
              'fixture_rink_id': physicalLabel == '${i + 1}' ? 'rink' : null,
              'booked_text': 'Allocated rink booking',
              'total_rinks': 6,
              'capacity_booked_rinks': 1,
              'physically_booked_rinks': physicalLabel == null ? 0 : 1,
              'free_capacity_rinks': 5,
            },
          );
        } else if (path.endsWith('/green_areas'))
          data = [
            {'id': 'green', 'name': 'Main Green', 'venue_id': 'venue'},
          ];
        else if (path.contains('/rpc/'))
          data = {};
        else if (path.endsWith('/fixtures'))
          data = fixture();
        else if (path.endsWith('/app_superusers'))
          data = {'user_id': 'user'};
        else if (path.endsWith('/club_memberships'))
          data = sel.contains('member_profile:')
              ? []
              : {'id': 'membership', 'role': 'admin'};
        else if (path.endsWith('/member_profiles'))
          data = {
            'id': 'member',
            'first_name': 'Test',
            'last_name': 'Admin',
            'display_name': 'Test Admin',
            'sex_at_birth': 'male',
          };
        else if (path.endsWith('/fixture_rinks') && r.method == 'PATCH') {
          physicalLabel =
              (jsonDecode(r.body) as Map)['home_rink_label'] as String?;
          data = [];
        } else if (path.endsWith('/fixture_rinks'))
          data = [
            {
              'id': 'rink',
              'fixture_rink_no': 1,
              'home_rink_label': physicalLabel,
              'players_per_rink': 1,
              'marker_required': true,
            },
          ];
        else if (path.endsWith('/fixture_rink_assignments'))
          data = [];
        else if (path.endsWith('/team_selections'))
          data = null;
        else if (path.endsWith('/fixture_rsvps'))
          data = sel == 'status' ? null : [];
        else
          data = [];
        return http.Response(
          jsonEncode(data),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await Supabase.instance.client.auth.signInWithPassword(
      email: 'test@example.invalid',
      password: 'fake',
    );
  });

  testWidgets('Refresh and rink toggles keep capacity summary current', (
    t,
  ) async {
    physicalLabel = null;
    t.view.physicalSize = const Size(1300, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      const MaterialApp(home: FixtureDetailsPage(fixtureId: 'fixture')),
    );
    await t.pumpAndSettle();
    final summary = find.text(
      '1 reserved by fixtures · 0 physically allocated',
    );
    await t.scrollUntilVisible(
      summary,
      600,
      scrollable: find.byType(Scrollable).first,
    );
    expect(summary, findsOneWidget);
    // Simulate an assignment changed by another screen/session.
    physicalLabel = '1';
    final readsBefore = availabilityReads;
    await t.tap(find.byTooltip('Refresh fixture'));
    await t.pumpAndSettle();
    expect(availabilityReads, greaterThan(readsBefore));
    expect(
      find.text('1 reserved by fixtures · 1 physically allocated'),
      findsOneWidget,
    );
    expect(find.text('5 of 6 rinks free'), findsOneWidget);
    final selected = find.text('Allocated rink booking');
    await t.ensureVisible(selected);
    await t.longPress(selected);
    await t.pumpAndSettle();
    await t.tap(find.text('Unassign rink'));
    await t.pumpAndSettle();
    expect(physicalLabel, isNull);
    expect(
      find.text('1 reserved by fixtures · 0 physically allocated'),
      findsOneWidget,
    );
    expect(find.text('5 of 6 rinks free'), findsOneWidget);
    await t.tap(find.text('Free').first);
    await t.pumpAndSettle();
    expect(physicalLabel, isNotNull);
    expect(
      find.text('1 reserved by fixtures · 1 physically allocated'),
      findsOneWidget,
    );
    expect(find.text('5 of 6 rinks free'), findsOneWidget);
  });
  testWidgets('ordinary deletion hides force dialog for a superuser', (
    t,
  ) async {
    t.view.physicalSize = const Size(1300, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      const MaterialApp(home: FixtureDetailsPage(fixtureId: 'fixture')),
    );
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.delete_outline).first);
    await t.pumpAndSettle();
    expect(find.text('Delete fixture?'), findsOneWidget);
    expect(find.text('Force delete fixture?'), findsNothing);
    expect(find.text('Type DELETE FIXTURE to force delete'), findsNothing);
    await t.tap(find.text('Back'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
