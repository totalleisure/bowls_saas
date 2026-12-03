import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/date_format.dart';
import 'background_cache.dart';
import 'background_cache_contract.dart';

class AppBackgroundDefinition {
  final Map<String, dynamic> data;
  AppBackgroundDefinition(this.data);
  String get id => data['id'].toString();
  bool get seasonal => data['is_seasonal'] == true;
  bool applies(int branding, String purpose, DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    final start = DateTime.tryParse(data['starts_on']?.toString() ?? '');
    final end = DateTime.tryParse(data['ends_on']?.toString() ?? '');
    return data['enabled'] == true &&
        (data['branding_set_no'] == null ||
            data['branding_set_no'] == branding) &&
        (data['purpose'] == 'both' || data['purpose'] == purpose) &&
        (start == null || !day.isBefore(start)) &&
        (end == null || !day.isAfter(end));
  }

  String path(String device) => data['${device}_path'].toString();
  int get priority => (data['priority'] as num?)?.toInt() ?? 0;
  String get version => '${data['revision']}_${data['updated_at']}';
}

class AppBackgroundService extends ChangeNotifier with WidgetsBindingObserver {
  static final instance = AppBackgroundService();
  AppBackgroundService({
    http.Client? client,
    BackgroundByteCache? cache,
    DateTime Function()? clock,
    Future<void> Function(Uint8List)? validate,
  }) : _http = client ?? http.Client(),
       _cache = cache,
       _clock = clock ?? (() => toClubTime(DateTime.now())),
       _validate = validate ?? validateImage;
  final http.Client _http;
  BackgroundByteCache? _cache;
  final DateTime Function() _clock;
  final Future<void> Function(Uint8List) _validate;
  Future<List<Map<String, dynamic>>> Function()? _fetch;
  SharedPreferences? _prefs;
  String _project = '', _prefsKey = '';
  bool enabled = false, _refreshing = false;
  int _configurationGeneration = 0;
  Timer? _timer;
  List<AppBackgroundDefinition> definitions = [];
  final _memory = <String, Uint8List>{};
  final _pending = <String, Future<void>>{};
  final _failedUntil = <String, DateTime>{};
  String? lastError;

