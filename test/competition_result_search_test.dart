import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/clubs/club_access.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/competition_result_search.dart';
import 'package:bowls_saas/features/competitions/screens/competition_result_search_screen.dart';
import 'package:bowls_saas/features/competitions/screens/competitions_screen.dart';
import 'competition_player_result_screen_test.dart' as fixture;

class SearchRepository extends fixture.ResultRepository {
  bool failSearch = false, failSave = false, stale = false;
  int searches = 0;
  @override
  Future<List<CompetitionData>> resultSearchData(String clubId) async {
    searches++;
    if (failSearch) throw StateError('offline');
    return [data];
  }

  @override
  Future<CompetitionData> load(String clubId, String id) async {
    if (stale) {
      data.matches.first.addAll({
        'status': 'completed',
        'winner_entry_id': 'a',
        'score_a': 21,
        'score_b': 12,
      });
    }
    return data;
  }

  @override
  Future<void> result(
    String id,
    int a,
    int b,
    String winner, {
    bool confirm = false,
  }) async {
    if (failSave) throw StateError('save failed');
    await super.result(id, a, b, winner, confirm: confirm);
  }

  @override
  Future<List<CompetitionRow>> list(String clubId) async => [data.competition];
  @override
  Future<List<CompetitionRow>> myEntries(
    String memberId,
    List<String> ids,
  ) async => [];
}

Future<void> open(WidgetTester t, SearchRepository repo) async {
  t.view.physicalSize = const Size(1000, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: CompetitionResultSearchScreen(clubId: 'club', repository: repo),
    ),
  );
  await t.pumpAndSettle();
}

final searchField = find.byKey(
  const ValueKey('competition-result-player-search'),
);

