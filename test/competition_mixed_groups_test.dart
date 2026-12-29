import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/group_stage.dart';
import 'package:bowls_saas/features/competitions/widgets/group_allocation_dialog.dart';

List<CompetitionRow> entries() => List.generate(
  18,
  (i) => {'id': 'e${i + 1}', 'name': 'Player ${i + 1}', 'entry_order': i + 1},
);
Map<String, int> tags() {
  var grouped = 0;
  return {
    for (var i = 1; i <= 18; i++) 'e$i': i % 3 == 0 ? 0 : (grouped++ % 3) + 1,
  };
}

void main() {
  testWidgets(
    'Tag chooser fits a phone and incomplete groups cannot generate',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GroupAllocationDialog(
              data: CompetitionData({'settings': {}}, entries(), [], []),
              settings: const GroupStageSettings(3, 4, 1, directEntries: 6),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create group programme'),
            )
            .onPressed,
        isNull,
      );
      await t.tap(find.text('Later draw preview'));
      await t.pumpAndSettle();
      expect(find.textContaining('Fill every group'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final k in [1, 2, 3, 4]) {
    test(
      '18 entries, three groups of four, $k qualifiers retain positions',
      () {
        final config = GroupStageSettings(3, 4, k, directEntries: 6);
        final plan = GroupDrawPlan(config, entries(), tags());
        expect(plan.complete, isTrue);
        expect(config.knockoutEntries, 6 + 3 * k);
        expect(plan.slots.length, config.knockoutEntries);
        expect(
          plan.slots
              .where((s) => s['entry_id'] != null)
              .map((s) => s['entry_id']),
          ['e3', 'e6', 'e9', 'e12', 'e15', 'e18'],
        );
        expect(plan.slots.first['name'], 'Group A · Qualifier 1');
        expect(plan.slots[1]['name'], 'Group B · Qualifier 1');
        for (var g = 1; g <= 3; g++) {
          expect(plan.count(g), 4);
          expect(
            plan.slots.where((s) => s['group'] == g).map((s) => s['position']),
            List.generate(k, (i) => i + 1),
          );
        }
        expect(
          plan.openingMatches.expand((m) => m).where((s) => s == 'Bye').length,
          config.byes,
        );
        if (k == 1) {
          expect(config.capacity, 16);
          expect(config.byes, 7);
        }
        if (k == 2) {
          expect(config.capacity, 16);
          expect(config.byes, 4);
        }
      },
    );
  }
  testWidgets(
    'Full groups are disabled; move out frees a place; preview precedes generation',
    (t) async {
      t.view.physicalSize = const Size(1200, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final rows = entries();
      final allocation = tags();
      for (final e in rows) {
        e['group_number'] = allocation[e['id']] == 0
            ? null
            : allocation[e['id']];
      }
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GroupAllocationDialog(
              data: CompetitionData(
                {
                  'settings': {
                    'final_label': 'Finals Weekend — to be confirmed',
                  },
                },
                rows,
                [],
                [],
              ),
              settings: const GroupStageSettings(3, 4, 2, directEntries: 6),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final direct = find.byKey(const ValueKey('group-tag-e3'));
      var picker = t.widget<DropdownButton<int>>(direct);
      expect(picker.items!.map((i) => i.value).toList(), [0]);
      final first = t.widget<DropdownButton<int>>(
        find.byKey(const ValueKey('group-tag-e1')),
      );
      expect(first.items!.map((i) => i.value), [0, 1]);
      await t.tap(find.byKey(const ValueKey('unselect-group-e1')));
      await t.pumpAndSettle();
      picker = t.widget<DropdownButton<int>>(direct);
      expect(picker.items!.map((i) => i.value), [0, 1]);
      expect(
        t
            .widget<DropdownButton<int>>(
              find.byKey(const ValueKey('group-tag-e1')),
            )
            .value,
        0,
      );
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create group programme'),
            )
            .onPressed,
        isNull,
      );
      picker.onChanged!(1);
      await t.pumpAndSettle();
      expect(find.text('Group A: 4/4'), findsOneWidget);
      expect(
        t
            .widget<DropdownButton<int>>(
              find.byKey(const ValueKey('group-tag-e1')),
            )
            .items!
            .map((i) => i.value),
        [0],
      );
      await t.tap(find.text('Later draw preview'));
      await t.pumpAndSettle();
      expect(
        find.textContaining(
          '6 qualifiers + 6 direct entries = 12 knockout entrants',
        ),
        findsOneWidget,
      );
      expect(find.text('Knockout entry order'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
