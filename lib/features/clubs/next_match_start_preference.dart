import 'package:shared_preferences/shared_preferences.dart';

/// Personal to this account and club on this device, like the starting view.
class NextMatchStartPreference {
  static String key(String userId, String clubId) =>
      'club.next-match-on-start.v1.$userId.$clubId';

  static Future<bool> load(String? userId, String clubId) async {
    if (userId == null) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key(userId, clubId)) ?? true;
  }

  static Future<void> save(String userId, String clubId, bool show) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(key(userId, clubId), show)) {
      throw StateError('Your next-match preference could not be saved.');
    }
  }
}
