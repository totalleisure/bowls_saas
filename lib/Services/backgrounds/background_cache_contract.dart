import 'dart:typed_data';

abstract class BackgroundByteCache {
  Future<Uint8List?> read(String slot, String url);
  Future<void> write(String slot, String url, Uint8List bytes);
}
