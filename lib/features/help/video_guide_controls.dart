import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Visible controls for both embedded and full-screen playback; no hover timer.
class VideoGuideControls extends StatefulWidget {
  const VideoGuideControls({
    super.key,
    required this.player,
    required this.preparing,
    required this.downloaded,
    required this.fullscreen,
    required this.onFullscreen,
    this.captionsAvailable = false,
    this.captionsEnabled = false,
    this.captionsFailed = false,
    this.onCaptions,
  });
  final Player player;
  final bool preparing, downloaded, fullscreen;
  final Future<void> Function() onFullscreen;
  final bool captionsAvailable, captionsEnabled, captionsFailed;
  final ValueChanged<bool>? onCaptions;
  @override
  State<VideoGuideControls> createState() => _VideoGuideControlsState();
}

class _VideoGuideControlsState extends State<VideoGuideControls> {
  final _subscriptions = <StreamSubscription<dynamic>>[];
  late Duration _position = widget.player.state.position;
  late Duration _duration = widget.player.state.duration;
  late bool _playing = widget.player.state.playing;
  late bool _buffering = widget.player.state.buffering;
  late double _volume = widget.player.state.volume;
  double _previousVolume = 100;
  double? _seeking;

  @override
  void initState() {
    super.initState();
    _subscriptions.addAll([
      widget.player.stream.position.listen((v) {
        if (mounted) setState(() => _position = v);
      }),
      widget.player.stream.duration.listen((v) {
        if (mounted) setState(() => _duration = v);
      }),
      widget.player.stream.playing.listen((v) {
        if (mounted) setState(() => _playing = v);
      }),
      widget.player.stream.buffering.listen((v) {
        if (mounted) setState(() => _buffering = v);
      }),
      widget.player.stream.volume.listen((v) {
        if (mounted) setState(() => _volume = v);
      }),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'That playback action could not be completed. Please try again.',
            ),
          ),
        );
      }
    }
  }

  void _jump(int seconds) => unawaited(
    _act(
      () => widget.player.seek(
        Duration(
          milliseconds: (_position.inMilliseconds + seconds * 1000).clamp(
            0,
            _duration.inMilliseconds,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => VideoGuideControlBar(
    preparing: widget.preparing,
    downloaded: widget.downloaded,
    buffering: _buffering,
    playing: _playing,
    fullscreen: widget.fullscreen,
    captionsAvailable: widget.captionsAvailable,
    captionsEnabled: widget.captionsEnabled,
    captionsFailed: widget.captionsFailed,
    onCaptions: widget.onCaptions,
    position: Duration(
      milliseconds: (_seeking ?? _position.inMilliseconds.toDouble()).round(),
    ),
    duration: _duration,
    muted: _volume <= 0,
    onPlayPause: widget.preparing || _duration == Duration.zero
        ? null
        : () => unawaited(_act(() => widget.player.playOrPause())),
    onBack: widget.preparing || _duration == Duration.zero
        ? null
        : () => _jump(-10),
    onForward: widget.preparing || _duration == Duration.zero
        ? null
        : () => _jump(10),
    onFullscreen: () => unawaited(_act(widget.onFullscreen)),
    onMute: () => unawaited(
      _act(() async {
        if (_volume > 0) {
          _previousVolume = _volume;
          await widget.player.setVolume(0);
        } else {
          await widget.player.setVolume(_previousVolume);
        }
      }),
    ),
    onSeekChanged: widget.preparing || _duration == Duration.zero
        ? null
        : (v) => setState(() => _seeking = v),
    onSeekEnd: widget.preparing || _duration == Duration.zero
        ? null
        : (v) {
            setState(() => _seeking = null);
            unawaited(
              _act(() => widget.player.seek(Duration(milliseconds: v.round()))),
            );
          },
  );
}

class VideoGuideControlBar extends StatelessWidget {
  const VideoGuideControlBar({
    super.key,
    required this.preparing,
    required this.downloaded,
    required this.buffering,
    required this.playing,
    required this.position,
    required this.duration,
    required this.muted,
    required this.fullscreen,
    this.onPlayPause,
    this.onBack,
    this.onForward,
    this.onMute,
    this.onFullscreen,
    this.onSeekChanged,
    this.onSeekEnd,
    this.captionsAvailable = false,
    this.captionsEnabled = false,
    this.captionsFailed = false,
    this.onCaptions,
  });
  final bool preparing, downloaded, buffering, playing, muted, fullscreen;
  final Duration position, duration;
  final VoidCallback? onPlayPause, onBack, onForward, onMute, onFullscreen;
  final ValueChanged<double>? onSeekChanged, onSeekEnd;
  final bool captionsAvailable, captionsEnabled, captionsFailed;
  final ValueChanged<bool>? onCaptions;

  String get status {
    if (preparing) {
      return downloaded ? 'Opening downloaded video…' : 'Preparing video…';
    }
    if (buffering && playing) {
      return downloaded ? 'Reading downloaded video…' : 'Buffering video…';
    }
    if (playing) {
      return downloaded ? 'Playing downloaded video' : 'Playing online';
    }
    return position > Duration.zero
        ? 'Paused — press Play to continue'
        : 'Ready to play — press Play';
  }

  String _time(Duration d) =>
      '${d.inSeconds ~/ 60}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final max = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    Widget button(
      String tooltip,
      IconData icon,
      VoidCallback? action, {
      bool primary = false,
    }) => SizedBox(
      width: primary ? 44 : 40,
      height: 44,
      child: IconButton(
        key: primary ? const Key('video-play-pause') : null,
        tooltip: tooltip,
        icon: Icon(icon),
        iconSize: primary ? 30 : 22,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        color: Colors.white,
        disabledColor: Colors.white38,
        onPressed: action,
      ),
    );
    return Material(
      color: const Color(0xff191919),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (preparing || (buffering && playing))
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    status,
                    maxLines: 2,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${_time(position)} / ${_time(duration)}',
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ],
            ),
            Row(
              children: [
                button('Back 10 seconds', Icons.replay_10, onBack),
                button(
                  playing ? 'Pause' : 'Play',
                  playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
                  onPlayPause,
                  primary: true,
                ),
                button('Forward 10 seconds', Icons.forward_10, onForward),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                    ),
                    child: Slider(
                      key: const Key('video-seek'),
                      min: 0,
                      max: max,
                      value: position.inMilliseconds.toDouble().clamp(0, max),
                      label: _time(position),
                      activeColor: const Color(0xffcbb6f0),
                      inactiveColor: Colors.white38,
                      onChanged: onSeekChanged,
                      onChangeEnd: onSeekEnd,
                    ),
                  ),
                ),
                SizedBox(
                  width: 40,
                  height: 44,
                  child: PopupMenuButton<String>(
                    tooltip: 'More controls',
                    icon: const Icon(
                      Icons.more_vert,
                      color: Colors.white,
                      size: 22,
                    ),
                    padding: EdgeInsets.zero,
                    onSelected: (value) {
                      if (value == 'sound') onMute?.call();
                      if (value == 'captions')
                        onCaptions?.call(!captionsEnabled);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'sound',
                        enabled: onMute != null,
                        child: Text(muted ? 'Unmute video' : 'Mute video'),
                      ),
                      if (captionsAvailable)
                        CheckedPopupMenuItem(
                          value: 'captions',
                          checked: captionsEnabled,
                          enabled: onCaptions != null,
                          child: const Text('English captions'),
                        ),
                      if (captionsFailed)
                        const PopupMenuItem(
                          enabled: false,
                          child: Text('Captions could not be loaded'),
                        ),
                    ],
                  ),
                ),
                button(
                  fullscreen ? 'Exit full screen' : 'Full screen',
                  fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                  onFullscreen,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Reserve separate space for controls so they never cover any of the picture.
class VideoGuidePlaybackLayout extends StatelessWidget {
  const VideoGuidePlaybackLayout({
    super.key,
    required this.video,
    required this.controls,
  });
  final Widget video, controls;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SizedBox(key: const Key('video-picture-area'), child: video),
        ),
        SizedBox(key: const Key('video-controls-area'), child: controls),
      ],
    ),
  );
}
