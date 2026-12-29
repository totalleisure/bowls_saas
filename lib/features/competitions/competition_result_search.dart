import 'competition_repository.dart';

class OutstandingCompetitionMatch {
  final CompetitionData data;
  final CompetitionRow match;
  const OutstandingCompetitionMatch(this.data, this.match);

  String sideLabel(String side) {
    final entry = data.entries
        .where((e) => e['id'] == match['side_${side}_entry_id'])
        .firstOrNull;
    final label = data.side(match, side);
    final names = (entry?['result_search_names'] as List? ?? []).cast<String>();
    final extra = names.where(
      (name) =>
          name.isNotEmpty && !label.toLowerCase().contains(name.toLowerCase()),
    );
    return extra.isEmpty ? label : '$label (${extra.join(' / ')})';
  }

  bool matchesName(String query) {
    final names = <String>[];
    for (final side in ['a', 'b']) {
      final id = match['side_${side}_entry_id'];
      final entry = data.entries.where((e) => e['id'] == id).firstOrNull;
      if (entry == null) continue;
      // Match each person separately, so two different players cannot together
      // satisfy a full name. Saved entry labels also support legacy entries.
      names.addAll('${entry['name'] ?? ''}'.split(' / '));
      names.addAll(
        (entry['result_search_names'] as List? ?? []).cast<String>(),
      );
    }
    final words = _words(query);
    return words.isNotEmpty &&
        names.any((name) {
          final normalized = _words(name).join(' ');
          return words.every(normalized.contains);
        });
  }

  static List<String> _words(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r"[,./\-’']"), ' ')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
}

List<OutstandingCompetitionMatch> outstandingCompetitionMatches(
  Iterable<CompetitionData> competitions,
) => [
  for (final data in competitions)
    if (data.competition['status'] == 'published')
      for (final match in data.matches)
        if (!['completed', 'bye'].contains(match['status']) &&
            match['winner_entry_id'] == null &&
            match['side_a_entry_id'] != null &&
            match['side_b_entry_id'] != null &&
            data.entries.any((e) => e['id'] == match['side_a_entry_id']) &&
            data.entries.any((e) => e['id'] == match['side_b_entry_id']))
          OutstandingCompetitionMatch(data, match),
];

/// Include entered results and byes when checking a stack of scorecards.
List<OutstandingCompetitionMatch> competitionSearchMatches(
  Iterable<CompetitionData> competitions,
) => [
  for (final data in competitions)
    if (data.competition['status'] == 'published')
      for (final match in data.matches)
        if (['a', 'b'].any(
          (side) => data.entries.any(
            (entry) => entry['id'] == match['side_${side}_entry_id'],
          ),
        ))
          OutstandingCompetitionMatch(data, match),
];
