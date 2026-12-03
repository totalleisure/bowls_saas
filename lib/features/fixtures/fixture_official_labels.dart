class FixtureOfficialLabels {
  final bool usesStewards;
  const FixtureOfficialLabels(this.usesStewards);

  factory FixtureOfficialLabels.forFixture(Map<String, dynamic> fixture) {
    final type = (fixture['competition_type'] ?? fixture['competition_types'])
        as Map<String, dynamic>?;
    final mode = (fixture['participation_mode'] ?? type?['selection_mode'] ?? '')
        .toString().trim().toLowerCase();
    return FixtureOfficialLabels(type?['uses_stewards'] == true && mode == 'open');
  }

  String get captain => usesStewards ? 'Steward' : 'Captain';
  String get vice => usesStewards ? 'Vice-Steward' : 'Vice-captain';
  String get heading => '$captain & $vice';
}
