import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/fixtures/fixture_heading.dart';
import 'package:bowls_saas/features/fixtures/fixture_display.dart';

void main() {
  test('external pre-select fixture never gains an internal prefix', () {
    expect(
      preselectFixtureHeading('External Fixture', isInternal: false),
      'External Fixture',
    );
    expect(preselectFixtureHeading('', isInternal: false), 'Fixture');
    expect(
      preselectFixtureHeading('Club pairs', isInternal: true),
      'Internal Club pairs',
    );
    expect(
      preselectFixtureHeading('Internal Competition', isInternal: true),
      'Internal Competition',
    );
  });
  for (final mode in ['preselect', 'rsvp', 'team']) {
    for (final home in [true, false]) {
      test(
        '$mode ${home ? 'home' : 'away'} card uses explicit internal setting',
        () {
          final fixture = <String, dynamic>{
            'is_home': home,
            'competition_type': {
              'name': 'External Fixture',
              'selection_mode': mode,
              'is_internal': false,
            },
            'venue': {'name': home ? 'Our club' : 'Other club'},
            'opponent_venue': {'name': home ? 'Other club' : 'Our club'},
          };
          expect(
            fixtureTitleUnified(fixture, myClubName: 'Our club'),
            contains('Other club'),
          );
          expect(
            fixtureTitleUnified(fixture, myClubName: 'Our club'),
            isNot(contains('Internal')),
          );
          expect(
            repeatFixtureHeading(
              isEvent: false,
              isInternal: false,
              isHome: home,
            ),
            '${home ? 'Home' : 'Away'} against opponent to be confirmed',
          );
          expect(
            repeatFixtureHeading(
              isEvent: false,
              isInternal: false,
              isHome: home,
              opponent: 'Other club',
            ),
            '${home ? 'Home' : 'Away'} against Other club',
          );
        },
      );
    }
  }
  test('repeat summaries distinguish internal matches and events', () {
    expect(
      repeatFixtureHeading(isEvent: false, isInternal: true, isHome: true),
      'Internal fixture',
    );
    expect(
      repeatFixtureHeading(isEvent: true, isInternal: false, isHome: true),
      'Club event',
    );
  });
}
