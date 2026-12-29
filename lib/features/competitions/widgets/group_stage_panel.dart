import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../competition_repository.dart';
import '../group_stage.dart';
import 'competition_card_style.dart';
import 'competition_result_card.dart';
import 'group_allocation_dialog.dart';

class GroupStagePanel extends StatefulWidget {
  final CompetitionData data;
  final CompetitionRepository repository;
  final bool canManage;
  final Set<String> ownEntryIds;
  final Future<void> Function() refresh;
  final Future<void> Function(CompetitionRow) openMatch, editRound;
  const GroupStagePanel({
    super.key,
    required this.data,
    required this.repository,
    required this.canManage,
    this.ownEntryIds = const {},
    required this.refresh,
    required this.openMatch,
    required this.editRound,
  });
  @override
  State<GroupStagePanel> createState() => _GroupStagePanelState();
}

class _GroupStagePanelState extends State<GroupStagePanel> {
  List<CompetitionRow> standings = [], qualifiers = [];
  bool busy = false;
  String? error;
  CompetitionData get d => widget.data;
  String get id => d.competition['id'].toString();
  GroupStageSettings get config => GroupStageSettings.from(
    d.competition['settings'] as Map,
  ).forEntryCount(d.entries.length);
  bool groupQualified(int group) =>
      qualifiers.where((q) => q['group_number'] == group).length ==
      config.qualifiers;
  String groupRequirementSummary(int group) {
    final count = d.matches
        .where(
          (m) => m['group_number'] == group && m['status'] == 'not_required',
        )
        .length;
    return '$count unplayed group ${count == 1 ? 'match' : 'matches'} not required — qualifiers confirmed.';
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant GroupStagePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != d) load();
  }

  Future<void> load() async {
    try {
      final rows = await widget.repository.groupStandings(id);
      final slots = await widget.repository.groupQualifiers(id);
      if (mounted)
        setState(() {
          standings = rows;
          qualifiers = slots;
        });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> act(Future<void> Function() work) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
      await widget.refresh();
      await load();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> generate() async {
    final choice = await showDialog<GroupAllocationChoice>(
      context: context,
      builder: (_) => GroupAllocationDialog(data: d, settings: config),
    );
    if (choice == null) return;
    await act(
      () => choice.generate
          ? widget.repository.buildMixedGroups(id, choice.order, choice.groups)
          : widget.repository.saveGroupAllocation(
              id,
              choice.order,
              choice.groups,
            ),
    );
  }

  Future<void> choose(int group) async {
    final available = d.entries
        .where((e) => e['group_number'] == group)
        .toList();
    final ranked = standings.where((e) => e['group_number'] == group).toList();
    final selected = List<String?>.generate(
      config.qualifiers,
      (i) =>
          qualifiers
              .where(
                (q) => q['group_number'] == group && q['position'] == i + 1,
              )
              .firstOrNull?['entry_id']
              ?.toString() ??
          (i < ranked.length ? ranked[i]['entry_id'].toString() : null),
    );
    var reason = '';
    String? validation;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Confirm qualifiers — ${competitionGroupName(group)}'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Confirm whole entries in qualifying order. Standings recommend total shots first, then ends won. Give a reason if results are incomplete or you select a different entry.',
                  ),
                  for (var i = 0; i < selected.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: DropdownButtonFormField<String>(
                        initialValue: selected[i],
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Qualifier ${i + 1}',
                        ),
                        items: [
                          for (final e in available)
                            DropdownMenuItem(
                              value: e['id'].toString(),
                              child: Text('${e['name']}'),
                            ),
                        ],
                        onChanged: (v) => selected[i] = v,
                      ),
                    ),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Reason for early / different selection',
                    ),
                    onChanged: (v) => reason = v,
                    maxLines: 2,
                  ),
                  if (validation != null)
                    Text(
                      validation!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (selected.any((e) => e == null) ||
                    selected.toSet().length != selected.length) {
                  update(
                    () =>
                        validation = 'Choose a different entry for each slot.',
                  );
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Confirm qualifiers'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await act(
        () => widget.repository.confirmGroupQualifiers(
          id,
          group,
          selected.cast<String>(),
          reason,
        ),
      );
      if (mounted && error == null)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${competitionGroupName(group)} qualifiers confirmed. Unplayed matches are marked not required in Group fixtures.',
            ),
          ),
        );
    }
  }

  Future<void> undoQualification(int group) async {
    var reason = '';
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Undo qualification — ${competitionGroupName(group)}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'This clears this group’s confirmed qualifiers and their later-round places. Unplayed matches marked not required return to be arranged. Completed results are kept. Undo is blocked if a later knockout match is booked or played.',
                  ),
                  TextFormField(
                    decoration: const InputDecoration(
                      labelText: 'Reason for undoing qualification',
                    ),
                    maxLines: 2,
                    onChanged: (v) => reason = v,
                    validator: (v) => (v?.trim().length ?? 0) < 5
                        ? 'Give a reason for the audit history'
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Undo qualification'),
          ),
        ],
      ),
    );
    if (ok == true)
      await act(
        () => widget.repository.undoGroupQualification(id, group, reason),
      );
  }

  Future<void> schedule(CompetitionRow m) async {
    var label = m['scheduling_label']?.toString() ?? 'Date to be confirmed';
    var date = DateTime.tryParse('${m['planned_date']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Provisional schedule — ${d.reference(m)}'),
          content: SizedBox(
            width: 450,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: label,
                  decoration: const InputDecoration(
                    labelText: 'Public description',
                  ),
                  onChanged: (v) => label = v,
                ),
                ListTile(
                  title: Text(
                    date == null
                        ? 'Date to be confirmed'
                        : DateFormat('EEE d MMM yyyy').format(date!),
                  ),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final chosen = await showDatePicker(
                      context: context,
                      initialDate: date ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (chosen != null) update(() => date = chosen);
                  },
                ),
                TextButton(
                  onPressed: () => update(() => date = null),
                  child: const Text('Clear planned date'),
                ),
                const Text(
                  'This is a provisional plan. It does not book a rink or create a timed Diary entry. Use Arrange match once both entrants are confirmed.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save description'),
            ),
          ],
        ),
      ),
    );
    if (ok == true)
      await act(
        () => widget.repository.matchSchedule(
          m['id'].toString(),
          label,
          date == null ? null : DateFormat('yyyy-MM-dd').format(date!),
        ),
      );
  }

  Future<void> deadline(CompetitionRow r) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse('${r['play_by']}') ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (date != null)
      await act(
        () => widget.repository.groupDeadline(
          r['id'].toString(),
          DateFormat('yyyy-MM-dd').format(date),
        ),
      );
  }

  Future<void> discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard unused draft programme?'),
        content: const Text(
          'Entries are kept. Group allocation, fixtures, deadlines and qualifier choices are removed so you can change the configuration and regenerate. Booked or played programmes cannot be discarded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep programme'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard draft programme'),
          ),
        ],
      ),
    );
    if (ok == true)
      await act(() => widget.repository.discardGroupProgramme(id));
  }

  Widget matchCard(CompetitionRow m) => Card(
    color: CompetitionCardStyle(context, d.competition).tint,
    surfaceTintColor: Colors.transparent,
    shape: CompetitionCardStyle(context, d.competition).shape,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${m['group_number'] == null ? '' : '${competitionGroupName(m['group_number'] as int)} · '}${d.reference(m)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${d.side(m, 'a')}\nv ${d.side(m, 'b')}'),
          Text(
            m['status'] == 'bye'
                ? 'Bye — progresses without playing'
                : d.status(m),
          ),
          if (m['score_a'] != null)
            Text(
              'Shots: ${m['score_a']}–${m['score_b']}${m['group_number'] == null ? '' : ' · Ends won: ${m['ends_a'] ?? '—'}–${m['ends_b'] ?? '—'}'}',
            ),
          if (m['status'] == 'completed' && m['winner_entry_id'] != null)
            CompetitionResultCard(
              data: d,
              match: m,
              ownEntryIds: widget.ownEntryIds,
            ),
          if (m['scheduling_label'] != null) Text('${m['scheduling_label']}'),
          if (m['planned_date'] != null)
            Text('Planned date: ${m['planned_date']} — not a booking'),
          if (m['fixture'] is Map && (m['fixture'] as Map)['start_at'] != null)
            Text('Booked: ${(m['fixture'] as Map)['start_at']}'),
          Wrap(
            spacing: 8,
            children: [
              if (m['status'] != 'bye')
                TextButton(
                  onPressed: busy ? null : () => widget.openMatch(m),
                  child: Text(
                    m['status'] == 'not_required'
                        ? 'View match'
                        : 'Match details / arrange / result',
                  ),
                ),
              if (widget.canManage &&
                  m['group_number'] == null &&
                  m['fixture_id'] == null &&
                  m['status'] == 'to_be_arranged')
                TextButton(
                  onPressed: busy ? null : () => schedule(m),
                  child: const Text('Date / provisional description'),
                ),
            ],
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 4,
    child: Column(
      children: [
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Groups'),
            Tab(text: 'Group fixtures'),
            Tab(text: 'Standings'),
            Tab(text: 'Knockout rounds'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(config.summary),
                  if (d.rounds.isEmpty) ...[
                    Text(
                      'Add at least ${config.entries} entries. Tag ${config.entries} for the groups; remaining entries go directly to knockout.',
                    ),
                    if (widget.canManage)
                      FilledButton(
                        onPressed: busy || d.entries.length < config.entries
                            ? null
                            : generate,
                        child: const Text('Tag entries and preview later draw'),
                      ),
                  ],
                  for (var g = 1; g <= config.groups; g++) ...[
                    Text(
                      competitionGroupName(g),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    for (final e in d.orderedEntries.where(
                      (e) => e['group_number'] == g,
                    ))
                      ListTile(title: Text(d.entrant(e['id'].toString()))),
                  ],
                  if (d.entries.length > config.entries) ...[
                    Text(
                      'Direct to knockout',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    for (final e in d.orderedEntries.where(
                      (e) => e['group_number'] == null,
                    ))
                      ListTile(title: Text(d.entrant(e['id'].toString()))),
                  ],
                  if (widget.canManage &&
                      d.rounds.isNotEmpty &&
                      d.competition['status'] == 'draft')
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => act(
                              () =>
                                  widget.repository.publishGroupsForReview(id),
                            ),
                      child: const Text(
                        'Publish for staging review — no emails',
                      ),
                    ),
                  Text(
                    widget.canManage
                        ? 'Set group play-by deadlines before publishing. Later rounds may remain undated. Qualification is confirmed manually.'
                        : 'Each entry plays every other entry in its group once. Check Group fixtures for your opponents and play-by dates. The club confirms who advances.',
                  ),
                  if (widget.canManage &&
                      d.rounds.isNotEmpty &&
                      d.competition['status'] == 'draft')
                    OutlinedButton(
                      onPressed: busy ? null : discard,
                      child: const Text('Discard unused draft programme'),
                    ),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final r in d.orderedRounds.where(
                    (r) => r['stage'] == 'group',
                  )) ...[
                    ListTile(
                      title: Text('${r['name']}'),
                      subtitle: Text(
                        'Play by: ${r['play_by'] ?? 'not yet set'}',
                      ),
                      trailing: widget.canManage
                          ? TextButton(
                              onPressed: busy ? null : () => deadline(r),
                              child: const Text('Edit deadline'),
                            )
                          : null,
                    ),
                    for (final m in d.matchesForRound(r['id'].toString()))
                      matchCard(m),
                    if (config.size.isOdd)
                      const Text(
                        'One entry per group rests in each match window. Each entry still plays every opponent once.',
                      ),
                  ],
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Ranking: total shots scored, then ends won. Only confirmed results count. This is not a league-points table.',
                  ),
                  for (var g = 1; g <= config.groups; g++) ...[
                    ListTile(
                      title: Text(competitionGroupName(g)),
                      trailing: widget.canManage && d.rounds.isNotEmpty
                          ? TextButton(
                              onPressed: busy ? null : () => choose(g),
                              child: const Text('Confirm qualifiers'),
                            )
                          : null,
                    ),
                    if (widget.canManage &&
                        qualifiers.any((q) => q['group_number'] == g))
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const Icon(Icons.undo),
                          label: const Text('Undo qualification'),
                          onPressed: busy ? null : () => undoQualification(g),
                        ),
                      ),
                    if (groupQualified(g))
                      Padding(
                        padding: const EdgeInsets.only(left: 16, bottom: 8),
                        child: Text(groupRequirementSummary(g)),
                      ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Pos')),
                          DataColumn(label: Text('Entry')),
                          DataColumn(label: Text('Played')),
                          DataColumn(label: Text('Shots for')),
                          DataColumn(label: Text('Against')),
                          DataColumn(label: Text('Ends won')),
                          DataColumn(label: Text('Qualification')),
                        ],
                        rows: [
                          for (final row in standings.where(
                            (e) => e['group_number'] == g,
                          ))
                            DataRow(
                              cells: [
                                DataCell(
                                  Text(
                                    (row['played'] as num) == 0
                                        ? '—'
                                        : '${row['position']}',
                                  ),
                                ),
                                DataCell(
                                  Text(d.entrant(row['entry_id'].toString())),
                                ),
                                DataCell(Text('${row['played']}')),
                                DataCell(Text('${row['shots_for']}')),
                                DataCell(Text('${row['shots_against']}')),
                                DataCell(Text('${row['ends_won']}')),
                                DataCell(
                                  Text(
                                    qualifiers.any(
                                          (q) =>
                                              q['entry_id'] == row['entry_id'],
                                        )
                                        ? 'Confirmed qualifier ${qualifiers.firstWhere((q) => q['entry_id'] == row['entry_id'])['position']}'
                                        : groupQualified(g)
                                        ? 'Not selected for qualification'
                                        : (row['played'] as num) == 0
                                        ? 'Awaiting confirmed results'
                                        : (row['position'] as num) <=
                                              config.qualifiers
                                        ? 'Recommended — admin confirmation required'
                                        : '',
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    '${config.route}\n${config.byes} first-round byes.${widget.canManage ? ' Review the opening pairings before publication.' : ' Entrants appear here when the club confirms its qualifiers.'}',
                  ),
                  if (d.matches.any(
                    (m) =>
                        m['side_a_group'] != null &&
                        m['side_a_group'] == m['side_b_group'],
                  ))
                    const Text(
                      'Some opening games involve qualifiers from the same group. These cannot all be avoided with the configured groups and bye allocation.',
                    ),
                  for (final r in d.orderedRounds.where(
                    (r) => r['stage'] == 'knockout',
                  )) ...[
                    Text(
                      '${r['name']}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    for (final m in d.matchesForRound(r['id'].toString()))
                      matchCard(m),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class GroupResultPanel extends StatefulWidget {
  final CompetitionRow match;
  final CompetitionRepository repository;
  final bool canManage, canSubmit;
  final Future<void> Function() refresh;
  const GroupResultPanel({
    super.key,
    required this.match,
    required this.repository,
    required this.canManage,
    required this.canSubmit,
    required this.refresh,
  });
  @override
  State<GroupResultPanel> createState() => _GroupResultPanelState();
}

class _GroupResultPanelState extends State<GroupResultPanel> {
  final values = List.generate(4, (_) => TextEditingController());
  bool busy = false;
  String? error;
  Future<void> correct() async {
    final form = GlobalKey<FormState>();
    final labels = [
      'Shots — side A',
      'Shots — side B',
      'Ends won — side A',
      'Ends won — side B',
    ];
    final scores = [
      'score_a',
      'score_b',
      'ends_a',
      'ends_b',
    ].map((key) => '${widget.match[key] ?? 0}').toList();
    var reason = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Correct group result'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'The corrected result requires confirmation again. Any qualifier choices for this group will need reconfirming. Changes are blocked once a knockout match is booked or played. Shared scorecard agreement still applies.',
                  ),
                  for (var i = 0; i < 4; i++)
                    TextFormField(
                      initialValue: scores[i],
                      decoration: InputDecoration(labelText: labels[i]),
                      keyboardType: TextInputType.number,
                      onChanged: (v) => scores[i] = v,
                      validator: (v) => (int.tryParse(v ?? '') ?? -1) < 0
                          ? 'Enter a non-negative whole number'
                          : null,
                    ),
                  TextFormField(
                    decoration: const InputDecoration(
                      labelText: 'Reason for correction',
                    ),
                    maxLines: 2,
                    onChanged: (v) => reason = v,
                    validator: (v) => (v?.trim().length ?? 0) < 5
                        ? 'Give a reason for the audit history'
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Save correction for confirmation'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repository.correctGroupResult(
        widget.match,
        scores.map(int.parse).toList(),
        reason,
      );
      await widget.refresh();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final c in values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit(bool confirm) async {
    final m = widget.match;
    final nums = confirm
        ? [
            'score_a',
            'score_b',
            'ends_a',
            'ends_b',
          ].map((k) => m[k] as int?).toList()
        : values.map((c) => int.tryParse(c.text)).toList();
    if (nums.any((n) => n == null || n < 0)) {
      setState(() => error = 'Enter shots and ends won as whole numbers.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repository.groupResult(
        m['id'].toString(),
        nums[0]!,
        nums[1]!,
        nums[2]!,
        nums[3]!,
        confirm: confirm,
      );
      await widget.refresh();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final pending = m['status'] == 'result_pending';
    final complete = m['status'] == 'completed';
    if (m['status'] == 'not_required') {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Not required — group qualifiers confirmed. Undo qualification to arrange or score this match.',
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Group match result',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Record shots and ends won for both sides. A Club Admin confirms the result before it counts in the standings. No entry advances automatically from a group game.',
            ),
            if (m['score_a'] != null)
              Text(
                'Shots: ${m['score_a']}–${m['score_b']}\nEnds won: ${m['ends_a'] ?? '—'}–${m['ends_b'] ?? '—'}',
              ),
            if (complete) const Text('Result confirmed.'),
            if (pending) const Text('Awaiting Club Admin confirmation.'),
            if (!pending &&
                !complete &&
                (widget.canManage || widget.canSubmit)) ...[
              for (var i = 0; i < 4; i++)
                TextField(
                  controller: values[i],
                  keyboardType: TextInputType.number,
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: [
                      'Shots — side A',
                      'Shots — side B',
                      'Ends won — side A',
                      'Ends won — side B',
                    ][i],
                  ),
                ),
              FilledButton(
                onPressed: busy ? null : () => submit(false),
                child: const Text('Submit group result for confirmation'),
              ),
            ],
            if (pending && widget.canManage)
              FilledButton(
                onPressed: busy ? null : () => submit(true),
                child: const Text('Confirm result into standings'),
              ),
            if ((pending || complete) && widget.canManage)
              OutlinedButton(
                onPressed: busy ? null : correct,
                child: const Text('Correct group result'),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
