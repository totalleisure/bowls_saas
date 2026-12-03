import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bowls_saas/features/diary/diary_list_filter.dart';
import 'package:bowls_saas/features/diary/diary_list_screen.dart';
import 'package:bowls_saas/features/diary/diary_involvement.dart';
import 'diary_involvement_test.dart' as data;

void main() {
  test(
    'personal scope combines with other filters and old preferences default to all',
    () {
      final now = DateTime(2026, 10, 2);
      final row = {
        ...data.fixture('playing'),
        '_involvement': ["You're playing"],
      };
      const mine = DiaryListFilter(myInvolvementOnly: true, location: 'home');
      expect(mine.matches(row, now), isTrue);
      expect(mine.matches({...row, '_involvement': []}, now), isFalse);
      expect(mine.matches({...row, 'is_home': false}, now), isFalse);
      expect(mine.copyWith(team: 'other').matches(row, now), isFalse);
      expect(mine.isFiltered, isTrue);
      expect(DiaryListFilter.fromJson(mine.toJson()).myInvolvementOnly, isTrue);
      expect(DiaryListFilter.fromJson({}).myInvolvementOnly, isFalse);
    },
  );

  for (final label in [
    "You're playing",
    "You're managing",
    "You're organising",
    "You're a reserve",
    'Awaiting your acceptance',
  ]) {
    testWidgets(
      'card keeps its pill and adds an accessible person marker: $label',
      (t) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DiaryEntryCard(
                entry: {
                  ...data.fixture('mine'),
                  '_involvement': [label],
                },
                clubName: 'Club',
                onTap: () {},
              ),
            ),
          ),
        );
        expect(find.text(label), findsOneWidget);
        expect(find.byTooltip('Your involvement: $label'), findsOneWidget);
        expect(find.byIcon(Icons.person), findsOneWidget);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DiaryEntryCard(
                entry: data.fixture('other'),
                clubName: 'Club',
                onTap: () {},
              ),
            ),
          ),
        );
        expect(find.byIcon(Icons.person), findsNothing);
      },
    );
  }

  Widget screen({bool fail = false}) => MaterialApp(
    home: DiaryListScreen(
      clubId: 'club',
      clubName: 'Club',
      userId: 'me',
      initialDate: DateTime(2026, 10, 2),
      now: () => DateTime(2026, 10, 2),
      entriesLoader: (a, b) async => [
        data.fixture('mine'),
        data.fixture('other'),
      ],
      involvementLoader: (a, b) async {
        if (fail) throw StateError('offline');
        return DiaryInvolvement.fromRows('me', [data.selection('mine')]);
      },
      nextMatchLoader: () async => data.fixture('mine'),
      typesLoader: () async => [],
      teamsLoader: () async => [],
    ),
  );

  testWidgets(
    'personal toggle filters cards, persists, combines with search and clears on a phone',
    (t) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(screen());
      await t.pumpAndSettle();
      expect(find.byType(DiaryEntryCard), findsNWidgets(2));
      await t.tap(find.text('My involvement'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEntryCard), findsOneWidget);
      expect(find.text('My mine'), findsOneWidget);
      expect(find.text('My other'), findsNothing);
      await t.tap(find.text('Next match'));
      await t.pumpAndSettle();
      expect(find.text('Your next match is hidden'), findsNothing);
      expect(find.text('My mine'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(
          prefs.getString(DiaryListFilter.storageKey('me', 'club'))!,
        )['myInvolvementOnly'],
        isTrue,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(screen());
      await t.pumpAndSettle();
      expect(find.byType(DiaryEntryCard), findsOneWidget);
      await t.enterText(find.byType(TextField), 'other');
      await t.pumpAndSettle();
      expect(find.byType(DiaryEntryCard), findsNothing);
      await t.tap(find.text('Clear filters'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEntryCard), findsNWidgets(2));
      expect(t.widget<FilterChip>(find.byType(FilterChip)).selected, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'failed personal lookup is not presented as no involvement and all activity remains available',
    (t) async {
      SharedPreferences.setMockInitialValues({
        DiaryListFilter.storageKey('me', 'club'): jsonEncode(
          const DiaryListFilter(myInvolvementOnly: true).toJson(),
        ),
      });
      await t.pumpWidget(screen(fail: true));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Your involvement could not be checked.'),
        findsOneWidget,
      );
      expect(find.byType(DiaryEntryCard), findsNothing);
      await t.tap(find.text('My involvement'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEntryCard), findsNWidgets(2));
      expect(t.takeException(), isNull);
    },
  );
}
