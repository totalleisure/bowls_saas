import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/screens/competition_setup_screen.dart';
import 'package:bowls_saas/features/competitions/widgets/competition_fixture_type_field.dart';
import 'internal_competitions_test.dart' show FakeCompetitions;

class ColourTypesRepository extends FakeCompetitions {
  @override
  Future<List<CompetitionRow>> fixtureTypes(String clubId) async => [
    {
      'id': 'team',
      'name': 'Team Trials',
      'colour_scheme': {
        'background_hex': '#123456',
        'foreground_hex': '#FFFFFF',
      },
    },
    {
      'id': 'internal',
      'name': 'Internal competitions',
      'colour_scheme': {
        'background_hex': '#1948DC',
        'foreground_hex': '#FFFFFF',
      },
    },
    {
      'id': 'friendly',
      'name': 'Friendly matches',
      'colour_scheme': {
        'background_hex': '#FFE082',
        'foreground_hex': '#222222',
      },
    },
  ];
}

void main() {
  testWidgets(
    'Fixture types sort A–Z and use the saved foreground and background colours',
    (t) async {
      t.view.physicalSize = const Size(1000, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: CompetitionSetupScreen(
            clubId: 'club',
            repository: ColourTypesRepository(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final field = find.byType(CompetitionFixtureTypeField);
      await t.tap(field);
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Friendly matches').last).dy,
        lessThan(t.getTopLeft(find.text('Internal competitions').last).dy),
      );
      expect(
        t.getTopLeft(find.text('Internal competitions').last).dy,
        lessThan(t.getTopLeft(find.text('Team Trials').last).dy),
      );
      final label = t.widget<Text>(find.text('Internal competitions').last);
      expect(label.style!.color, const Color(0xFFFFFFFF));
      final swatch = t.widget<Container>(
        find
            .ancestor(
              of: find.text('Internal competitions').last,
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (swatch.decoration as BoxDecoration).color,
        const Color(0xFF1948DC),
      );
      await t.tap(find.text('Internal competitions').last);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Internal competitions'), findsOneWidget);
      final visibleLabel = find.text('Internal competitions');
      expect(t.getSize(visibleLabel).height, greaterThan(18));
      expect(t.getRect(visibleLabel).overlaps(t.getRect(field)), isTrue);
    },
  );
}
