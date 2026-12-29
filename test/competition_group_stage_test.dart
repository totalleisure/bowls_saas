import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/group_stage.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/competition_draw_pdf.dart';
import 'package:bowls_saas/features/competitions/screens/competition_season_screen.dart';
import 'package:bowls_saas/features/competitions/widgets/group_stage_panel.dart';
import 'package:bowls_saas/features/competitions/widgets/competition_result_card.dart';
import 'package:bowls_saas/features/competitions/widgets/competition_card_style.dart';
import 'competition_player_result_screen_test.dart' show ResultRepository;

class GroupRepository extends ResultRepository {
  int corrections = 0;
  GroupRepository() {
    data.competition['structure'] = 'groups_knockout';
    data.competition['settings'].addAll({
      'group_count': 2,
      'group_size': 3,
      'qualifiers_per_group': 1,
    });
    data.entries[0]['group_number'] = 1;
    data.entries[1]['group_number'] = 1;
    data.rounds[0]['stage'] = 'group';
    data.rounds[1]['stage'] = 'knockout';
    data.matches[0]['group_number'] = 1;
    data.matches[1].addAll({
      'side_a_group': 1,
      'side_a_position': 1,
      'side_b_group': 2,
      'side_b_position': 1,
      'scheduling_label': 'Finals Weekend — to be confirmed',
    });
    data.matches[1].remove('side_a_source_id');
  }
  @override
  Future<List<CompetitionRow>> groupStandings(String id) async => [
    {
      'entry_id': 'a',
      'group_number': 1,
      'played': 0,
      'shots_for': 0,
      'shots_against': 0,
      'ends_won': 0,
      'position': 1,
    },
    {
      'entry_id': 'b',
      'group_number': 1,
      'played': 0,
      'shots_for': 0,
      'shots_against': 0,
      'ends_won': 0,
      'position': 2,
    },
  ];
  @override
  Future<List<CompetitionRow>> groupQualifiers(String id) async => [];
  @override
  Future<void> groupResult(
    String id,
    int a,
    int b,
    int endsA,
    int endsB, {
    bool confirm = false,
  }) async {
    final m = data.matches.first;
    if (confirm) {
      confirmations++;
      m['status'] = 'completed';
    } else {
      submissions++;
      m.addAll({
        'score_a': a,
        'score_b': b,
        'ends_a': endsA,
        'ends_b': endsB,
        'status': 'result_pending',
      });
    }
  }

