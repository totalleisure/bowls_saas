import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'video_guides_repository.dart';
import 'video_downloads.dart';
import 'video_playback_end.dart';
import 'video_playback_checkpoint.dart';
import 'video_guide_controls.dart';

class VideoGuidePlayerScreen extends StatefulWidget {
  const VideoGuidePlayerScreen({
    super.key,
    required this.guide,
    this.downloads,
  });
  final VideoGuide guide;
  final VideoDownloads? downloads;
  @override
  State<VideoGuidePlayerScreen> createState() => _VideoGuidePlayerScreenState();
}

class _VideoGuidePlayerScreenState extends State<VideoGuidePlayerScreen>
    with WidgetsBindingObserver {
  Player? _player;
  VideoController? _controller;
  StreamSubscription<String>? _errors;
  StreamSubscription<bool>? _buffering;
  Timer? _bufferingTimeout;
  final _videoKey = GlobalKey<VideoState>();
  final _viewRevision = ValueNotifier<int>(0);
  Route<void>? _fullscreenRoute;
  Future<void>? _fullscreenTask;
  bool _fullscreen = false, _finishing = false;
  bool _loading = true, _failed = false, _captions = true;
  bool _captionFailed = false;
  late final VideoDownloads _downloads = widget.downloads ?? videoDownloads;
  VideoGuideFormat? _requestedFormat, _currentFormat;
  SavedVideo? _currentSaved;
  bool _switching = false, _foreground = true;
  VideoGuideFormat get _format =>
      _currentFormat ?? _requestedFormat ?? widget.guide.availableFormats.first;

  void _update(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    _viewRevision.value++;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      MediaKit.ensureInitialized();
      _player = Player();
      _controller = VideoController(_player!);
      _errors = _player!.stream.error.listen((message) {
        debugPrint(
          "Video guide playback error: $message (duration=${_player!.state.duration}, playing=${_player!.state.playing})",
        );
        // libmpv also reports a closed/retried HTTP connection on its error
        // stream while a prepared video is still playing. Let it recover;
        // genuine load/decoder errors and a sustained buffering stall fail below.
        if (message.trimLeft().startsWith('tcp:') &&
            _player!.state.duration > Duration.zero) {
          return;
        }
        if (mounted) {
          _update(() {
            _failed = true;
            _loading = false;
          });
        }
      });
      _buffering = _player!.stream.buffering.listen((buffering) {
        _bufferingTimeout?.cancel();
        if (buffering) {
          _bufferingTimeout = Timer(const Duration(seconds: 20), () {
            if (mounted && _player!.state.playing && _player!.state.buffering) {
              _update(() {
                _failed = true;
                _loading = false;
              });
            }
          });
        }
      });
    } catch (_) {
      _failed = true;
      _loading = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final next = widget.guide.playbackFormatForOrientation(
      portrait: portrait,
      isDownloaded: (f) => _downloads.saved(f) != null,
    );
    if (_requestedFormat?.key == next.key) return;
    _requestedFormat = next;
    unawaited(_open());
  }

  Future<void> _open() async {
    if (_player == null || _switching || _requestedFormat == null) return;
    _switching = true;
    final checkpoint = VideoPlaybackCheckpoint.capture(_player!);
    final captionsWereEnabled = _captions;
    _update(() {
      _loading = true;
      _failed = false;
    });
    try {
      // Serialize source changes: rapid rotations cannot leave an older open
      // racing a newer one or reset the original playback position to zero.
      while (mounted) {
        final next = _requestedFormat!;
        final saved = _downloads.saved(next);
        _currentFormat = next;
        _currentSaved = saved;
        _captionFailed = false;
        await _player!
            .open(Media((saved?.video ?? next.video).toString()), play: false)
            .timeout(const Duration(seconds: 30));
        await VideoPlaybackCheckpoint.waitForReady(_player!);
        if (!mounted) return;
        final captions = saved == null ? next.captions : saved.captions;
        if (captions != null) {
          try {
            await _player!
                .setSubtitleTrack(
                  SubtitleTrack.uri(
                    captions.toString(),
                    title: 'English',
                    language: 'en',
                  ),
                )
                .timeout(const Duration(seconds: 10));
          } catch (_) {
            _captionFailed = true;
          }
        }
        if (!mounted) return;
        if (_requestedFormat!.key != next.key) continue;
        final limit = Duration(seconds: next.seconds);
        await checkpoint.restorePosition(_player!, limit: limit);
        if (!mounted) return;
        if (_requestedFormat!.key != next.key) continue;
        _captions = captions != null && !_captionFailed && captionsWereEnabled;
        await checkpoint.resume(_player!, foreground: _foreground);
        break;
      }
      if (mounted) {
        _update(() {
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        _update(() {
          _failed = true;
          _loading = false;
        });
      }
    } finally {
      _switching = false;
      if (mounted && _requestedFormat?.key != _currentFormat?.key) {
        unawaited(_open());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) unawaited(_player?.pause());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bufferingTimeout?.cancel();
    unawaited(_buffering?.cancel());
    unawaited(_errors?.cancel());
    unawaited(_player?.dispose());
    _viewRevision.dispose();
    super.dispose();
  }

  Future<void> _nativeFullscreen(bool enter) async {
    // Keep device rotation available on phones; the package default locks
    // landscape on entry, which is unsuitable for the portrait guide videos.
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      await SystemChrome.setEnabledSystemUIMode(
        enter ? SystemUiMode.immersiveSticky : SystemUiMode.manual,
        overlays: enter ? [] : SystemUiOverlay.values,
      );
    } else if (enter) {
      await defaultEnterNativeFullscreen();
    } else {
      await defaultExitNativeFullscreen();
    }
  }

  Future<void> _enterFullscreen() {
    if (_fullscreenTask != null) return _fullscreenTask!;
    return _fullscreenTask = _showFullscreen().whenComplete(
      () => _fullscreenTask = null,
    );
  }

  Future<void> _showFullscreen() async {
    var entered = false;
    _update(() => _fullscreen = true);
    try {
      // Only one texture view is mounted. The Player and its position remain
      // alive while the view moves into or out of the full-screen route.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _finishing) return;
      await _nativeFullscreen(true);
      entered = true;
      if (!mounted || _finishing) return;
      final route = PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'video-guide-fullscreen'),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).maybePop(),
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              backgroundColor: Colors.black,
              body: SafeArea(
                child: ValueListenableBuilder<int>(
                  valueListenable: _viewRevision,
                  builder: (context, _, _) => _playbackArea(
                    fullscreen: true,
                    onFullscreen: () async {
                      await Navigator.of(context).maybePop();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      _fullscreenRoute = route;
      await Navigator.of(context).push(route);
      await route.completed;
    } finally {
      _fullscreenRoute = null;
      if (entered) await _nativeFullscreen(false);
      if (mounted) _update(() => _fullscreen = false);
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    final navigator = Navigator.of(context);
    final playerRoute = ModalRoute.of(context);
    if (playerRoute == null || !playerRoute.isActive) return;
    final task = _fullscreenTask;
    if (task != null) {
      final route = _fullscreenRoute;
      if (route != null && route.isActive) {
        navigator.popUntil((candidate) => identical(candidate, route));
        navigator.pop();
      }
      await task;
    }
    if (mounted && playerRoute.isActive) {
      navigator.popUntil((candidate) => identical(candidate, playerRoute));
      navigator.pop(VideoPlaybackResult.completed);
    }
  }

  Widget _error() => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.wifi_off, size: 36, color: Colors.white),
          const SizedBox(height: 12),
          Text(
            _currentSaved == null
                ? 'The video could not be loaded. Check your internet connection and try again.'
                : 'The saved video could not be played. Go back and remove the download, then download it again when you are online.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          if (_player != null)
            TextButton(onPressed: _open, child: const Text('Try again')),
        ],
      ),
    ),
  );

  Widget _playbackArea({
    required bool fullscreen,
    required Future<void> Function() onFullscreen,
  }) {
    return VideoGuidePlaybackLayout(
      video: _failed
          ? _error()
          : _controller == null
          ? const Center(child: CircularProgressIndicator())
          : Video(
              key: _videoKey,
              controller: _controller!,
              controls: null,
              subtitleViewConfiguration: SubtitleViewConfiguration(
                visible: _captions,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                style: const TextStyle(
                  fontSize: 20,
                  height: 1.25,
                  color: Colors.white,
                  backgroundColor: Color(0xb3000000),
                ),
              ),
            ),
      controls: _player == null
          ? const SizedBox.shrink()
          : VideoGuideControls(
              player: _player!,
              preparing: _loading || _failed,
              downloaded: _currentSaved != null,
              fullscreen: fullscreen,
              onFullscreen: onFullscreen,
              captionsAvailable: _format.captions != null,
              captionsEnabled: _captions,
              captionsFailed: _captionFailed,
              onCaptions: (value) => _update(() => _captions = value),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => VideoPlaybackEnd(
    completed: _player?.stream.completed ?? const Stream<bool>.empty(),
    enabled: () => mounted && !_loading && !_switching && !_failed,
    onCompleted: _finish,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.guide.title)),
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _fullscreen
            ? const SizedBox.expand()
            : _playbackArea(fullscreen: false, onFullscreen: _enterFullscreen),
      ),
    ),
  );
}
