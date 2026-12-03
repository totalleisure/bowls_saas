import 'dart:convert';
import 'package:bowls_saas/features/competitions/fixture_type_change_guidance.dart';
import 'package:bowls_saas/features/competitions/screens/competition_type_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final coaching = <String, dynamic>{
    'id': 'type',
    'club_id': 'club',
    'name': 'Coaching',
    'is_internal': true,
    'uses_rinks': true,
    'bookable_by_members': false,
    'team_selection_enabled': true,
    'selection_mode': 'preselect',
    'section': 'open',
    'dress_code': 'open',
    'default_rinks_required': 1,
    'default_players_per_rink': 1,
    'default_format': 'singles',
    'default_duration_minutes': 120,
  };
  var updates = 0;
  var inserts = 0;
  var usage = 28;
  var countFails = false;
  Map<String, dynamic>? inserted;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/fixtures')) {
          expect(request.url.queryParameters['club_id'], 'eq.club');
          expect(request.url.queryParameters['competition_type_id'], 'eq.type');
          if (countFails)
            return http.Response(
              '{"message":"Unavailable"}',
              503,
              request: request,
            );
          return http.Response(
            '',
            200,
            headers: {'content-range': '*/$usage'},
            request: request,
          );
        }
        if (request.method == 'PATCH') {
          updates++;
          expect(request.url.queryParameters['club_id'], 'eq.club');
          return http.Response('', 204, request: request);
        }
        if (request.method == 'POST') {
          inserts++;
          inserted = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('', 201, request: request);
        }
        return http.Response(
          jsonEncode(coaching),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
  });
  tearDownAll(() async => Supabase.instance.dispose());
  setUp(() {
    updates = 0;
    inserts = 0;
    usage = 28;
    countFails = false;
    inserted = null;
  });

  test('workflow changes distinguish fundamental settings from defaults', () {
    expect(
      fixtureTypeWorkflowChanges(coaching, {
        ...coaching,
        'name': 'Lessons',
        'default_duration_minutes': 90,
      }),
      isEmpty,
    );
    expect(
      fixtureTypeWorkflowChanges(coaching, {
        ...coaching,
        'selection_mode': 'open',
      }).single,
      contains('Pre-Select → Open Session'),
    );
    expect(
      fixtureTypeWorkflowChanges(coaching, {
        ...coaching,
        'is_internal': false,
        'uses_rinks': false,
      }),
      hasLength(2),
    );
    expect(
      fixtureTypeWorkflowChanges(coaching, {
        ...coaching,
        'team_selection_enabled': false,
      }).single,
      contains('No member participation'),
    );
  });

  Future<void> openAndChange(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: CompetitionTypeEditScreen(
          clubId: 'club',
          competitionTypeId: 'type',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dropdown = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Pre-Select',
    );
    await tester.scrollUntilVisible(
      find.text('Participation mode'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Session').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('used type warns before writing and return leaves it untouched', (
    tester,
  ) async {
    await openAndChange(tester);
    expect(find.text('Create a new Fixture Type instead'), findsOneWidget);
    expect(find.textContaining('28 existing fixtures'), findsOneWidget);
    expect(updates, 0);
    await tester.tap(find.text('Return to editing'));
    await tester.pumpAndSettle();
    expect(updates, 0);
  });
  testWidgets('new type copies draft without updating original', (
    tester,
  ) async {
    await openAndChange(tester);
    await tester.tap(find.text('Create a new Fixture Type'));
    await tester.pumpAndSettle();
    expect(find.text('Add New Fixture Type'), findsOneWidget);
    expect(find.text('Coaching — new type'), findsNWidgets(2));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(updates, 0);
    expect(inserts, 1);
    expect(inserted!['club_id'], 'club');
    expect(inserted!['selection_mode'], 'open');
    expect(inserted!['id'], isNull);
  });
  testWidgets('exception requires a separate confirmation', (tester) async {
    await openAndChange(tester);
    await tester.tap(find.text('Review exceptional change…'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(updates, 0);
    expect(find.text('Change the existing type deliberately?'), findsOneWidget);
    await tester.tap(find.text('Keep existing type unchanged'));
    await tester.pumpAndSettle();
    expect(updates, 0);
  });
  testWidgets('failed usage check cannot save an unreviewed change', (
    tester,
  ) async {
    countFails = true;
    await openAndChange(tester);
    expect(updates, 0);
    expect(find.text('Unable to save Fixture Type'), findsOneWidget);
  });
  testWidgets('no visible fixtures still requires deliberate review', (
    tester,
  ) async {
    usage = 0;
    await openAndChange(tester);
    expect(find.text('Create a new Fixture Type instead'), findsOneWidget);
    expect(
      find.textContaining('No existing fixtures are visible'),
      findsOneWidget,
    );
    expect(updates, 0);
  });
}
