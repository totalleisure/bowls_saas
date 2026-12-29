import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import '../../secrets.dart';

const bookingVideoGuideId = 'book-a-rink';

class VideoGuideFormat {
  const VideoGuideFormat({
    required this.name,
    required this.video,
    required this.poster,
    this.captions,
    required this.seconds,
    this.bytes = 0,
  });
  final String name;
  final Uri video, poster;
  final Uri? captions;
  final int seconds, bytes;
  String get label => name == 'portrait' ? 'Portrait' : 'Landscape';
  String get sizeLabel =>
      bytes > 0 ? '${(bytes / 1000000).toStringAsFixed(1)} MB' : '';
  String get key => video.toString();
}

class VideoGuide {
  const VideoGuide({
    required this.id,
    required this.title,
    required this.description,
    required this.durationSeconds,
    required this.video,
    required this.captions,
    required this.poster,
    this.category = 'Video guides',
    this.number = 0,
    this.formats = const [],
  });
  final String id, title, description;
  final int durationSeconds;
  final Uri video, captions, poster;
  final String category;
  final int number;
  final List<VideoGuideFormat> formats;
  List<VideoGuideFormat> get availableFormats => formats.isNotEmpty
      ? formats
      : [
          VideoGuideFormat(
            name: 'landscape',
            video: video,
            poster: poster,
            captions: captions,
            seconds: durationSeconds,
          ),
        ];
  VideoGuideFormat formatForOrientation({required bool portrait}) =>
      availableFormats.firstWhere(
        (f) => f.name == (portrait ? 'portrait' : 'landscape'),
        orElse: () => availableFormats.first,
      );

  /// Keep an existing local copy usable when rotating without internet.
  VideoGuideFormat playbackFormatForOrientation({
    required bool portrait,
    required bool Function(VideoGuideFormat) isDownloaded,
  }) {
    final preferred = formatForOrientation(portrait: portrait);
    if (isDownloaded(preferred)) return preferred;
    return availableFormats.firstWhere(isDownloaded, orElse: () => preferred);
  }

  String get durationLabel =>
      '${durationSeconds ~/ 60}:${(durationSeconds % 60).toString().padLeft(2, '0')}';
}

/// The catalogue and all media follow the current app's environment.
/// The bundled catalogue keeps browsing available offline without cross-environment URLs.
class VideoGuidesRepository {
  VideoGuidesRepository({Uri? baseUri, http.Client? client})
    : _bundled = baseUri == null && client == null,
      baseUri =
          baseUri ??
          Uri.parse(
            '${Secrets.supabaseUrl}/storage/v1/object/public/video-guides/',
          ),
      _client = client;
  final Uri baseUri;
  final http.Client? _client;
  final bool _bundled;

  Uri _media(Object? path) {
    if (path is! String || path.isEmpty) {
      throw const FormatException('Missing media path');
    }
    final relative = Uri.parse(path);
    if (relative.hasScheme ||
        relative.hasAuthority ||
        relative.hasQuery ||
        relative.hasFragment ||
        path.startsWith('/') ||
        path.contains('\\') ||
        relative.pathSegments.any((part) => part == '..' || part == '.')) {
      throw const FormatException('Invalid media path');
    }
    return baseUri.resolveUri(relative);
  }

  Future<List<VideoGuide>> load() async {
    // Ship the small catalogue with the App so the list works without internet.
    // Media paths still resolve only against this App's environment.
    if (_bundled) {
      return parse(
        await rootBundle.loadString('assets/video-guides/catalog.json'),
      );
    }
    final client = _client ?? http.Client();
    try {
      final response = await client
          .get(
            baseUri.resolve('catalog.json'),
            headers: const {'Cache-Control': 'no-cache'},
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('Video guides unavailable');
      }
      return parse(utf8.decode(response.bodyBytes));
    } finally {
      if (_client == null) client.close();
    }
  }

  List<VideoGuide> parse(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    if (json['version'] != 1) {
      throw const FormatException('Unsupported catalogue');
    }
    final ids = <String>{};
    return (json['guides'] as List)
        .map((value) {
          final row = value as Map<String, dynamic>;
          final id = row['id'] as String;
          final title = row['title'] as String;
          final formats = <VideoGuideFormat>[];
          if (row['formats'] is Map) {
            for (final entry in (row['formats'] as Map).entries) {
              if (!['landscape', 'portrait'].contains(entry.key)) {
                throw const FormatException('Unsupported video format');
              }
              final f = entry.value as Map;
              final bytes = f['bytes'] as int;
              final seconds = (f['seconds'] as num).ceil();
              if (bytes <= 0 || bytes > 100000000 || seconds <= 0) {
                throw const FormatException('Invalid video size or duration');
              }
              formats.add(
                VideoGuideFormat(
                  name: entry.key as String,
                  video: _media(f['path']),
                  poster: _media(f['poster_path']),
                  captions: f['caption_path'] == null
                      ? null
                      : _media(f['caption_path']),
                  seconds: seconds,
                  bytes: bytes,
                ),
              );
            }
            if (formats.isEmpty) throw const FormatException('Missing formats');
          }
          final duration = formats.isEmpty
              ? row['duration_seconds'] as int
              : formats.first.seconds;
          if (id.isEmpty || title.isEmpty || duration <= 0 || !ids.add(id)) {
            throw const FormatException('Invalid guide');
          }
          return VideoGuide(
            id: id,
            title: title,
            description: row['description'] as String,
            durationSeconds: duration,
            category: row['category'] as String? ?? 'Video guides',
            number: row['number'] as int? ?? 0,
            formats: List.unmodifiable(formats),
            video: formats.isEmpty
                ? _media(row['video_path'])
                : formats.first.video,
            captions: formats.isEmpty
                ? _media(row['caption_path'])
                : formats.first.captions ?? Uri(),
            poster: formats.isEmpty
                ? _media(row['poster_path'])
                : formats.first.poster,
          );
        })
        .toList(growable: false);
  }
}