void main() {
  for (final kind in ['pending', 'walkover', 'bye']) {
    testWidgets('Search clearly distinguishes $kind records and their scores', (
      t,
    ) async {
      final repo = SearchRepository();
      repo.data.matches.first.addAll({
        'status': kind == 'pending'
            ? 'result_pending'
            : kind == 'bye'
            ? 'bye'
            : 'completed',
        if (kind == 'pending')
          'proposed_winner_entry_id': 'a'
        else
          'winner_entry_id': 'a',
        if (kind == 'pending') ...{'score_a': 21, 'score_b': 12},
        if (kind == 'walkover') 'result_kind': 'walkover',
      });
      await open(t, repo);
      await t.enterText(searchField, 'Alex');
      await t.pumpAndSettle();
      final score = t
          .widget<Text>(find.byKey(const ValueKey('result-score-m-a')))
          .data;
      expect(
        score,
        kind == 'pending'
            ? '21'
            : kind == 'bye'
            ? 'Bye'
            : 'W/O',
      );
      expect(
        find.textContaining(kind == 'pending' ? 'Proposed winner:' : 'Winner:'),
        findsOneWidget,
      );
      expect(
        t.widget<Card>(find.byKey(const ValueKey('result-card-m'))).color,
        kind == 'pending' ? const Color(0xFFFFF4D6) : const Color(0xFFE6F3E8),
      );
      expect(t.takeException(), isNull);
    });
  }
  test(
    'Search includes either side and all team members, excludes completed, byes, drafts and unknown entrants',
    () {
      final repo = SearchRepository();
      repo.data.entries.first['name'] = 'Team A';
      repo.data.entries.first['result_search_names'] = [
        'Andrew Warren',
        'David Smith',
      ];
      final result = outstandingCompetitionMatches([repo.data]);
      expect(result, hasLength(1));
      expect(result.single.matchesName(' WARREN, and '), isTrue);
      expect(result.single.matchesName('Blair'), isTrue);
      expect(result.single.matchesName('Andrew Smith'), isFalse);
      expect(
        result.single.sideLabel('a'),
        contains('Andrew Warren / David Smith'),
      );
      for (final status in ['bye', 'completed']) {
        repo.data.matches.first['status'] = status;
        expect(outstandingCompetitionMatches([repo.data]), isEmpty);
      }
      repo.data.matches.first['status'] = 'result_pending';
      expect(outstandingCompetitionMatches([repo.data]), hasLength(1));
      repo.data.competition['status'] = 'draft';
      expect(outstandingCompetitionMatches([repo.data]), isEmpty);
    },
  );

  testWidgets(
    'Search opens actual draw, automatically chooses winner, confirms and returns ready for next scorecard',
    (t) async {
      final repo = SearchRepository();
      await open(t, repo);
      expect(t.widget<TextField>(searchField).focusNode!.hasFocus, isTrue);
      await t.enterText(searchField, 'Blair');
      await t.pumpAndSettle();
      expect(find.textContaining('Semi-final 1'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('result-search-m')));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).at(0), '12');
      await t.enterText(find.byType(TextField).at(1), '21');
      await t.pumpAndSettle();
      expect(
        t
            .widget<Text>(
              find.byKey(const ValueKey('competition-calculated-winner')),
            )
            .data,
        'Blair / Partner',
      );
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      await t.tap(find.text('Submit result for confirmation'));
      await t.pumpAndSettle();
      expect(repo.submissions, 1);
      expect(find.text('Confirm result and advance winner'), findsOneWidget);
      await t.tap(find.text('Confirm result and advance winner'));
      await t.pumpAndSettle();
      expect(repo.confirmations, 1);
      expect(repo.data.matches.last['side_a_entry_id'], 'b');
      expect(searchField, findsOneWidget);
      expect(t.widget<TextField>(searchField).controller!.text, isEmpty);
      expect(t.widget<TextField>(searchField).focusNode!.hasFocus, isTrue);
      expect(find.textContaining('Result saved.'), findsOneWidget);
      await t.enterText(searchField, 'Blair');
      await t.pumpAndSettle();
      expect(find.text('Result entered — confirmed'), findsOneWidget);
      expect(
        t.widget<Text>(find.byKey(const ValueKey('result-score-m-a'))).data,
        '12',
      );
      expect(
        t.widget<Text>(find.byKey(const ValueKey('result-score-m-b'))).data,
        '21',
      );
      expect(
        t
            .widget<Text>(find.byKey(const ValueKey('result-player-m-b')))
            .style!
            .fontWeight,
        FontWeight.bold,
      );
      expect(
        t.widget<Card>(find.byKey(const ValueKey('result-card-m'))).color,
        const Color(0xFFE6F3E8),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Ties cannot save and correcting scores changes winner automatically',
    (t) async {
      final repo = SearchRepository();
      await fixture.open(t, repo, admin: true);
      await t.enterText(find.byType(TextField).at(0), '21');
      await t.enterText(find.byType(TextField).at(1), '21');
      await t.tap(find.text('Submit result for confirmation'));
      await t.pumpAndSettle();
      expect(repo.submissions, 0);
      await t.enterText(find.byType(TextField).at(1), '12');
      await t.pumpAndSettle();
      expect(
        t
            .widget<Text>(
              find.byKey(const ValueKey('competition-calculated-winner')),
            )
            .data,
        'Alex / Partner',
      );
      await t.enterText(find.byType(TextField).at(1), '25');
      await t.pumpAndSettle();
      expect(
        t
            .widget<Text>(
              find.byKey(const ValueKey('competition-calculated-winner')),
            )
            .data,
        'Blair / Partner',
      );
      await t.tap(find.text('Submit result for confirmation'));
      await t.pumpAndSettle();
      expect(repo.data.matches.first['proposed_winner_entry_id'], 'b');
    },
  );

  testWidgets('Failed save stays on result screen; back preserves search', (
    t,
  ) async {
    final repo = SearchRepository()..failSave = true;
    await open(t, repo);
    await t.enterText(searchField, 'Alex');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('result-search-m')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), '21');
    await t.enterText(find.byType(TextField).at(1), '12');
    await t.tap(find.text('Submit result for confirmation'));
    await t.pumpAndSettle();
    expect(find.textContaining('save failed'), findsOneWidget);
    expect(repo.submissions, 0);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(t.widget<TextField>(searchField).controller!.text, 'Alex');
  });

  testWidgets(
    'A result entered since searching opens the confirmed draw read only',
    (t) async {
      final repo = SearchRepository();
      await open(t, repo);
      await t.enterText(searchField, 'Alex');
      await t.pumpAndSettle();
      repo.stale = true;
      await t.tap(find.byKey(const ValueKey('result-search-m')));
      await t.pumpAndSettle();
      expect(find.text('Result confirmed.'), findsOneWidget);
      expect(find.text('Submit result for confirmation'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(repo.submissions, 0);
    },
  );

  testWidgets('Search load failure can retry; results fit a small phone', (
    t,
  ) async {
    final repo = SearchRepository()..failSearch = true;
    await open(t, repo);
    expect(find.textContaining('Unable to load'), findsOneWidget);
    repo.failSearch = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(320, 650);
    await t.enterText(searchField, 'Alex');
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('result-search-m')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final admin in [true, false]) {
    testWidgets(
      'Competitions entry point uses existing organiser permission: admin=$admin',
      (t) async {
        final repo = SearchRepository();
        await t.pumpWidget(
          MaterialApp(
            home: CompetitionsScreen(
              clubId: 'club',
              clubName: 'Test club',
              repository: repo,
              accessLoader: () async => ClubAccess(
                currentMemberId: 'member',
                isSuperuser: false,
                isClubAdmin: admin,
                isSelector: false,
                membershipRole: admin ? 'admin' : 'member',
                hasActiveMembership: true,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(
          find.text('Enter results by player'),
          admin ? findsOneWidget : findsNothing,
        );
        if (admin) {
          await t.tap(find.text('Enter results by player'));
          await t.pumpAndSettle();
          expect(searchField, findsOneWidget);
        }
      },
    );
  }
}
