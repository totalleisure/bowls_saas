import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// A personal calendar size for this account and club on this device only.
class MonthCalendarSizePreference {
  static const defaultZoom = 1.0;
  static const minZoom = .8;
  static const maxZoom = 1.6;

  static String key(String userId, String clubId) =>
      'club.month-calendar-size.v1.$userId.$clubId';

  static final _writes = <String, Future<void>>{};

  static double validZoom(double value) =>
      value.isFinite ? value.clamp(minZoom, maxZoom).toDouble() : defaultZoom;

  static Future<double> load(String? userId, String clubId) async {
    if (userId == null) return defaultZoom;
    final storageKey = key(userId, clubId);
    try {
      // A newly opened view must not read ahead of the last size change.
      await _writes[storageKey];
    } catch (_) {
      // If a write failed, use the last successfully stored value.
    }
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.get(storageKey);
    return value is num ? validZoom(value.toDouble()) : defaultZoom;
  }

  static Future<void> save(String userId, String clubId, double zoom) {
    final storageKey = key(userId, clubId);
    final previous = _writes[storageKey] ?? Future<void>.value();
    final write = previous.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setDouble(storageKey, validZoom(zoom))) {
        throw StateError(
          'The calendar size could not be saved on this device.',
        );
      }
    });
    _writes[storageKey] = write;
    void finished() {
      if (identical(_writes[storageKey], write)) _writes.remove(storageKey);
    }

    unawaited(write.then((_) => finished(), onError: (Object _) => finished()));
    return write;
  }
}
