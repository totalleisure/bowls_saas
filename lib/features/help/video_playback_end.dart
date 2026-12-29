import 'dart:async';
import 'package:flutter/widgets.dart';

enum VideoPlaybackResult { completed }

/// Ignore completion notifications caused by replacing a source on rotation.
class VideoPlaybackEnd extends StatefulWidget {
  const VideoPlaybackEnd({
    super.key,
    required this.completed,
    required this.enabled,
    required this.onCompleted,
    required this.child,
  });
  final Stream<bool> completed;
  final bool Function() enabled;
  final Future<void> Function() onCompleted;
  final Widget child;
  @override
  State<VideoPlaybackEnd> createState() => _VideoPlaybackEndState();
}

class _VideoPlaybackEndState extends State<VideoPlaybackEnd> {
  StreamSubscription<bool>? _subscription;
  bool _handled = false;
  void _listen() {
    _subscription = widget.completed.listen((completed) {
      if (!completed || _handled || !widget.enabled()) return;
      _handled = true;
      unawaited(widget.onCompleted());
    });
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant VideoPlaybackEnd oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.completed != widget.completed) {
      unawaited(_subscription?.cancel());
      _handled = false;
      _listen();
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