  @override
  Future<void> correctGroupResult(
    CompetitionRow match,
    List<int> scores,
    String reason,
  ) async {
    corrections++;
    data.matches.first.addAll({
      'score_a': scores[0],
      'score_b': scores[1],
      'ends_a': scores[2],
      'ends_b': scores[3],
      'status': 'result_pending',
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Group counts derive programme and knockout capacity', () {
    const example = GroupStageSettings(2, 3, 1);
    expect(example.entries, 6);
    expect(example.groupMatches, 6);
    expect(example.windows, 3);
    expect(example.route, 'Final');
    const semis = GroupStageSettings(2, 3, 2);
    expect(semis.advancing, 4);
    expect(semis.route, 'Semi-finals → Final');
    const quarters = GroupStageSettings(4, 3, 2);
    expect(quarters.capacity, 8);
    expect(quarters.advancing - 1, 7);
    const odd = GroupStageSettings(3, 4, 1);
    expect(odd.groupMatches, 18);
    expect(odd.windows, 3);
    expect(odd.byes, 1);
    expect(
      const GroupStageSettings(1, 3, 1).route,
      'One qualifier — no knockout match',
    );
    for (final c in [
      const GroupStageSettings(0, 3, 1),
      const GroupStageSettings(2, 1, 1),
      const GroupStageSettings(2, 3, 4),
    ]) {
      expect(c.valid, false);
    }
  });
  test('Unresolved group qualifier labels differ from match winners', () {
    final r = GroupRepository();
    expect(r.data.side(r.data.matches.last, 'a'), 'Group A · Qualifier 1');
    expect(r.data.side(r.data.matches.last, 'b'), 'Group B · Qualifier 1');
  });
  for (final own in [<String>{'a'}, <String>{'b'}, <String>{}]) {
    testWidgets('Group cards retain type colour and result colour for $own', (t) async {
      t.view.physicalSize = const Size(1100, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final r = GroupRepository();
      r.data.competition['fixture_type'] = {
        'colour_scheme': {'background_hex': '#1948DC', 'foreground_hex': '#FFFFFF'}
      };
      r.data.matches.first.addAll({'status': 'completed', 'winner_entry_id': 'a',
        'score_a': 18, 'score_b': 12, 'ends_a': 10, 'ends_b': 8});
      await t.pumpWidget(MaterialApp(home: Scaffold(body: GroupStagePanel(
        data: r.data, repository: r, canManage: true, ownEntryIds: own,
        refresh: () async {}, openMatch: (_) async {}, editRound: (_) async {},
      ))));
      await t.pumpAndSettle();
      await t.tap(find.text('Group fixtures'));
      await t.pumpAndSettle();
      final result = find.byType(CompetitionResultCard);
      expect(result, findsOneWidget);
      final resultCard = t.widget<Card>(find.descendant(of: result, matching: find.byType(Card)));
      expect(resultCard.color, own.contains('a') ? Colors.green.shade100
        : own.contains('b') ? Colors.red.shade100 : Colors.blue.shade50);
      final outerCard = t.widget<Card>(find.ancestor(of: result, matching: find.byType(Card)).first);
      final context = t.element(result);
      expect(outerCard.color, CompetitionCardStyle(context, r.data.competition).tint);
      await t.tap(find.text('Knockout rounds'));
      await t.pumpAndSettle();
      final waiting = t.widget<Card>(find.ancestor(
        of: find.text('Finals Weekend — to be confirmed'), matching: find.byType(Card)).first);
      expect(waiting.color, outerCard.color);
      expect(find.byType(CompetitionResultCard), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
  for (final admin in [true, false]) {
    testWidgets('Group programme navigation and controls, admin=$admin', (
      t,
    ) async {
      t.view.physicalSize = const Size(1100, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final r = GroupRepository();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GroupStagePanel(
              data: r.data,
              repository: r,
              canManage: admin,
              refresh: () async {},
              openMatch: (_) async {},
              editRound: (_) async {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.text(
          '6 entries · 3 matches per group · 6 group matches · 2 games per entry\n2 qualifiers · 1 knockout game · 0 byes\nFinal',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Standings'));
      await t.pumpAndSettle();
      expect(find.text('Shots for'), findsWidgets);
      expect(
        find.text('Confirm qualifiers'),
        admin ? findsWidgets : findsNothing,
      );
      await t.tap(find.text('Knockout rounds'));
      await t.pumpAndSettle();
      expect(find.text('Finals Weekend — to be confirmed'), findsOneWidget);
      expect(
        find.text('Date / provisional description'),
        admin ? findsOneWidget : findsNothing,
      );
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'Group result includes ends, stays pending, and never advances winner',
    (t) async {
      t.view.physicalSize = const Size(1000, 1700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final r = GroupRepository();
      await t.pumpWidget(
        MaterialApp(
          home: CompetitionMatchScreen(
            data: r.data,
            match: r.data.matches.first,
            canManage: true,
            canSubmit: true,
            repository: r,
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final entry in {
        'Shots — side A': '18',
        'Shots — side B': '12',
        'Ends won — side A': '10',
        'Ends won — side B': '8',
      }.entries) {
        await t.enterText(
          find.widgetWithText(TextField, entry.key),
          entry.value,
        );
      }
      await t.ensureVisible(find.text('Submit group result for confirmation'));
      await t.tap(find.text('Submit group result for confirmation'));
      await t.pumpAndSettle();
      expect(r.submissions, 1);
      expect(r.data.matches.last['side_a_entry_id'], isNull);
      expect(find.text('Awaiting Club Admin confirmation.'), findsOneWidget);
      await t.ensureVisible(find.text('Confirm result into standings'));
      await t.tap(find.text('Confirm result into standings'));
      await t.pumpAndSettle();
      expect(r.confirmations, 1);
      expect(r.data.matches.last['side_a_entry_id'], isNull);
      expect(find.text('Result confirmed.'), findsOneWidget);
      await t.ensureVisible(find.text('Correct group result'));
      await t.tap(find.text('Correct group result'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextFormField, 'Shots — side A'),
        '23',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Reason for correction'),
        'Scorecard checked against signed cards',
      );
      await t.tap(find.text('Save correction for confirmation'));
      await t.pumpAndSettle();
      expect(r.corrections, 1);
      expect(find.text('Awaiting Club Admin confirmation.'), findsOneWidget);
      expect(r.data.matches.last['side_a_entry_id'], isNull);
    },
  );
  testWidgets('Group screens remain usable on a small phone', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final r = GroupRepository();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupStagePanel(
            data: r.data,
            repository: r,
            canManage: true,
            refresh: () async {},
            openMatch: (_) async {},
            editRound: (_) async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Standings'));
    await t.tap(find.text('Standings'));
    await t.pumpAndSettle();
    expect(find.text('Shots for'), findsWidgets);
    expect(t.takeException(), isNull);
  });
  test(
    'Saved Novice Pairs review prints group fixtures and standings',
    () async {
      final f = File('tmp/novice-pairs-staging-snapshot.json');
      final snapshot = f.existsSync()
          ? jsonDecode(await f.readAsString()) as Map
          : {
              'competition': GroupRepository().data.competition,
              'entries': GroupRepository().data.entries,
              'rounds': GroupRepository().data.rounds,
              'matches': GroupRepository().data.matches,
            };
      List<CompetitionRow> rows(String key) => (snapshot[key] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final data = CompetitionData(
        Map<String, dynamic>.from(snapshot['competition']),
        rows('entries'),
        rows('rounds'),
        rows('matches'),
      );
      final pdf = await buildCompetitionDrawPdf(data, printRules: true);
      expect(pdf.length, greaterThan(2000));
      await Directory('tmp/pdfs/groups').create(recursive: true);
      await File(
        'tmp/pdfs/groups/Novice-Pairs-staging-review.pdf',
      ).writeAsBytes(pdf);
    },
  );
}
