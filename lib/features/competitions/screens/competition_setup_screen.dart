import 'package:flutter/material.dart';
import '../competition_repository.dart';
import '../group_stage.dart';
import '../widgets/competition_fixture_type_field.dart';
import 'competition_reminder_settings_screen.dart';

class CompetitionSetupScreen extends StatefulWidget {
  final String clubId;
  final CompetitionRepository repository;
  final CompetitionRow? initial;
  final bool structureLocked;
  final bool programmeLocked;
  const CompetitionSetupScreen({
    super.key,
    required this.clubId,
    required this.repository,
    this.initial,
    this.structureLocked = false,
    this.programmeLocked = false,
  });
  @override
  State<CompetitionSetupScreen> createState() => _CompetitionSetupScreenState();
}

class _CompetitionSetupScreenState extends State<CompetitionSetupScreen> {
  final form = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{
    for (final key in [
      'name',
      'season',
      'players',
      'booking',
      'woods',
      'limit',
      'lastJack',
      'rules',
      'eligibility',
      'dress',
      'scoring',
      'rinks',
      'handicap',
      'groups',
      'groupSize',
      'qualifiers',
      'finalLabel',
      'ends',
    ])
      key: TextEditingController(),
  };
  String section = 'open', format = 'singles', timeMode = 'unknown';
  String handicapMode = 'entry_start';
  String structure = 'knockout';
  bool saving = false, loadingTypes = true;
  List<CompetitionRow> fixtureTypes = [];
  String? fixtureTypeId, typeError;
  String? error;
  @override
  void initState() {
    super.initState();
    fields['players']!.text = '1';
    fields['booking']!.text = '150';
    fields['rinks']!.text = '1';
    fields['groups']!.text = '2';
    fields['groupSize']!.text = '3';
    fields['qualifiers']!.text = '1';
    fields['ends']!.text = '18';
    fields['finalLabel']!.text = 'Finals Weekend — to be confirmed';
    fields['season']!.text =
        '${DateTime.now().year}–${DateTime.now().year + 1}';
    fixtureTypeId = widget.initial?['fixture_type_id']?.toString();
    loadFixtureTypes();
    final initial = widget.initial;
    if (initial != null) {
      fields['name']!.text = '${initial['name']}';
      fields['season']!.text = '${initial['season']}';
      final settings = initial['settings'] as Map;
      structure = initial['structure']?.toString() ?? 'knockout';
      for (final pair in {
        'groups': 'group_count',
        'groupSize': 'group_size',
        'qualifiers': 'qualifiers_per_group',
        'finalLabel': 'final_label',
        'ends': 'ends',
      }.entries) {
        if (settings[pair.value] != null)
          fields[pair.key]!.text = settings[pair.value].toString();
      }
      section = settings['section'].toString();
      format = settings['playing_format'].toString();
      timeMode = settings['time_limit_mode'].toString();
      handicapMode = settings['handicap_mode']?.toString() ?? 'entry_start';
      for (final pair in {
        'players': 'players_per_entry',
        'rinks': 'rinks_required',
        'booking': 'booking_minutes',
        'woods': 'woods_per_player',
        'limit': 'time_limit_minutes',
        'lastJack': 'last_jack_before_end_minutes',
        'rules': 'rules',
        'eligibility': 'eligibility',
        'dress': 'dress',
        'scoring': 'scoring',
        'handicap': 'handicap',
      }.entries) {
        fields[pair.key]!.text = settings[pair.value]?.toString() ?? '';
      }
    }
  }

