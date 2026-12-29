import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final diaryAbsenceRevision = ValueNotifier<int>(0);
String awayDateRange(Map row) =>
    '${DateFormat('d MMM yyyy').format(DateTime.parse(row['from_date']))} – ${DateFormat('d MMM yyyy').format(DateTime.parse(row['to_date']))}';
bool awayOnDate(Iterable<Map> periods, DateTime day) {
  final date = DateTime(day.year, day.month, day.day);
  return periods.any(
    (p) =>
        !date.isBefore(DateTime.parse(p['from_date'])) &&
        !date.isAfter(DateTime.parse(p['to_date'])),
  );
}

Future<List<Map<String, dynamic>>> loadMyAwayDates(SupabaseClient api) async {
  final result = Map<String, dynamic>.from(
    await api.rpc('get_my_diary_absences') as Map,
  );
  return (result['periods'] as List)
      .map((r) => Map<String, dynamic>.from(r as Map))
      .toList();
}

class DiaryAwayPage extends StatefulWidget {
  const DiaryAwayPage({
    super.key,
    this.client,
    this.initialDate,
    this.addOnOpen = false,
  });
  final SupabaseClient? client;
  final DateTime? initialDate;
  final bool addOnOpen;
  @override
  State<DiaryAwayPage> createState() => _DiaryAwayPageState();
}

class _DiaryAwayPageState extends State<DiaryAwayPage> {
  SupabaseClient get api => widget.client ?? Supabase.instance.client;
  List<Map<String, dynamic>>? periods;
  String? error;
  bool saving = false, enabled = true, openedPicker = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = Map<String, dynamic>.from(
        await api.rpc('get_my_diary_absences') as Map,
      );
      if (mounted)
        setState(() {
          periods = (result['periods'] as List)
              .map((r) => Map<String, dynamic>.from(r as Map))
              .toList();
          enabled = result['enabled'] == true;
          error = null;
        });
      if (mounted && enabled && widget.addOnOpen && !openedPicker) {
        openedPicker = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) edit();
        });
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error = 'Could not load your away dates. Please try again.',
        );
    }
  }

  Future<void> edit([Map? row]) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final dates = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 10),
      initialDateRange: row != null
          ? DateTimeRange(
              start: DateTime.parse(row['from_date']),
              end: DateTime.parse(row['to_date']),
            )
          : widget.initialDate == null
          ? null
          : DateTimeRange(start: widget.initialDate!, end: widget.initialDate!),
      helpText: 'First and last day away',
      saveText: 'Save dates',
    );
    if (dates == null || !mounted) return;
    await save(row: row, from: dates.start, to: dates.end);
  }

  Future<void> save({
    Map? row,
    DateTime? from,
    DateTime? to,
    bool remove = false,
  }) async {
    setState(() => saving = true);
    try {
      final result = Map<String, dynamic>.from(
        await api.rpc(
              'save_my_diary_absence',
              params: {
                'p_from': from == null
                    ? (row?['from_date'])
                    : DateFormat('yyyy-MM-dd').format(from),
                'p_to': to == null
                    ? (row?['to_date'])
                    : DateFormat('yyyy-MM-dd').format(to),
                'p_id': row?['id'],
                'p_revision': row?['revision'],
                'p_remove': remove,
              },
            )
            as Map,
      );
      diaryAbsenceRevision.value++;
      await load();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              remove
                  ? 'Away dates removed. You can sign up again.'
                  : (result['selected_fixtures'] as num? ?? 0) > 0
                  ? 'Saved. Your existing team places are unchanged; please tell your captain.'
                  : 'Away dates saved. You cannot sign up for fixtures on these dates.',
            ),
          ),
        );
    } catch (e) {
      if (mounted)
        setState(
          () => error = 'Could not save your dates. Refresh and try again.',
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> remove(Map row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove these away dates?'),
        content: Text(
          '${awayDateRange(row)}\n\nYou can sign up again. Previous availability will not be restored automatically.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep dates'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove dates'),
          ),
        ],
      ),
    );
    if (yes == true) await save(row: row, remove: true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text("I'm away")),
    body: periods == null && error == null
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Record the days you cannot play. Both dates are included, and you only need to enter them once for all your clubs.',
              ),
              const SizedBox(height: 16),
              if (error != null) ...[
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                TextButton(onPressed: load, child: const Text('Try again')),
              ],
              if (!enabled)
                const Text(
                  'Away dates are available for ordinary member accounts.',
                ),
              if (enabled)
                FilledButton.icon(
                  onPressed: saving ? null : () => edit(),
                  icon: const Icon(Icons.event_busy),
                  label: Text(saving ? 'Saving…' : 'Add away dates'),
                ),
              if (periods?.isEmpty == true)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('No away dates recorded.'),
                ),
              for (final row in periods ?? <Map<String, dynamic>>[])
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          awayDateRange(row),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Wrap(
                          spacing: 12,
                          children: [
                            TextButton(
                              onPressed: saving ? null : () => edit(row),
                              child: const Text('Change'),
                            ),
                            TextButton(
                              onPressed: saving ? null : () => remove(row),
                              child: const Text('Remove'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
  );
}

class DiaryAwayStrip extends StatefulWidget {
  const DiaryAwayStrip({super.key, required this.date});
  final DateTime date;
  @override
  State<DiaryAwayStrip> createState() => _DiaryAwayStripState();
}

class _DiaryAwayStripState extends State<DiaryAwayStrip> {
  List<Map> periods = [];
  bool enabled = true, failed = false;
  @override
  void initState() {
    super.initState();
    diaryAbsenceRevision.addListener(load);
    load();
  }

  @override
  void dispose() {
    diaryAbsenceRevision.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = Map.from(
        await Supabase.instance.client.rpc('get_my_diary_absences') as Map,
      );
      if (mounted)
        setState(() {
          periods = (r['periods'] as List).cast<Map>();
          enabled = r['enabled'] == true;
          failed = false;
        });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final away = awayOnDate(periods, widget.date);
    final upcoming = periods
        .where(
          (p) => !DateTime.parse(
            p['to_date'],
          ).isBefore(DateUtils.dateOnly(DateTime.now())),
        )
        .firstOrNull;
    return Container(
      height: 40,
      color: away ? const Color(0xffffe8e0) : null,
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                failed
                    ? 'Away dates unavailable'
                    : away
                    ? 'Away on ${DateFormat('d MMM').format(widget.date)}'
                    : upcoming == null
                    ? 'My away dates'
                    : 'Away: ${awayDateRange(upcoming)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DiaryAwayPage(
                    initialDate: DateUtils.dateOnly(widget.date),
                    addOnOpen: !away,
                  ),
                ),
              );
              await load();
            },
            icon: const Icon(Icons.event_busy),
            label: Text(away ? 'Change' : "I'm away"),
          ),
        ],
      ),
    );
  }
}

