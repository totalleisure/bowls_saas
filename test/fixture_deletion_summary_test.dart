import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/features/fixtures/widgets/fixture_deletion_summary.dart';

void main() {
  final preview = <String, dynamic>{
    'fixture_label': 'Coaching session',
    'start_at': '2026-11-21T10:00:00Z',
    'end_at': '2026-11-21T12:30:00Z',
    'is_home': true,
    'rinks_required': 3,
    'rink_labels': ['R1', 'R2', 'R3'],
    'recovery_hours': 72,
    'recovery_blocker': null,
  };
  Future<void> show(WidgetTester tester, Map<String, dynamic> data) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FixtureDeletionSummary(preview: data)),
      ),
    );
  }

  testWidgets(
    'warning names fixture, date, time, affected rinks and recovery limit',
    (tester) async {
      await show(tester, preview);
      expect(find.text('Coaching session'), findsOneWidget);
      expect(
        find.textContaining('Saturday 21 November 2026, 10:00'),
        findsOneWidget,
      );
      expect(find.textContaining('12:30'), findsOneWidget);
      expect(find.textContaining('R1, R2, R3'), findsOneWidget);
      expect(find.textContaining('three days'), findsOneWidget);
      expect(find.textContaining('still available'), findsOneWidget);
    },
  );
  testWidgets('players warning explains non-recovery and rebooking', (
    tester,
  ) async {
    await show(tester, {
      ...preview,
      'recovery_blocker':
          'Players, responses or team selections are attached. This deletion cannot be recovered.',
    });
    expect(find.textContaining('cannot be recovered'), findsOneWidget);
    expect(
      find.textContaining('create a new fixture or event'),
      findsOneWidget,
    );
    expect(find.textContaining('invite the players again'), findsOneWidget);
    expect(find.textContaining('An administrator can restore'), findsNothing);
  });
  testWidgets('away fixture explicitly releases no home rinks', (tester) async {
    await show(tester, {...preview, 'is_home': false, 'rink_labels': []});
    expect(
      find.text('Away fixture — no home rinks will be released.'),
      findsOneWidget,
    );
  });
  testWidgets('non-rink event does not claim to release rinks', (tester) async {
    await show(tester, {...preview, 'uses_rinks': false, 'rink_labels': []});
    expect(find.text('This event does not reserve any rinks.'), findsOneWidget);
    expect(find.textContaining('Releases'), findsNothing);
  });
  testWidgets('warning fits phone width without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            title: const Text('Delete fixture?'),
            content: SingleChildScrollView(
              child: FixtureDeletionSummary(preview: preview),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
