import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/fixtures/widgets/external_preselect_name_dialog.dart';

void main() {
  for (final action in ['Use name', 'Clear', 'Cancel']) {
    testWidgets('$action survives reverse animation and reopening', (
      tester,
    ) async {
      String? result = 'unchanged';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  child: const Text('Edit opponent'),
                  onPressed: () async {
                    result = await showDialog<String>(
                      context: context,
                      builder: (_) => const ExternalPreselectNameDialog(
                        title: 'Opponent 1',
                        roleLabel: 'Opponent',
                        initialName: 'Example Player',
                        canClear: true,
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.text('Edit opponent'));
        await tester.pumpAndSettle();
        expect(find.text('Example Player'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '  Revised Player  ');
        await tester.tap(find.text(action));
        // Exercise both the pop Future and the still-mounted closing route.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 75));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ExternalPreselectNameDialog), findsNothing);
        expect(
          result,
          action == 'Use name'
              ? 'Revised Player'
              : action == 'Clear'
              ? ''
              : null,
        );
      }
    });
  }
}
