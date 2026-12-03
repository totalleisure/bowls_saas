import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/screens/competition_reminder_settings_screen.dart';

class ReminderRepo extends CompetitionRepository {
  ReminderRepo() : super(SupabaseClient('https://example.supabase.co', 'test', authOptions: const AuthClientOptions(autoRefreshToken: false)));
  bool enabled = false, ready = true, fail = false;
  final saves = <bool>[];
  Map<String, dynamic>? contact = {'name': 'Test Secretary', 'email': 'test@example.com', 'phone': '01234'};
  final contactSaves = <List<String>>[];
  @override
  Future<CompetitionRow> reminderSettings(String clubId) async => {
    'enabled': enabled,
    'ready': ready,
    'staging': true,
    'secretary': contact,
    'home_venue_count': 2,
    'reason': ready ? null : 'Use an approved test contact.',
  };
  @override
  Future<void> setRemindersEnabled(String clubId, bool value) async {
    saves.add(value);
    if (fail) throw Exception('Not saved');
    enabled = value;
  }
  @override
  Future<void> saveReminderSecretary(String clubId, String name, String email, String phone) async {
    if (fail) throw Exception('Not saved');
    contactSaves.add([clubId, name, email, phone]);
    contact = {'name': name, 'email': email, 'phone': phone};
    ready = true;
  }
}

Future<void> open(WidgetTester t, ReminderRepo repo) async {
  t.view.physicalSize = const Size(900, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: CompetitionReminderSettingsScreen(clubId: 'club', repository: repo),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Missing contact can be added and saved independently for all home venues', (t) async {
    final repo = ReminderRepo()..contact = null..ready = false;
    await open(t, repo);
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), 'New Secretary');
    await t.enterText(fields.at(1), 'new@example.com');
    await t.enterText(fields.at(2), '01234 567890');
    await t.ensureVisible(find.text('Save contact to all home venues'));
    await t.tap(find.text('Save contact to all home venues'));
    await t.pumpAndSettle();
    expect(repo.contactSaves.single, ['club', 'New Secretary', 'new@example.com', '01234 567890']);
    expect(repo.saves, isEmpty);
    expect(repo.enabled, isFalse);
    expect(find.text('Competitions Secretary details saved to all home venues.'), findsOneWidget);
  });
  testWidgets('Invalid email cannot save; failed contact save retains typed values', (t) async {
    final repo = ReminderRepo();
    await open(t, repo);
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(1), 'bad');
    await t.pumpAndSettle();
    await t.tap(find.text('Save contact to all home venues'));
    await t.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(repo.contactSaves, isEmpty);
    await t.enterText(fields.at(1), 'changed@example.com');
    await t.pumpAndSettle();
    repo.fail = true;
    await t.tap(find.text('Save contact to all home venues'));
    await t.pumpAndSettle();
    expect(find.text('changed@example.com'), findsOneWidget);
    expect(repo.contactSaves, isEmpty);
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged, isNull);
  });
  testWidgets(
    'Secretary source and policy shown; only explicit save changes club control',
    (t) async {
      final repo = ReminderRepo();
      await open(t, repo);
      expect(find.text('Test Secretary'), findsOneWidget);
      expect(find.textContaining('home venue → Club Officers'), findsOneWidget);
      expect(find.textContaining('approved test addresses'), findsOneWidget);
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      expect(repo.saves, isEmpty);
      await t.ensureVisible(find.text('Save reminder settings'));
      await t.tap(find.text('Save reminder settings'));
      await t.pumpAndSettle();
      expect(repo.saves, [true]);
      expect(repo.enabled, isTrue);
      expect(find.text('Automatic reminders are on.'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Ineligible contact prevents enabling but allows disabling an existing control',
    (t) async {
      final repo = ReminderRepo()..ready = false;
      await open(t, repo);
      expect(
        t.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
      repo.enabled = true;
      await t.pumpWidget(const SizedBox());
      await open(t, repo);
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Save reminder settings'));
      await t.tap(find.text('Save reminder settings'));
      await t.pumpAndSettle();
      expect(repo.saves, [false]);
    },
  );
  testWidgets('Failed save does not report success and can be retried', (
    t,
  ) async {
    final repo = ReminderRepo()..fail = true;
    await open(t, repo);
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Save reminder settings'));
    await t.tap(find.text('Save reminder settings'));
    await t.pumpAndSettle();
    expect(repo.enabled, isFalse);
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(find.text('Automatic reminders are on.'), findsNothing);
    repo.fail = false;
    await t.tap(find.text('Save reminder settings'));
    await t.pumpAndSettle();
    expect(repo.enabled, isTrue);
  });
}
