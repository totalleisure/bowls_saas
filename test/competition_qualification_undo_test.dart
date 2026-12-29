import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/personal_competition_matches.dart';
import 'package:bowls_saas/features/competitions/screens/competition_season_screen.dart';
import 'package:bowls_saas/features/competitions/widgets/group_stage_panel.dart';
import 'competition_group_stage_test.dart' show GroupRepository;

class UndoRepository extends GroupRepository {
  bool qualified = true;
  String? undoReason;
  @override
  Future<List<CompetitionRow>> groupQualifiers(String id) async => qualified
      ? [
          {'group_number': 1, 'position': 1, 'entry_id': 'a'},
        ]
      : [];
  @override
  Future<void> undoGroupQualification(
    String id,
    int group,
    String reason,
  ) async {
    qualified = false;
    undoReason = reason;
  }
}

void main() {
  testWidgets(
    'Confirmed group explains not-required games rather than awaiting results',
    (t) async {
      t.view.physicalSize = const Size(1100, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final r = UndoRepository();
      r.data.matches.first['status'] = 'not_required';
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
      await t.tap(find.text('Standings'));
      await t.pumpAndSettle();
      expect(
        find.text(
          '1 unplayed group match not required — qualifiers confirmed.',
        ),
        findsOneWidget,
      );
      expect(find.text('Not selected for qualification'), findsOneWidget);
      expect(find.text('Awaiting confirmed results'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  test('Not-required group games have no overdue or Dashboard arrangement', () {
    final r = GroupRepository();
    final m = r.data.matches.first;
    m['status'] = 'not_required';
    r.data.rounds.first['play_by'] = '2000-01-01';
    expect(r.data.status(m), 'Not required — group qualifiers confirmed');
    expect(competitionNeedsArrangement(m), isFalse);
  });
  testWidgets(
    'Not-required match has neither arrangement nor scoring controls',
    (t) async {
      final r = GroupRepository();
      r.data.matches.first['status'] = 'not_required';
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
      expect(find.textContaining('Not required because'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('admin-arrange-competition-fixture')),
        findsNothing,
      );
      expect(find.text('Submit group result for confirmation'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Admin undo requires a reason and reloads qualification controls',
    (t) async {
      t.view.physicalSize = const Size(1100, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final r = UndoRepository();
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
      await t.tap(find.text('Standings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Undo qualification'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Undo qualification'));
      await t.pumpAndSettle();
      expect(find.text('Give a reason for the audit history'), findsOneWidget);
      expect(r.undoReason, isNull);
      await t.enterText(
        find.widgetWithText(TextFormField, 'Reason for undoing qualification'),
        'Wrong pair selected',
      );
      await t.tap(find.widgetWithText(FilledButton, 'Undo qualification'));
      await t.pumpAndSettle();
      expect(r.undoReason, 'Wrong pair selected');
      expect(find.text('Undo qualification'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
