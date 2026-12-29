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
  String? officialId = 'other-member';
  int fullFixtureReads = 0;
  int officialWrites = 0;
  int availabilityReads = 0;
  String fixtureMode = 'open';
  String membershipRole = 'member';
  String selectionStatus = 'draft';
  bool viewerIsVice = false;
  final fixtureYear = DateTime.now().year + 1;
  Map<String, dynamic> fixture() => {
    'id': 'fixture',
    'club_id': 'club',
    'created_by_user_id': 'other-user',
    'captain_member_profile_id': officialId,
    if (viewerIsVice) 'vice_captain_member_profile_id': 'member',
    'ts': {'status': selectionStatus},
    'captain': {
      'display_name': officialId == 'member'
          ? 'Test Member'
          : 'Previous Steward',
    },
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
    'requires_rsvp': fixtureMode != 'open',
    'competition_type_id': 'type',
    'competition_type': {
      'id': 'type',
      'name': 'Roll-up',
      'uses_stewards': true,
      'is_internal': true,
      'uses_rinks': true,
      'selection_mode': fixtureMode,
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
        } else if (path.endsWith('/fixture_steward_options')) {
          data = {
            'captain': officialId != 'member',
            'vice_captain': officialId != 'member',
            'captain_id': officialId,
            'captain_name': 'Previous Steward',
          };
        } else if (path.endsWith('/volunteer_fixture_captain')) {
          expect(
            jsonDecode(r.body)['p_expected_member_profile_id'],
            'other-member',
          );
          officialId = 'member';
          officialWrites++;
          data = {};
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
        else if (path.endsWith('/fixtures')) {
          if (sel.contains('created_by_user_id')) fullFixtureReads++;
          data = fixture();
        } else if (path.endsWith('/app_superusers'))
          data = [];
        else if (path.endsWith('/club_memberships'))
          data = sel.contains('member_profile:')
              ? []
              : sel == 'role'
                  ? [{'role': membershipRole}]
                  : {'id': 'membership', 'role': membershipRole, 'is_active': true};
        else if (path.endsWith('/member_profiles'))
          data = {
            'id': 'member',
            'first_name': 'Test',
            'last_name': 'Admin',
            'display_name': 'Test Member',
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

  tearDownAll(() => Supabase.instance.dispose());

  for (final viewer in ['captain', 'vice', 'admin', 'selector', 'ordinary']) {
    for (final published in [false, true]) {
      testWidgets('top card team shortcut: $viewer / ${published ? 'published' : 'draft'}', (t) async {
        fixtureMode = 'rsvp';
        membershipRole = ['admin', 'selector'].contains(viewer) ? viewer : 'member';
        selectionStatus = published ? 'published' : 'draft';
        officialId = viewer == 'captain' ? 'member' : 'other-member';
        viewerIsVice = viewer == 'vice';
        addTearDown(() {
          fixtureMode = 'open'; membershipRole = 'member';
          selectionStatus = 'draft'; officialId = 'other-member'; viewerIsVice = false;
        });
        t.view.physicalSize = const Size(1100, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(const MaterialApp(home: FixtureDetailsPage(fixtureId: 'fixture')));
        await t.pumpAndSettle();
        final shortcut = find.byKey(const ValueKey('fixture-header-team-action'));
        if (viewer == 'ordinary' && !published) {
          expect(shortcut, findsNothing);
        } else {
          expect(shortcut, findsOneWidget);
          expect(find.descendant(of: shortcut, matching: find.text(viewer == 'ordinary' ? 'View Team' : 'Manage Team')), findsOneWidget);
          final headerRow = find.ancestor(of: shortcut, matching: find.byType(Row)).first;
          expect(t.getTopRight(shortcut).dx, closeTo(t.getTopRight(headerRow).dx, 1));
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets(
    'volunteering updates officials and rights without a page reload or scroll reset',
    (t) async {
      t.view.physicalSize = const Size(650, 850);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(home: FixtureDetailsPage(fixtureId: 'fixture')),
      );
      await t.pumpAndSettle();
      final volunteer = find.text('Volunteer as Steward');
      await t.scrollUntilVisible(
        volunteer,
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(volunteer);
      await t.pumpAndSettle();
      final list = t.widget<ListView>(find.byType(ListView).first);
      final controller = list.controller!;
      final before = controller.offset;
      final readsBefore = fullFixtureReads;
      final rinkReadsBefore = availabilityReads;
      expect(before, greaterThan(100));
      await t.tap(volunteer);
      await t.pumpAndSettle();
      await t.tap(find.text('Volunteer'));
      await t.pumpAndSettle();
      expect(officialWrites, 1);
      expect(fullFixtureReads, readsBefore);
      expect(availabilityReads, rinkReadsBefore);
      expect(
        t.widget<ListView>(find.byType(ListView).first).controller,
        same(controller),
      );
      expect(controller.offset, closeTo(before, 1));
      expect(find.text('Volunteer as Steward'), findsNothing);
      expect(find.text('Test Member'), findsOneWidget);
      expect(find.byTooltip('Delete fixture'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
