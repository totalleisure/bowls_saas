import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'background_cache_contract.dart';

class DeviceBackgroundCache implements BackgroundByteCache {
  final String project;
  DeviceBackgroundCache(this.project);
  Future<File> _file(String slot, String extension) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(slot))
      throw ArgumentError('Invalid background cache slot');
    final root = await getApplicationSupportDirectory();
    final dir = Directory(
      '${root.path}/backgrounds_${Uri.parse(project).host}',
    );
    await dir.create(recursive: true);
    return File('${dir.path}/$slot.$extension');
  }

  @override
  Future<Uint8List?> read(String slot, String url) async {
    try {
      final metadata = await _file(slot, 'url');
      if (await metadata.readAsString() != url) return null;
      final file = await _file(slot, 'image');
      if (await file.length() > 8388608) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String slot, String url, Uint8List bytes) async {
    try {
      await (await _file(slot, 'image')).writeAsBytes(bytes, flush: true);
      await (await _file(slot, 'url')).writeAsString(url, flush: true);
    } catch (_) {
      /* Disk cache is optional; keep the in-memory image. */
    }
  }
}
