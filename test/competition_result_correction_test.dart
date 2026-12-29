import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/screens/competition_result_search_screen.dart';
import 'package:bowls_saas/features/competitions/screens/competition_correct_result_screen.dart';
import 'competition_player_result_screen_test.dart' as fixture;

class CorrectionRepository extends fixture.ResultRepository {
  int previews = 0, corrections = 0, retries = 0;
  bool blocked = false, stale = false;
  String? savedReason;
  final history = <CompetitionRow>[];
  CorrectionRepository() {
    data.matches.first.addAll({
      'status': 'completed',
      'score_a': 21,
      'score_b': 12,
      'winner_entry_id': 'a',
      'proposed_winner_entry_id': 'a',
    });
    data.matches.last['side_a_entry_id'] = 'a';
  }
  @override
  Future<CompetitionRow> previewResultCorrection(
    String id,
    int a,
    int b,
  ) async {
    previews++;
    return {
      'token': 'review-$previews',
      'before': Map.of(data.matches.first),
      'scoreA': a,
      'scoreB': b,
      'winnerId': a > b ? 'a' : 'b',
      'canSave': !blocked,
      'summary': 'The next draw will be checked and updated.',
      'mailSummary':
          'Saving queues correction emails. Queued does not mean delivered.',
      'recipients': [
        {
          'name': 'Former recipient',
          'email': 'prior@example.invalid',
          'roles': ['Previously notified'],
          'delivery_policy': 'Ready',
        },
        {
          'name': 'Restricted recipient',
          'email': 'blocked@example.invalid',
          'roles': ['Affected player'],
          'delivery_policy': 'Restricted by environment',
        },
      ],
      'impacts': [
        {
          'label': 'Final 1',
          'direct': true,
          'status': blocked ? 'completed' : 'to_be_arranged',
          'hasBooking': false,
        },
      ],
      'blockers': blocked
          ? [
              'Final 1 already has a result. Resolve it before changing this winner.',
            ]
          : [],
    };
  }

  @override
  Future<void> correctResult(
    String id,
    int a,
    int b,
    String reason,
    String token,
  ) async {
    if (stale)
      throw const PostgrestException(
        message:
            'The result, draw or notices changed. Review the correction again before saving.',
      );
    expect(token, 'review-$previews');
    corrections++;
    savedReason = reason;
    final before = Map<String, dynamic>.of(data.matches.first);
    data.matches.first.addAll({
      'score_a': a,
      'score_b': b,
      'winner_entry_id': a > b ? 'a' : 'b',
      'proposed_winner_entry_id': a > b ? 'a' : 'b',
    });
    data.matches.last['side_a_entry_id'] = a > b ? 'a' : 'b';
    history.add({
      'id': 'correction',
      'actor': 'Test Admin',
      'recordedAt': '2026-12-05 15:00',
      'reason': reason,
      'before': before,
      'after': Map.of(data.matches.first),
      'emails': [
        {
          'name': 'Former recipient',
          'email': 'prior@example.invalid',
          'policy': 'Ready',
          'status': 'pending',
        },
      ],
    });
  }

  @override
  Future<List<CompetitionRow>> resultCorrections(String id) async => history;
  @override
  Future<List<CompetitionData>> resultSearchData(String clubId) async => [data];
  @override
  Future<int> retryCorrectionEmails(String correctionId) async {
    retries++;
    (history.first['emails'] as List).first['retryState'] = 'scheduled';
    return 1;
  }
}

Future<void> edit(WidgetTester t, CorrectionRepository repo) async {
  await fixture.open(t, repo, admin: true);
  await t.ensureVisible(find.text('Correct result'));
  await t.tap(find.text('Correct result'));
  await t.pumpAndSettle();
}

Future<void> fill(WidgetTester t) async {
  await t.enterText(find.byKey(const ValueKey('correction-score-a')), '12');
  await t.enterText(find.byKey(const ValueKey('correction-score-b')), '21');
  await t.enterText(
    find.byKey(const ValueKey('correction-reason')),
    'Checked original paper card',
  );
}

