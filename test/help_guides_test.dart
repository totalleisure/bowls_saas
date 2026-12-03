import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/features/help/admin_help_screen.dart';
import '../lib/features/help/player_help_screen.dart';

void main() {
  for (final width in [360.0, 1200.0]) {
    testWidgets('Admin topics navigate to reports and back at width $width', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(key: boundary, child: const AdminHelpScreen()),
        ),
      );
      await t.pumpAndSettle();
      final topic = find.widgetWithText(
        InkWell,
        '16. Reports and App Revisions',
      );
      await t.ensureVisible(topic);
      await t.pumpAndSettle();
      await t.tap(topic);
      await t.pumpAndSettle();
      final heading = find.text('16. Reports and App Revisions').last;
      expect(t.getTopLeft(heading).dy, lessThan(240));
      expect(t.takeException(), isNull);
      final back = find.widgetWithText(TextButton, 'Back to Topics').last;
      await t.ensureVisible(back);
      await t.pumpAndSettle();
      await t.tap(back);
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Bowls App Admin User Guide')).dy,
        lessThan(240),
      );
      expect(t.takeException(), isNull);
    });
    testWidgets(
      'Player scorecard topic and optional admin link work at width $width',
      (t) async {
        t.view.physicalSize = Size(width, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(const MaterialApp(home: PlayerHelpScreen()));
        await t.pumpAndSettle();
        expect(find.text('Open Admin Guide'), findsNothing);
        final scorecards = find.widgetWithText(
          InkWell,
          '13. Electronic and Shared Scorecards',
        );
        await t.ensureVisible(scorecards);
        await t.pumpAndSettle();
        await t.tap(scorecards);
        await t.pumpAndSettle();
        expect(
          t
              .getTopLeft(
                find.text('13. Electronic and Shared Scorecards').last,
              )
              .dy,
          lessThan(240),
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(
          const MaterialApp(home: PlayerHelpScreen(showAdminGuide: true)),
        );
        await t.pumpAndSettle();
        final admin = find.widgetWithText(ElevatedButton, 'Open Admin Guide');
        await t.ensureVisible(admin);
        await t.pumpAndSettle();
        await t.tap(admin);
        await t.pumpAndSettle();
        expect(find.byType(AdminHelpScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
