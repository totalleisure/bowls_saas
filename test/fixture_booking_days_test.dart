import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:bowls_saas/features/fixtures/fixture_type_booking_policy.dart';

void main() {
  testWidgets('Away hint hides home start windows but retains duration limit', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FixtureBookingRulesHint(
            type: {
              'bookable_by_members': true,
              'booking_start_times_enabled': true,
              'lock_duration': true,
              'default_duration_minutes': 120,
            },
            windows: [
              {
                'from': 540,
                'until': 840,
                'starts': [540, 690],
                'days': [6, 7],
              },
            ],
            privileged: false,
            home: false,
          ),
        ),
      ),
    );
    expect(find.textContaining('Maximum duration: 120'), findsOneWidget);
    expect(find.text('09:00'), findsNothing);
    expect(find.text('11:30'), findsNothing);
  });

  final weekend = <String, dynamic>{
    'from': 540,
    'until': 840,
    'starts': [540, 690],
    'days': [6, 7],
  };
  final weekday = <String, dynamic>{
    'from': 540,
    'until': 840,
    'starts': [600, 720],
    'days': [1, 3],
  };
  final type = <String, dynamic>{
    'bookable_by_members': true,
    'booking_start_times_enabled': true,
  };
  String? check(
    int day,
    int hour,
    int minute, {
    bool home = true,
    bool admin = false,
  }) {
    final start = DateTime(2032, 1, 12 + day - 1, hour, minute);
    expect(start.weekday, day);
    return fixtureTypeTimingError(
      type,
      [weekend, weekday],
      start,
      start.add(const Duration(hours: 2)),
      privileged: admin,
      home: home,
    );
  }

  test('different days may use the same clock window', () {
    expect(bookingWindowsOverlap(weekend, weekday), false);
    expect(
      bookingWindowsOverlap(weekend, {
        ...weekday,
        'days': [1, 6],
      }),
      true,
    );
    expect(
      bookingWindowsOverlap(weekend, {...weekend, 'from': 840, 'until': 900}),
      false,
    );
  });
  test('legacy windows keep Saturday and Sunday only', () {
    expect(bookingWindowDays({'from': 540}), [6, 7]);
    expect(bookingWindowDayLabel(weekend), 'Sat, Sun');
    expect(
      bookingWindowDays({
        'days': [7, 1],
      }),
      [1, 7],
    );
  });
  test(
    'weekday and weekend starts remain independent, including boundaries',
    () {
      for (final day in [6, 7]) {
        expect(check(day, 9, 0), null);
        expect(check(day, 11, 30), null);
        expect(check(day, 10, 0), contains('09:00 or 11:30'));
      }
      for (final day in [1, 3]) {
        expect(check(day, 10, 0), null);
        expect(check(day, 12, 0), null);
        expect(check(day, 9, 0), contains('10:00 or 12:00'));
        expect(check(day, 14, 0), null);
        expect(check(day, 8, 59), null);
      }
      for (final day in [2, 4, 5]) {
        expect(check(day, 9, 15), null);
      }
      expect(check(6, 10, 0, home: false), null);
      expect(check(6, 10, 0, admin: true), null);
    },
  );
}