Future<void> review(WidgetTester t) async {
  await t.scrollUntilVisible(
    find.text('Review correction and next round'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await t.tap(find.text('Review correction and next round'));
  await t.pumpAndSettle();
}

void main() {
  test(
    'Email status distinguishes queued, sent, restricted, uncertain and superseded deliveries',
    () {
      expect(
        correctionEmailStatus({'policy': 'Ready', 'status': 'pending'}),
        'Queued',
      );
      expect(
        correctionEmailStatus({'policy': 'Ready', 'status': 'sent'}),
        'Sent',
      );
      expect(
        correctionEmailStatus({'policy': 'Restricted by environment'}),
        contains('Not queued'),
      );
      expect(
        correctionEmailStatus({
          'policy': 'Ready',
          'status': 'failed',
          'retryState': 'uncertain',
        }),
        contains('held for review'),
      );
      expect(
        correctionEmailStatus({'policy': 'Ready', 'status': 'cancelled'}),
        'Superseded by a later correction',
      );
    },
  );
  testWidgets(
    'Preview lists previous recipients and restrictions; retry does not save another result',
    (t) async {
      final repo = CorrectionRepository();
      await edit(t, repo);
      await fill(t);
      await review(t);
      expect(find.textContaining('Former recipient'), findsOneWidget);
      expect(find.textContaining('Previously notified'), findsOneWidget);
      expect(
        find.textContaining('Not queued: Restricted by environment'),
        findsOneWidget,
      );
      await t.scrollUntilVisible(
        find.text('Save correction and queue emails'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Save correction and queue emails'));
      await t.pumpAndSettle();
      (repo.history.first['emails'] as List).first.addAll({
        'status': 'failed',
        'retryState': 'permanent',
      });
      await t.ensureVisible(find.text('View correction history'));
      await t.tap(find.text('View correction history'));
      await t.pumpAndSettle();
      await t.tap(find.text('Retry failed emails'));
      await t.pumpAndSettle();
      expect(repo.retries, 1);
      expect(repo.corrections, 1);
      expect(find.textContaining('scheduled for retry'), findsOneWidget);
      expect(find.textContaining('Retry scheduled'), findsOneWidget);
    },
  );
  testWidgets(
    'Correcting from player search returns ready for the next scorecard',
    (t) async {
      final repo = CorrectionRepository();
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
      final search = find.byKey(
        const ValueKey('competition-result-player-search'),
      );
      await t.enterText(search, 'Alex');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('result-search-m')));
      await t.pumpAndSettle();
      await t.tap(find.text('Correct result'));
      await t.pumpAndSettle();
      await fill(t);
      await review(t);
      await t.scrollUntilVisible(
        find.text('Save correction and queue emails'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Save correction and queue emails'));
      await t.pumpAndSettle();
      expect(repo.corrections, 1);
      expect(search, findsOneWidget);
      expect(t.widget<TextField>(search).controller!.text, isEmpty);
      expect(t.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    },
  );
  testWidgets(
    'Admin previews correction, saves, advances the corrected winner and reads audit history',
    (t) async {
      final repo = CorrectionRepository();
      await edit(t, repo);
      expect(find.text('Save correction and queue emails'), findsNothing);
      await fill(t);
      await review(t);
      expect(repo.corrections, 0);
      expect(find.text('Corrected result: 12–21'), findsOneWidget);
      expect(find.textContaining('Final 1:'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Save correction and queue emails'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Save correction and queue emails'));
      await t.pumpAndSettle();
      expect(repo.corrections, 1);
      expect(repo.data.matches.last['side_a_entry_id'], 'b');
      expect(find.text('Result confirmed.'), findsOneWidget);
      await t.ensureVisible(find.text('View correction history'));
      await t.tap(find.text('View correction history'));
      await t.pumpAndSettle();
      expect(find.textContaining('Test Admin'), findsOneWidget);
      expect(find.textContaining('Before: 21–12'), findsOneWidget);
      expect(find.textContaining('After: 12–21'), findsOneWidget);
      expect(find.text('Reason: Checked original paper card'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Members cannot see correction or audit controls', (t) async {
    await fixture.open(t, CorrectionRepository(), admin: false);
    expect(find.text('Correct result'), findsNothing);
    expect(find.text('View correction history'), findsNothing);
  });
  testWidgets('Reason and valid scores are required; cancel makes no changes', (
    t,
  ) async {
    final repo = CorrectionRepository();
    await edit(t, repo);
    await review(t);
    expect(repo.previews, 0);
    await fill(t);
    await t.enterText(find.byKey(const ValueKey('correction-score-a')), '21');
    await review(t);
    expect(repo.previews, 0);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(repo.corrections, 0);
    expect(repo.data.matches.first['score_a'], 21);
  });
  testWidgets('A later result blocks save and explains the affected round', (
    t,
  ) async {
    final repo = CorrectionRepository()..blocked = true;
    await edit(t, repo);
    await fill(t);
    await review(t);
    expect(find.textContaining('Final 1 already has a result'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(
              FilledButton,
              'Save correction and queue emails',
            ),
          )
          .onPressed,
      isNull,
    );
    expect(repo.corrections, 0);
  });
  testWidgets(
    'Changing scores invalidates preview and stale server data requires a fresh review',
    (t) async {
      final repo = CorrectionRepository()..stale = true;
      await edit(t, repo);
      await fill(t);
      await review(t);
      await t.enterText(find.byKey(const ValueKey('correction-score-b')), '22');
      await t.pumpAndSettle();
      expect(find.text('Save correction and queue emails'), findsNothing);
      await review(t);
      await t.scrollUntilVisible(
        find.text('Save correction and queue emails'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Save correction and queue emails'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('The result, draw or notices changed'),
        findsOneWidget,
      );
      expect(find.text('Save correction and queue emails'), findsNothing);
      expect(repo.corrections, 0);
    },
  );
  testWidgets('Correction form and preview fit a small phone', (t) async {
    final repo = CorrectionRepository();
    await edit(t, repo);
    t.view.physicalSize = const Size(320, 650);
    await fill(t);
    await review(t);
    await t.scrollUntilVisible(
      find.text('Save correction and queue emails'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
