import 'package:bowls_saas/features/diary/month_calendar_size_preference.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('calendar size is stored locally for one account and club', () async {
    expect(await MonthCalendarSizePreference.load('member-a', 'club-a'), 1);
    await MonthCalendarSizePreference.save('member-a', 'club-a', 1.3);
    expect(await MonthCalendarSizePreference.load('member-a', 'club-a'), 1.3);
    expect(await MonthCalendarSizePreference.load('member-b', 'club-a'), 1);
    expect(await MonthCalendarSizePreference.load('member-a', 'club-b'), 1);
    expect(await MonthCalendarSizePreference.load(null, 'club-a'), 1);

    final prefs = await SharedPreferences.getInstance();
    final stored = {for (final key in prefs.getKeys()) key: prefs.get(key)!};
    SharedPreferences.setMockInitialValues(stored);
    expect(await MonthCalendarSizePreference.load('member-a', 'club-a'), 1.3);
  });

  test('reopening immediately waits for the latest size write', () async {
    final writes = [
      MonthCalendarSizePreference.save('member-a', 'club-a', 1.1),
      MonthCalendarSizePreference.save('member-a', 'club-a', 1.2),
      MonthCalendarSizePreference.save('member-a', 'club-a', 1.3),
    ];
    expect(await MonthCalendarSizePreference.load('member-a', 'club-a'), 1.3);
    await Future.wait(writes);
  });

  test(
    'invalid stored sizes cannot break or over-enlarge the calendar',
    () async {
      final key = MonthCalendarSizePreference.key('member-a', 'club-a');
      for (final entry in <Object, double>{
        'bad': 1,
        double.nan: 1,
        double.infinity: 1,
        .1: .8,
        10.0: 1.6,
      }.entries) {
        SharedPreferences.setMockInitialValues({key: entry.key});
        expect(
          await MonthCalendarSizePreference.load('member-a', 'club-a'),
          entry.value,
        );
      }
    },
  );
}