Future<List<Map<String, dynamic>>> loadFixtureAway(
  SupabaseClient api,
  String fixtureId,
) async =>
    (await api.rpc('fixture_diary_absences', params: {'p_fixture': fixtureId})
            as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
Future<bool> confirmAwayPlayers(
  BuildContext context,
  SupabaseClient api,
  String fixtureId,
  Iterable<String> ids,
) async {
  final affected = (await loadFixtureAway(api, fixtureId))
      .where((r) => ids.contains(r['member_id']) && r['included'] != true)
      .toList();
  if (affected.isEmpty) return true;
  if (!context.mounted) return false;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Recorded absence'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final r in affected) ...[
              Text(
                r['name'],
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final d in r['dates'] as List) Text(awayDateRange(d)),
              const SizedBox(height: 8),
            ],
            Text(
              affected.length == 1
                  ? 'This player has recorded an absence on this date. Are you sure you want to include them?'
                  : 'These players have recorded an absence on this date. Are you sure you want to include them?',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('No'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Yes'),
        ),
      ],
    ),
  );
  if (yes != true) return false;
  for (final r in affected) {
    await api.rpc(
      'include_diary_absent_player',
      params: {
        'p_fixture': fixtureId,
        'p_member': r['member_id'],
        'p_token': r['token'],
      },
    );
  }
  return true;
}

Future<bool> confirmAwayBooking(
  BuildContext context,
  SupabaseClient api,
  DateTime startUtc,
  DateTime endUtc,
) async {
  final args = {
    'p_start': startUtc.toIso8601String(),
    'p_end': endUtc.toIso8601String(),
  };
  final result = Map<String, dynamic>.from(
    await api.rpc('check_my_diary_booking', params: args) as Map,
  );
  if ((result['dates'] as List).isEmpty) return true;
  if (!context.mounted) return false;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('You have recorded an absence'),
      content: const Text(
        'You are away on this date. Do you want to create this fixture anyway? Please check your absence dates.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('No'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Create anyway'),
        ),
      ],
    ),
  );
  if (yes != true) return false;
  await api.rpc(
    'check_my_diary_booking',
    params: {...args, 'p_allow': true, 'p_token': result['token']},
  );
  return true;
}

Future<void> showAwaySignupBlocked(
  BuildContext context, {
  bool acceptingSelection = false,
}) async {
  final check = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('You’re away on this date'),
      content: Text(
        acceptingSelection
            ? 'Your diary shows that you’re away when this fixture is being played. You cannot accept this selection while those away dates are recorded. If your plans have changed, update your away dates and try again.'
            : 'Your diary shows that you’re away when this fixture is being played. You cannot sign up while those away dates are recorded. If your plans have changed, update your away dates and try again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Check away dates'),
        ),
      ],
    ),
  );
  if (check == true && context.mounted)
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const DiaryAwayPage()));
}

class DiaryBookingCancelled implements Exception {
  @override
  String toString() => 'No fixture created.';
}
