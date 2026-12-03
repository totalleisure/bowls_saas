import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

final clubUsageObserver = RouteObserver<ModalRoute<void>>();

/// One visit per Club/account per process. Token refresh and widget rebuilds
/// do not create visits. Returns from another page do count as screen views.
class ClubUsage {
  static final _visited = <String>{};
  static Future<Map<String, dynamic>>? _revision;
  static Future<Map<String, dynamic>> _loadRevision() async {
    final prefs = await SharedPreferences.getInstance();
    var installation = prefs.getString('club_usage_installation_id');
    if (installation == null) {
      installation = const Uuid().v4();
      await prefs.setString('club_usage_installation_id', installation);
    }
    String? version, build;
    try {
      final info = await PackageInfo.fromPlatform();
      if (RegExp(r'^[0-9A-Za-z.+_-]{1,40}$').hasMatch(info.version)) {
        version = info.version;
      }
      if (RegExp(r'^[0-9]{1,9}$').hasMatch(info.buildNumber) &&
          (int.tryParse(info.buildNumber) ?? 0) > 0) {
        build = info.buildNumber;
      }
    } catch (_) {
      // Missing platform information is Unknown, never an invented revision.
    }
    return {
      'p_app_version': version,
      'p_app_build': build,
      'p_installation_id': installation,
    };
  }

  static String get platform => kIsWeb
      ? 'Web'
      : switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'iOS',
          TargetPlatform.android => 'Android',
          TargetPlatform.windows => 'Windows',
          TargetPlatform.macOS => 'macOS',
          TargetPlatform.linux => 'Linux',
          TargetPlatform.fuchsia => 'Linux',
        };
  static Future<void> screen(String clubId, String screen) async {
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      if (user == null) return;
      Map<String, dynamic>? revision;
      try {
        revision = await (_revision ??= _loadRevision());
      } catch (_) {
        _revision = null;
      }
      if (client.auth.currentUser?.id != user.id) return;
      final visitKey = '${user.id}:$clubId';
      Future<void> send(String kind) async {
        await client
            .rpc(
              revision == null
                  ? 'record_club_usage'
                  : 'record_club_usage_revision',
              params: {
                'p_club_id': clubId,
                'p_event_id': const Uuid().v4(),
                'p_kind': kind,
                'p_screen': screen,
                'p_platform': platform,
                ...?revision,
              },
            )
            .timeout(const Duration(seconds: 8));
      }

      if (_visited.add(visitKey)) {
        try {
          await send('app_visit');
        } catch (_) {
          _visited.remove(visitKey);
        }
      }
      await send('screen_view');
    } catch (_) {
      // Reporting must never stop members using the App, including offline.
    }
  }
}

mixin ClubScreenTracking<T extends StatefulWidget> on State<T>
    implements RouteAware {
  String get usageClubId;
  String get usageScreen;
  ModalRoute<void>? _usageRoute;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _usageRoute) {
      clubUsageObserver.unsubscribe(this);
      _usageRoute = route;
      if (route != null) clubUsageObserver.subscribe(this, route);
    }
  }

  @override
  void didPush() => unawaited(ClubUsage.screen(usageClubId, usageScreen));
  @override
  void didPopNext() => unawaited(ClubUsage.screen(usageClubId, usageScreen));
  @override
  void didPop() {}
  @override
  void didPushNext() {}
  @override
  void dispose() {
    clubUsageObserver.unsubscribe(this);
    super.dispose();
  }
}