  Future<void> loadFixtureTypes() async {
    try {
      final rows = await widget.repository.fixtureTypes(widget.clubId);
      if (mounted)
        setState(() {
          fixtureTypes = [...rows]
            ..sort(
              (a, b) => '${a['name'] ?? ''}'.trim().toLowerCase().compareTo(
                '${b['name'] ?? ''}'.trim().toLowerCase(),
              ),
            );
          loadingTypes = false;
          typeError = null;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          loadingTypes = false;
          typeError = 'Unable to load Fixture Types. Please retry.';
        });
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget input(
    String key,
    String label, {
    bool required = false,
    int? maxNumber,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      controller: fields[key],
      enabled:
          !((widget.structureLocked && key == 'players') ||
              (widget.programmeLocked &&
                  ['groups', 'groupSize', 'qualifiers'].contains(key))),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        helperText: key == 'lastJack'
            ? 'Optional. Leave blank if no separate last-jack deadline applies.'
            : null,
        helperMaxLines: 2,
      ),
      onChanged:
          [
            'limit',
            'lastJack',
            'groups',
            'groupSize',
            'qualifiers',
          ].contains(key)
          ? (_) => setState(() {})
          : null,
      maxLines: lines,
      keyboardType: maxNumber != null
          ? TextInputType.number
          : TextInputType.text,
      validator: (v) {
        if (required && (v == null || v.trim().isEmpty)) return 'Required';
        if (maxNumber != null &&
            v!.isNotEmpty &&
            (int.tryParse(v) == null ||
                int.parse(v) < 1 ||
                int.parse(v) > maxNumber)) {
          return 'Enter 1–$maxNumber';
        }
        if (key == 'lastJack' && v != null && v.trim().isNotEmpty) {
          final offset = int.tryParse(v.trim());
          final limit = int.tryParse(fields['limit']!.text.trim());
          if (offset != null && limit != null && offset >= limit) {
            return 'Must be less than the playing time limit';
          }
        }
        if (key == 'groupSize' && (int.tryParse(v ?? '') ?? 0) < 2)
          return 'Enter at least 2';
        if (key == 'qualifiers' &&
            (int.tryParse(v ?? '') ?? 0) >
                (int.tryParse(fields['groupSize']!.text) ?? 0))
          return 'Cannot exceed entries per group';
        return null;
      },
    ),
  );
  Widget choice(
    String label,
    String value,
    List<String> options,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final s in options)
          DropdownMenuItem(
            value: s,
            child: Text(
              s == 'none'
                  ? 'No playing time limit'
                  : s == 'unknown'
                  ? 'Not yet confirmed'
                  : s,
            ),
          ),
      ],
      onChanged: widget.structureLocked && label == 'Playing format'
          ? null
          : (v) => setState(() => change(v!)),
    ),
  );
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final settings = <String, dynamic>{
        ...?widget.initial?['settings'] as Map<String, dynamic>?,
        'section': section,
        'structure': structure,
        if (structure == 'groups_knockout') ...{
          'group_count': int.parse(fields['groups']!.text),
          'group_size': int.parse(fields['groupSize']!.text),
          'qualifiers_per_group': int.parse(fields['qualifiers']!.text),
          'final_label': fields['finalLabel']!.text.trim(),
          'ends': int.parse(fields['ends']!.text),
        },
        'handicap_mode': handicapMode,
        'playing_format': format,
        'players_per_entry': int.parse(fields['players']!.text),
        'rinks_required': int.parse(fields['rinks']!.text),
        'booking_minutes': int.parse(fields['booking']!.text),
        'time_limit_mode': timeMode,
        'time_limit_minutes': timeMode == 'minutes'
            ? int.parse(fields['limit']!.text)
            : null,
        'last_jack_before_end_minutes': timeMode == 'minutes'
            ? int.tryParse(fields['lastJack']!.text.trim())
            : null,
        'woods_per_player': int.tryParse(fields['woods']!.text),
        for (final k in [
          'rules',
          'eligibility',
          'dress',
          'scoring',
          'handicap',
        ])
          k: fields[k]!.text.trim(),
      };
      String id;
      if (widget.initial != null) {
        id = widget.initial!['id'].toString();
        await widget.repository.update(
          id,
          fields['name']!.text.trim(),
          fields['season']!.text.trim(),
          settings,
          fixtureTypeId: fixtureTypeId,
        );
      } else {
        id = await widget.repository.create(
          widget.clubId,
          fields['name']!.text.trim(),
          fields['season']!.text.trim(),
          settings,
          fixtureTypeId: fixtureTypeId,
        );
      }
      if (mounted) Navigator.of(context).pop(id);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.initial == null ? 'New competition' : 'Edit competition',
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Edit the competition rules and playing conditions here. Existing round overrides remain in effect.',
              ),
              if (widget.structureLocked)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Playing format and team size are fixed because entries or a draw exist. Other settings can be edited without rebuilding the draw.',
                  ),
                ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Competition reminders — club settings'),
                onPressed: saving
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CompetitionReminderSettingsScreen(
                            clubId: widget.clubId,
                            repository: widget.repository,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              if (loadingTypes) const LinearProgressIndicator(),
              if (typeError != null) ...[
                Text(typeError!),
                TextButton(
                  onPressed: loadFixtureTypes,
                  child: const Text('Retry Fixture Types'),
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: CompetitionFixtureTypeField(
                  types: fixtureTypes,
                  value: fixtureTypeId,
                  enabled: !saving && !loadingTypes,
                  onChanged: (value) => setState(() => fixtureTypeId = value),
                ),
              ),
              input('name', 'Competition name', required: true),
              input('season', 'Season', required: true),
              choice('Section', section, [
                'open',
                'mens',
                'ladies',
                'mixed',
              ], (v) => section = v),
              choice(
                'Playing format',
                format,
                ['singles', 'pairs', 'triples', 'fours', 'aussie_pairs'],
                (v) {
                  format = v;
                  fields['players']!.text = switch (v) {
                    'singles' => '1',
                    'pairs' || 'aussie_pairs' => '2',
                    'triples' => '3',
                    _ => '4',
                  };
                },
              ),
              input(
                'players',
                'Players per entry / team',
                required: true,
                maxNumber: 12,
              ),
              DropdownButtonFormField<String>(
                initialValue: structure,
                decoration: const InputDecoration(
                  labelText: 'Competition structure',
                ),
                items: const [
                  DropdownMenuItem(value: 'knockout', child: Text('Knockout')),
                  DropdownMenuItem(
                    value: 'groups_knockout',
                    child: Text('Round-robin groups, then knockout'),
                  ),
                ],
                onChanged: widget.structureLocked
                    ? null
                    : (v) => setState(() => structure = v!),
              ),
              if (structure == 'groups_knockout') ...[
                const SizedBox(height: 16),
                input(
                  'groups',
                  'Number of groups',
                  required: true,
                  maxNumber: 8,
                ),
                input(
                  'groupSize',
                  'Entries per group (teams or individuals)',
                  required: true,
                  maxNumber: 12,
                ),
                input(
                  'qualifiers',
                  'Qualifiers from each group',
                  required: true,
                  maxNumber: 12,
                ),
                Builder(
                  builder: (context) {
                    final c = GroupStageSettings(
                      int.tryParse(fields['groups']!.text) ?? 0,
                      int.tryParse(fields['groupSize']!.text) ?? 0,
                      int.tryParse(fields['qualifiers']!.text) ?? 0,
                    );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        c.valid ? c.summary : 'Enter valid group settings.',
                      ),
                    );
                  },
                ),
                input(
                  'ends',
                  'Maximum ends per game',
                  required: true,
                  maxNumber: 100,
                ),
                input(
                  'finalLabel',
                  'Provisional final description',
                  required: true,
                ),
                const Text(
                  'Group ranking: total shots scored, then ends won. Administrators confirm qualifiers manually. Later-round dates can be entered later.',
                ),
              ],
              input('rinks', 'Rinks per match', required: true, maxNumber: 20),
              input(
                'woods',
                'Woods per player (leave blank if unconfirmed)',
                maxNumber: 4,
              ),
              input(
                'scoring',
                'Winning condition / scoring (e.g. first to 21)',
                required: true,
              ),
              choice('Playing time limit', timeMode, [
                'unknown',
                'none',
                'minutes',
              ], (v) => timeMode = v),
              if (timeMode == 'minutes')
                input(
                  'limit',
                  'Playing time limit in minutes',
                  required: true,
                  maxNumber: 1440,
                ),
              if (timeMode == 'minutes') ...[
                input(
                  'lastJack',
                  'Last jack — minutes before time limit',
                  maxNumber: 1439,
                ),
                if (int.tryParse(fields['limit']!.text) != null &&
                    int.tryParse(fields['lastJack']!.text) != null &&
                    int.parse(fields['lastJack']!.text) > 0 &&
                    int.parse(fields['lastJack']!.text) <
                        int.parse(fields['limit']!.text))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Last jack must be delivered within ${int.parse(fields['limit']!.text) - int.parse(fields['lastJack']!.text)} minutes of starting. The end already underway can still be completed.',
                    ),
                  ),
              ],
              input(
                'booking',
                'Rink-booking duration in minutes',
                required: true,
                maxNumber: 1440,
              ),
              input('dress', 'Dress code'),
              input(
                'eligibility',
                'Eligibility and partner arrangements',
                lines: 2,
              ),
              DropdownButtonFormField<String>(
                initialValue: handicapMode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Handicap calculation',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'entry_start',
                    child: Text('Manual entry starting handicap'),
                  ),
                  DropdownMenuItem(
                    value: 'team_difference',
                    child: Text('Difference to lower combined handicap'),
                  ),
                ],
                onChanged: saving || widget.initial?['status'] == 'published'
                    ? null
                    : (v) => setState(() => handicapMode = v!),
              ),
              if (handicapMode == 'team_difference')
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Enter each player’s handicap on the Entries tab. The lower-total team starts with the difference; equal totals start 0–0. One rink per match.',
                  ),
                ),
              input('handicap', 'Handicap rules (if applicable)', lines: 2),
              input('rules', 'Competition rules and notes', lines: 5),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton(
                onPressed: saving || loadingTypes || typeError != null
                    ? null
                    : save,
                child: Text(
                  saving
                      ? 'Saving…'
                      : widget.initial == null
                      ? 'Create draft competition'
                      : 'Save competition',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
