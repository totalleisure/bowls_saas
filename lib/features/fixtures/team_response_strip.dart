import 'package:flutter/material.dart';

/// Embed with fixture queries so cards need no separate network requests.
const teamResponseSelection =
    'response_selections:team_selections(status, '
    'response_members:team_selection_members('
    'member_profile_id,role,acceptance,is_selected,created_at))';

/// Published selected players only; availability RSVPs are not team acceptance.
List<String> fixtureTeamResponses(Map<String, dynamic> fixture) {
  if (fixture['cancelled_at'] != null) return const [];
  final type = fixture['competition_type'] as Map?;
  final mode = type?['selection_mode']?.toString();
  if (type?['uses_rinks'] == false || mode == 'open' || mode == 'no_players') {
    return const [];
  }
  final selections = fixture['response_selections'];
  // The unique fixture relationship is returned as a map by PostgREST;
  // accept list-shaped snapshots too.
  final selectionRows = selections is Map
      ? [selections]
      : selections is List
      ? selections.whereType<Map>()
      : const <Map>[];
  final members = <Map>[];
  for (final selection in selectionRows) {
    if (selection['status'] != 'published') continue;
    final rows = selection['response_members'];
    if (rows is! List) continue;
    members.addAll(
      rows.whereType<Map>().where(
        (row) => row['is_selected'] == true && row['role'] != 'marker',
      ),
    );
  }
  // Keep the same player's segment in the same place as replies arrive.
  members.sort((a, b) {
    final order = '${a['created_at'] ?? ''}'.compareTo(
      '${b['created_at'] ?? ''}',
    );
    return order != 0
        ? order
        : '${a['member_profile_id']}'.compareTo('${b['member_profile_id']}');
  });
  final seen = <String>{};
  return [
    for (final member in members)
      if (member['member_profile_id'] != null &&
          seen.add(member['member_profile_id'].toString()))
        switch (member['acceptance']) {
          'accepted' => 'accepted',
          'declined' => 'declined',
          _ => 'pending',
        },
  ];
}

class TeamResponseStrip extends StatelessWidget {
  const TeamResponseStrip({super.key, required this.responses});
  final List<String> responses;
  static const height = 6.0;
  static const acceptedColor = Color(0xFF388E3C);
  static const declinedColor = Color(0xFFD32F2F);
  static const pendingColor = Color(0xFFF39C12);
  static const borderColor = Color(0xFF37474F);

  @override
  Widget build(BuildContext context) {
    if (responses.isEmpty) return const SizedBox.shrink();
    final accepted = responses.where((s) => s == 'accepted').length;
    final declined = responses.where((s) => s == 'declined').length;
    final pending = responses.length - accepted - declined;
    final summary =
        'Team replies: $accepted accepted, $declined declined, '
        '$pending pending. Green accepted; red declined; orange pending.';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        label: summary,
        child: Tooltip(
          message: summary,
          excludeFromSemantics: true,
          child: Container(
            key: const ValueKey('team-response-strip'),
            height: height,
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              border: Border.all(color: borderColor, width: 0.75),
              borderRadius: BorderRadius.circular(2),
            ),
            // The outside border remains visible above the colour segments.
            foregroundDecoration: BoxDecoration(
              border: Border.all(color: borderColor, width: 0.75),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Row(
              children: [
                for (var i = 0; i < responses.length; i++)
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: switch (responses[i]) {
                          'accepted' => acceptedColor,
                          'declined' => declinedColor,
                          _ => pendingColor,
                        },
                        border: i == 0
                            ? null
                            : const Border(
                                left: BorderSide(
                                  color: borderColor,
                                  width: 0.5,
                                ),
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
