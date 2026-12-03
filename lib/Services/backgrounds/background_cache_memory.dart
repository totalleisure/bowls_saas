import 'dart:typed_data';
import 'background_cache_contract.dart';

class DeviceBackgroundCache implements BackgroundByteCache {
  final _values = <String, (String, Uint8List)>{};
  DeviceBackgroundCache(String project);
  @override
  Future<Uint8List?> read(String slot, String url) async =>
      _values[slot]?.$1 == url ? _values[slot]?.$2 : null;
  @override
  Future<void> write(String slot, String url, Uint8List bytes) async {
    _values[slot] = (url, bytes);
  }
}
