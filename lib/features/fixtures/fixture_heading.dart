/// Selection mode does not determine whether a fixture is internal.
String preselectFixtureHeading(String label, {required bool isInternal}) {
  final name = label.trim();
  if (!isInternal) return name.isEmpty ? 'Fixture' : name;
  if (name.isEmpty) return 'Internal Fixture';
  if (RegExp(r'^internal\b', caseSensitive: false).hasMatch(name)) return name;
  return 'Internal $name';
}

String repeatFixtureHeading({
  required bool isEvent,
  required bool isInternal,
  required bool isHome,
  String? opponent,
}) {
  if (isEvent) return 'Club event';
  if (isInternal) return 'Internal fixture';
  final name = opponent?.trim() ?? '';
  return '${isHome ? 'Home' : 'Away'} against ${name.isEmpty ? 'opponent to be confirmed' : name}';
}
