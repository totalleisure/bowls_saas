import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'video_downloads_base.dart';
import 'video_guides_repository.dart';

final VideoDownloads videoDownloads = NativeVideoDownloads();

/// App-private, environment-separated files. A completion record is written last.
class NativeVideoDownloads extends VideoDownloads {
  NativeVideoDownloads({this.directory, this.clientFactory});
  final Directory? directory;
  final http.Client Function()? clientFactory;
  final _saved = <String, SavedVideo>{};
  http.Client? _client;
  bool _cancelled = false;
  String? _activeKey, _error;
  double _progress = 0;
  @override
  bool get supported => true;
  @override
  String? get activeKey => _activeKey;
  @override
  String? get error => _error;
  @override
  double get progress => _progress;
  @override
  int get totalBytes => _saved.values.fold(0, (n, s) => n + s.bytes);
  @override
  int get savedCount => _saved.length;
  @override
  SavedVideo? saved(VideoGuideFormat format) => _saved[format.key];

  Future<Directory> _folder(VideoGuideFormat f) async {
    // Paths are based on the content-versioned filename, never a supplied folder.
    final host = f.video.host.replaceAll(RegExp(r'[^a-zA-Z0-9.-]'), '_');
    final name = f.video.pathSegments.last.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    if (f.video.scheme != 'https' ||
        host.isEmpty ||
        host == '.' ||
        host == '..' ||
        name.isEmpty ||
        name == '.' ||
        name == '..') {
      throw const FormatException('Invalid download address');
    }
    final root =
        directory ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/member_videos',
        );
    return Directory('${root.path}/$host/$name');
  }

  @override
  Future<void> refresh(Iterable<VideoGuideFormat> formats) async {
    for (final f in formats) {
      if (f.key == activeKey) continue;
      try {
        final d = await _folder(f);
        final marker = File('${d.path}/ready.json');
        final video = File('${d.path}/video.mp4');
        final captions = File('${d.path}/captions.vtt');
        final data = jsonDecode(await marker.readAsString()) as Map;
        final size = await video.length();
        if (data['source'] != f.key ||
            size != data['bytes'] ||
            size <= 0 ||
            (f.bytes > 0 && size != f.bytes) ||
            data['captions'] != f.captions?.toString() ||
            (f.captions != null &&
                (!await captions.exists() || await captions.length() == 0))) {
          throw const FormatException('Incomplete saved video');
        }
        _saved[f.key] = SavedVideo(
          video.uri,
          f.captions == null ? null : captions.uri,
          size,
        );
      } catch (_) {
        _saved.remove(f.key);
      }
    }
    notifyListeners();
  }

  Future<int> _transfer(
    Uri uri,
    File target, {
    int? expected,
    bool caption = false,
  }) async {
    final response = await _client!
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const HttpException('Download unavailable');
    }
    if (expected != null &&
        response.contentLength != null &&
        response.contentLength != expected) {
      throw const FormatException('Unexpected download length');
    }
    final sink = target.openWrite();
    var received = 0;
    var lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (_cancelled) throw const _Cancelled();
        received += chunk.length;
        if (received > (caption ? 2000000 : expected ?? 100000000)) {
          throw const FormatException('Download exceeds expected size');
        }
        sink.add(chunk);
        if (!caption &&
            DateTime.now().difference(lastUpdate).inMilliseconds >= 100) {
          _progress = expected == null
              ? 0
              : (received / expected).clamp(0, .99);
          lastUpdate = DateTime.now();
          notifyListeners();
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (_cancelled) throw const _Cancelled();
    if (received == 0 ||
        (expected != null && received != expected) ||
        (response.contentLength != null &&
            received != response.contentLength)) {
      throw const FormatException('Incomplete download');
    }
    if (caption &&
        !(await target.readAsString()).trimLeft().startsWith('WEBVTT')) {
      throw const FormatException('Invalid captions');
    }
    return received;
  }

  @override
  Future<void> download(VideoGuideFormat format) async {
    if (activeKey != null) throw StateError('Another video is downloading');
    if (saved(format) != null) return;
    _activeKey = format.key;
    _cancelled = false;
    _error = null;
    _progress = 0;
    notifyListeners();
    Directory? folder;
    bool complete = false;
    try {
      _client = clientFactory?.call() ?? http.Client();
      folder = await _folder(format);
      await folder.create(recursive: true);
      final marker = File('${folder.path}/ready.json');
      if (await marker.exists()) await marker.delete();
      final partial = File('${folder.path}/video.part');
      final bytes = await _transfer(
        format.video,
        partial,
        expected: format.bytes > 0 ? format.bytes : null,
      );
      final captionPart = File('${folder.path}/captions.part');
      if (format.captions != null) {
        await _transfer(format.captions!, captionPart, caption: true);
      }
      if (_cancelled) throw const _Cancelled();
      final video = File('${folder.path}/video.mp4');
      if (await video.exists()) await video.delete();
      await partial.rename(video.path);
      final captions = File('${folder.path}/captions.vtt');
      if (await captions.exists()) await captions.delete();
      if (format.captions != null) await captionPart.rename(captions.path);
      await marker.writeAsString(
        jsonEncode({
          'source': format.key,
          'bytes': bytes,
          'captions': format.captions?.toString(),
        }),
        flush: true,
      );
      _saved[format.key] = SavedVideo(
        video.uri,
        format.captions == null ? null : captions.uri,
        bytes,
      );
      complete = true;
      _progress = 1;
    } catch (_) {
      if (!_cancelled) {
        _error =
            'The download could not be completed. Check your connection and available device space, then try again.';
      }
    } finally {
      if (!complete && folder != null) {
        // Remove only this known App-private download folder, never other files.
        try {
          if (await folder.exists()) await folder.delete(recursive: true);
        } catch (_) {}
      }
      _client?.close();
      _client = null;
      _activeKey = null;
      notifyListeners();
    }
  }

  @override
  void cancel() {
    if (activeKey == null) return;
    _cancelled = true;
    _client?.close();
  }

  @override
  Future<void> remove(VideoGuideFormat format) async {
    if (activeKey == format.key) return;
    final folder = await _folder(format);
    if (await folder.exists()) await folder.delete(recursive: true);
    _saved.remove(format.key);
    notifyListeners();
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
