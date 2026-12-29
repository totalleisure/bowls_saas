import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/screens/competition_arrangement_screen.dart';
import 'package:bowls_saas/features/fixtures/member_fixture_creation_page.dart';
import 'package:bowls_saas/features/fixtures/member_booking_repository.dart';
import 'package:bowls_saas/features/fixtures/widgets/member_booking_timeline.dart';
import 'competition_arrangement_screen_test.dart' as original;

class SharedArrangement extends original.FakeArrangement {
  late final slots = SharedSlots(this);
  @override
  MemberBookingRepository get rinkBookingRepository => slots;
  @override
  Future<CompetitionRow> bookingType(
    String clubId,
    CompetitionRow competition,
  ) async => {
    'id': 'type',
    'name': 'Club Competition',
    'is_internal': true,
    'default_duration_minutes': 150,
    'lock_duration': true,
  };
}

class SharedSlots extends MemberBookingRepository {
  @override
  Future<bool> confirmAway(
    BuildContext context,
    DateTime start,
    DateTime end,
  ) async => true;
  SharedSlots(SharedArrangement owner) : super(owner.client);
  int count = 1, checks = 0;
  bool conflict = false;
  @override
  Future<bool> canManageFixtures(String clubId) async => false;
  @override
  Future<List<Map<String, dynamic>>> venues(String clubId) async => [
    {'id': 'v', 'name': 'Home'},
  ];
  @override
  Future<List<Map<String, dynamic>>> greens(String venueId) async => [
    {
      'id': 'g',
      'name': 'Indoor Green',
      'rink_count': count,
      'scheme_type': 'numeric',
      'scheme_prefix': 'R',
      'orientation_mode': 'not_applicable',
    },
  ];
  @override
  Future<MemberBookingDay> day(
    String clubId,
    String greenId,
    DateTime date,
  ) async => const MemberBookingDay([], []);
  @override
  Future<void> checkSlotWindow(
    String greenId,
    String label,
    DateTime start,
    Duration duration,
  ) async {
    checks++;
    if (conflict) throw StateError('That space is no longer available.');
  }
}

Future<void> openShared(
  WidgetTester t,
  SharedArrangement repo, {
  int rinks = 1,
}) async {
  t.view.physicalSize = const Size(1100, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final d = original.data;
  final data = CompetitionData(
    {
      ...d.competition,
      'settings': {
        ...d.competition['settings'] as Map,
        'rinks_required': rinks,
      },
    },
    d.entries,
    d.rounds,
    d.matches,
  );
  await t.pumpWidget(
    MaterialApp(
      home: CompetitionArrangementScreen(
        data: data,
        match: original.match,
        repository: repo,
      ),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Book a rink'));
  await t.pumpAndSettle();
  expect(find.byType(MemberFixtureCreationPage), findsOneWidget);
  expect(find.text('Confirm finish time'), findsNothing);
  await t.tap(find.byTooltip('Next day'));
  await t.pumpAndSettle();
}

Future<void> select(WidgetTester t, String label) async {
  final grid = t.widget<MemberBookingTimeline>(
    find.byType(MemberBookingTimeline),
  );
  grid.onSelect(
    label,
    DateTime(grid.date.year, grid.date.month, grid.date.day, 10),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Single remaining rink starts unselected; explicit choice returns to competition without creating a member fixture',
    (t) async {
      final repo = SharedArrangement();
      await openShared(t, repo);
      expect(find.text('Please select a rink and start time.'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use selected rinks'),
            )
            .onPressed,
        isNull,
      );
      expect(repo.bookings, 0);
      await select(t, 'R1');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use selected rinks'),
            )
            .onPressed,
        isNotNull,
      );
      await t.tap(find.text('Use selected rinks'));
      await t.pumpAndSettle();
      expect(repo.bookings, 0);
      expect(find.text('Confirm fixture'), findsOneWidget);
      await t.tap(find.text('Confirm fixture'));
      await t.pumpAndSettle();
      await t.tap(find.text('Book fixture'));
      await t.pumpAndSettle();
      expect(repo.bookings, 1);
      expect(repo.saved!.rinkLabels, ['R1']);
      expect(
        repo.saved!.end.difference(repo.saved!.start),
        const Duration(minutes: 150),
      );
      expect(repo.slots.checks, 2);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Multi-rink competition requires every rink and rechecks conflicts before returning',
    (t) async {
      final repo = SharedArrangement();
      repo.slots.count = 2;
      await openShared(t, repo, rinks: 2);
      await select(t, 'R1');
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use selected rinks'),
            )
            .onPressed,
        isNull,
      );
      await select(t, 'R2');
      repo.slots.conflict = true;
      await t.tap(find.text('Use selected rinks'));
      await t.pumpAndSettle();
      expect(find.textContaining('no longer available'), findsOneWidget);
      expect(repo.bookings, 0);
      expect(find.byType(MemberFixtureCreationPage), findsOneWidget);
    },
  );
  testWidgets(
    'Choosing an exact start still requires an explicit rink choice',
    (t) async {
      final repo = SharedArrangement();
      await openShared(t, repo);
      await t.ensureVisible(find.text('Choose an exact start time'));
      await t.tap(find.text('Choose an exact start time'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      final grid = t.widget<MemberBookingTimeline>(
        find.byType(MemberBookingTimeline),
      );
      expect(grid.selectedLabels, isEmpty);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use selected rinks'),
            )
            .onPressed,
        isNull,
      );
      await t.ensureVisible(find.byKey(const ValueKey('choose-rink-R1')));
      await t.tap(find.byKey(const ValueKey('choose-rink-R1')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use selected rinks'),
            )
            .onPressed,
        isNotNull,
      );
      expect(repo.bookings, 0);
    },
  );
  testWidgets(
    'Cancel shared selector never books or creates competition choices',
    (t) async {
      final repo = SharedArrangement();
      await openShared(t, repo);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(repo.bookings, 0);
      expect(find.text('Confirm fixture'), findsNothing);
    },
  );
}
