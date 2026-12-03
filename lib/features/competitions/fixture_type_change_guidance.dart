/// Describe changes that reinterpret fixtures already linked to this type.
List<String> fixtureTypeWorkflowChanges(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  String mode(Map<String, dynamic> row) => row['team_selection_enabled'] == true
      ? (row['selection_mode'] ?? '').toString().trim().toLowerCase()
      : 'none';
  String label(String value) => switch (value) {
    'preselect' => 'Pre-Select',
    'rsvp' => 'RSVP',
    'team' => 'Team selection',
    'open' => 'Open Session',
    _ => 'No member participation',
  };
  return [
    if (mode(before) != mode(after))
      'Participation: ${label(mode(before))} → ${label(mode(after))}. '
          'Player lists, availability, selection controls and communications can behave differently. '
          'Existing player and response records are not automatically converted or removed.',
    if ((before['is_internal'] == true) != (after['is_internal'] == true))
      'Internal / external: ${(after['is_internal'] == true) ? 'Internal' : 'External'}. '
          'Opponent details and home/away controls can change. Existing venue and opponent records are not converted.',
    if ((before['uses_rinks'] != false) != (after['uses_rinks'] != false))
      'Uses rinks: ${(after['uses_rinks'] != false) ? 'Yes' : 'No'}. '
          'A playing fixture can be treated as a club event, or the reverse. '
          'Existing rink allocations are not automatically converted; later edits may fail validation.',
  ];
}