  static Future<void> validateImage(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > 8388608)
      throw const FormatException('Invalid background size');
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 16);
    try {
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
  }

  // Select artwork for the current layout, not the hardware label. A phone
  // rotated sideways and a wide PC window both use the landscape image.
  static String deviceFor(Size size) => size.width > size.height
      ? 'pc' : size.shortestSide >= 600 ? 'tablet' : 'phone';

  Future<void> start({
    required String projectUrl,
    required Future<List<Map<String, dynamic>>> Function() fetchConfiguration,
    bool poll = true,
  }) async {
    _project = projectUrl;
    _prefsKey = 'remote_backgrounds_${Uri.parse(projectUrl).host}';
    _cache ??= DeviceBackgroundCache(projectUrl);
    _fetch = fetchConfiguration;
    enabled = true;
    if (poll) {
      WidgetsBinding.instance.addObserver(this);
      _timer = Timer.periodic(
        const Duration(minutes: 5),
        (_) => unawaited(refresh()),
      );
    }
    try {
      _prefs = await SharedPreferences.getInstance();
      final saved = _prefs!.getString(_prefsKey);
      if (saved != null)
        _accept(List<Map<String, dynamic>>.from(jsonDecode(saved) as List));
    } catch (_) {
      /* Cache unavailable; built-in artwork remains usable. */
    }
    await refresh();
  }

  void _accept(List<Map<String, dynamic>> rows) {
    definitions = rows
        .where(
          (row) => ['phone', 'tablet', 'pc'].every((d) {
            final path = row['${d}_path'];
            return path is String &&
                RegExp(
                  r'^[A-Za-z0-9][A-Za-z0-9_./-]*\.(png|jpg|jpeg|webp)$',
                ).hasMatch(path) &&
                !path.contains('..');
          }),
        )
        .map(AppBackgroundDefinition.new)
        .toList();
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!enabled || _refreshing || _fetch == null) return;
    _refreshing = true;
    final generation = _configurationGeneration;
    try {
      final rows = await _fetch!().timeout(const Duration(seconds: 5));
      if (generation != _configurationGeneration) return;
      _accept(rows);
      lastError = null;
      await _prefs?.setString(_prefsKey, jsonEncode(rows));
    } catch (e) {
      lastError = e.toString();
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  /// Apply the database-confirmed editor result immediately. A refresh started
  /// before this save must not restore its older configuration afterwards.
  Future<void> applySavedDefinition(Map<String, dynamic> saved) async {
    _configurationGeneration++;
    final rows = [
      for (final definition in definitions)
        if (definition.id != saved['id'].toString()) definition.data,
      if (saved['enabled'] == true) saved,
    ];
    _accept(rows);
    try {
      await _prefs?.setString(_prefsKey, jsonEncode(rows));
    } catch (_) {
      // The active screen still uses the confirmed setting if caching fails.
    }
  }

  AppBackgroundDefinition? choose(int branding, String purpose) {
    final rows = definitions
        // Seasonal campaigns must never replace the organisation's sign-in artwork.
        .where((d) =>
            !(purpose == 'auth' && d.seasonal) &&
            d.applies(branding, purpose, _clock()))
        .toList();
    rows.sort((a, b) {
      final p = b.priority.compareTo(a.priority);
      if (p != 0) return p;
      final specific = (b.data['branding_set_no'] != null ? 1 : 0).compareTo(
        a.data['branding_set_no'] != null ? 1 : 0,
      );
      return specific != 0 ? specific : a.id.compareTo(b.id);
    });
    return rows.firstOrNull;
  }

  String url(AppBackgroundDefinition d, String device) =>
      '$_project/storage/v1/object/public/app-backgrounds/${d.path(device).split('/').map(Uri.encodeComponent).join('/')}?v=${Uri.encodeQueryComponent(d.version)}';
  Uint8List? bytesFor(AppBackgroundDefinition d, String device) =>
      _memory[url(d, device)];
  // Keep the active artwork visible while its newly requested size loads.
  // Only borrow another size from this exact definition and revision.
  Uint8List? availableBytesFor(AppBackgroundDefinition d, String device) =>
      bytesFor(d, device) ??
      bytesFor(d, 'pc') ??
      bytesFor(d, 'tablet') ??
      bytesFor(d, 'phone');
  Future<void> ensureImage(AppBackgroundDefinition d, String device) {
    final source = url(d, device);
    if (_memory.containsKey(source) ||
        (_failedUntil[source]?.isAfter(_clock()) ?? false))
      return Future.value();
    return _pending.putIfAbsent(
      source,
      () => _load(d, device, source).whenComplete(() {
        _pending.remove(source);
      }),
    );
  }

  Future<void> _load(
    AppBackgroundDefinition d,
    String device,
    String source,
  ) async {
    final slot = '${d.id}_$device';
    try {
      Uint8List? bytes = await _cache!.read(slot, source);
      if (bytes != null) {
        try {
          await _validate(bytes);
        } catch (_) {
          bytes = null;
        }
      }
      if (bytes == null) {
        final response = await _http
            .get(Uri.parse(source))
            .timeout(const Duration(seconds: 12));
        if (response.statusCode != 200 ||
            !(response.headers['content-type'] ?? '').startsWith('image/'))
          throw const FormatException('Background not available');
        bytes = response.bodyBytes;
        await _validate(bytes);
        await _cache!.write(slot, source, bytes);
      }
      _memory[source] = bytes;
      _failedUntil.remove(source);
      notifyListeners();
    } catch (e) {
      lastError = e.toString();
      _failedUntil[source] = _clock().add(const Duration(minutes: 5));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (enabled) WidgetsBinding.instance.removeObserver(this);
    _http.close();
    super.dispose();
  }
}

class AppBackgroundScope extends InheritedNotifier<AppBackgroundService> {
  AppBackgroundScope({super.key, required super.child})
    : super(notifier: AppBackgroundService.instance);
}

AppBackgroundDefinition? activeBackground(
  BuildContext context,
  String fallbackAsset,
) {
  context.dependOnInheritedWidgetOfExactType<AppBackgroundScope>();
  final service = AppBackgroundService.instance;
  if (!service.enabled) return null;
  final branding =
      int.tryParse(
        RegExp(r'_([0-9]+)\.png$').firstMatch(fallbackAsset)?.group(1) ?? '0',
      ) ??
      0;
  return service.choose(
    branding,
    fallbackAsset.contains('/auth_bg_') ? 'auth' : 'blank',
  );
}

ImageProvider appBackgroundProvider(
  BuildContext context,
  String fallbackAsset,
) {
  final definition = activeBackground(context, fallbackAsset);
  if (definition == null) return AssetImage(fallbackAsset);
  final service = AppBackgroundService.instance;
  final device = AppBackgroundService.deviceFor(MediaQuery.sizeOf(context));
  final bytes = service.bytesFor(definition, device);
  if (bytes != null) return MemoryImage(bytes);
  unawaited(service.ensureImage(definition, device));
  final existing = service.availableBytesFor(definition, device);
  if (existing != null) return MemoryImage(existing);
  return AssetImage(fallbackAsset);
}

String builtinBackgroundForSize(Size size, {required int branding, bool auth = false}) {
 final device = AppBackgroundService.deviceFor(size);
 return 'assets/images/${auth ? 'auth' : 'blank'}_bg_${device == 'pc' ? 'desktop' : device}_$branding.png';
}
