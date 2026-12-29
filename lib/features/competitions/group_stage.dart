import 'competition_repository.dart';

/// The same settings apply to individual, pair and larger team entries.
class GroupStageSettings {
  final int groups, size, qualifiers, directEntries;
  const GroupStageSettings(
    this.groups,
    this.size,
    this.qualifiers, {
    this.directEntries = 0,
  });
  factory GroupStageSettings.from(Map settings) => GroupStageSettings(
    (settings['group_count'] as num?)?.toInt() ?? 2,
    (settings['group_size'] as num?)?.toInt() ?? 3,
    (settings['qualifiers_per_group'] as num?)?.toInt() ?? 1,
  );
  bool get valid =>
      groups >= 1 &&
      groups <= 8 &&
      size >= 2 &&
      size <= 12 &&
      qualifiers >= 1 &&
      qualifiers <= size;
  int get entries => groups * size;
  GroupStageSettings forEntryCount(int total) => GroupStageSettings(
    groups,
    size,
    qualifiers,
    directEntries: total > entries ? total - entries : 0,
  );
  int get matchesPerGroup => size * (size - 1) ~/ 2;
  int get groupMatches => groups * matchesPerGroup;
  int get windows => size.isEven ? size - 1 : size;
  int get advancing => groups * qualifiers;
  int get knockoutEntries => advancing + directEntries;
  int get capacity {
    var n = 1;
    while (n < knockoutEntries) {
      n *= 2;
    }
    return n;
  }

  int get byes => capacity - knockoutEntries;
  String get route {
    if (knockoutEntries == 1) return 'One qualifier — no knockout match';
    final names = <String>[];
    for (var n = capacity; n >= 2; n ~/= 2) {
      names.add(switch (n) {
        2 => 'Final',
        4 => 'Semi-finals',
        8 => 'Quarter-finals',
        _ => 'Last $n',
      });
    }
    return names.join(' → ');
  }

  String get summary =>
      '$entries ${directEntries == 0 ? 'entries' : 'group places'} · $matchesPerGroup matches per group · $groupMatches group matches · ${size - 1} games per entry\n$advancing qualifiers${directEntries == 0 ? '' : ' + $directEntries direct entries = $knockoutEntries knockout entrants'} · ${knockoutEntries - 1} knockout ${knockoutEntries == 2 ? 'game' : 'games'} · $byes byes\n$route';
}

/// Original entry order is the seed order. Each group's first k tagged
/// positions become its qualifier placeholders; its other positions drop out.
class GroupDrawPlan {
  final GroupStageSettings settings;
  final List<CompetitionRow> entries;
  final Map<String, int> tags;
  GroupDrawPlan(this.settings, this.entries, this.tags);
  int count(int group) => entries.where((e) => tags[e['id']] == group).length;
  bool get complete =>
      entries.length >= settings.entries &&
      List.generate(
        settings.groups,
        (i) => count(i + 1) == settings.size,
      ).every((v) => v);
  List<CompetitionRow> get slots {
    final seen = <int, int>{};
    final result = <CompetitionRow>[];
    for (final entry in entries) {
      final group = tags[entry['id']] ?? 0;
      if (group == 0) {
        result.add({'entry_id': entry['id'], 'name': entry['name']});
      } else {
        final position = seen.update(group, (v) => v + 1, ifAbsent: () => 1);
        if (position <= settings.qualifiers) {
          result.add({
            'group': group,
            'position': position,
            'name': '${competitionGroupName(group)} · Qualifier $position',
          });
        }
      }
    }
    return result;
  }

  List<int> get seeds {
    var capacity = 1;
    var order = [1];
    while (capacity < slots.length) {
      capacity *= 2;
      order = [
        for (final seed in order) ...[seed, capacity + 1 - seed],
      ];
    }
    return order;
  }

  List<List<String>> get openingMatches {
    final list = slots;
    final order = seeds;
    return [
      for (var i = 0; i + 1 < order.length; i += 2)
        [
          for (final seed in [order[i], order[i + 1]])
            seed > list.length ? 'Bye' : '${list[seed - 1]['name']}',
        ],
    ];
  }
}

String competitionGroupName(int group) =>
    'Group ${String.fromCharCode(64 + group)}';
bool isGroupCompetition(CompetitionData data) =>
    data.competition['structure'] == 'groups_knockout';
