import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/screens/competition_season_screen.dart';
import 'competition_player_result_screen_test.dart' show ResultRepository;

void main() {
  for (final summer in [false, true]) {
    testWidgets(
      'Draw shows club booking time and separate fixture action: summer=$summer',
      (t) async {
        final repo = ResultRepository();
        repo.data.matches.first.addAll({
          'fixture_id': 'booking',
          'fixture': {
            'id': 'booking',
            'start_at': summer
                ? '2027-07-03T13:30:00Z'
                : '2027-01-03T14:30:00Z',
          },
        });
        t.view.physicalSize = const Size(1000, 1800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(
          MaterialApp(
            home: CompetitionSeasonScreen(
              clubId: 'club',
              competitionId: 'c',
              canManage: true,
              repository: repo,
            ),
          ),
        );
        await t.pumpAndSettle();
        final booked = find.text(
          summer
              ? 'Booked: Sat 3 Jul 2027, 14:30'
              : 'Booked: Sun 3 Jan 2027, 14:30',
        );
        await t.ensureVisible(booked);
        expect(booked, findsOneWidget);
        expect(find.text('Open fixture'), findsOneWidget);
        // The draw card still opens the match/result screen independently.
        await t.tap(find.text('Alex / Partner\nv Blair / Partner'));
        await t.pumpAndSettle();
        expect(find.byType(CompetitionMatchScreen), findsOneWidget);
      },
    );
  }

  for (final state in [
    'missing',
    'cancelled_at',
    'archived_at',
    'mismatched',
  ]) {
    testWidgets('No fixture shortcut for $state booking', (t) async {
      final repo = ResultRepository();
      repo.data.matches.first['fixture_id'] = 'booking';
      if (state != 'missing') {
        repo.data.matches.first['fixture'] = {
          'id': state == 'mismatched' ? 'other' : 'booking',
          'start_at': '2027-01-03T14:30:00Z',
          if (state != 'mismatched') state: '2026-12-07T10:00:00Z',
        };
      }
      await t.pumpWidget(
        MaterialApp(
          home: CompetitionSeasonScreen(
            clubId: 'club',
            competitionId: 'c',
            canManage: true,
            repository: repo,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Open fixture'), findsNothing);
      expect(find.textContaining('Booked:'), findsNothing);
    });
  }
}
