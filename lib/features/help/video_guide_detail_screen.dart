import 'package:flutter/material.dart';
import 'video_guides_repository.dart';
import 'video_downloads.dart';
import 'video_guide_player_screen.dart';
import 'video_playback_end.dart';

typedef VideoGuidePlayerBuilder =
    Widget Function(
      BuildContext context,
      VideoGuide guide,
      VideoDownloads downloads,
    );

class VideoGuideDetailScreen extends StatefulWidget {
  const VideoGuideDetailScreen({
    super.key,
    required this.guide,
    required this.downloads,
    this.onFinished,
    this.playerBuilder,
  });
  final VideoGuide guide;
  final VideoDownloads downloads;
  final VoidCallback? onFinished;
  final VideoGuidePlayerBuilder? playerBuilder;
  @override
  State<VideoGuideDetailScreen> createState() => _VideoGuideDetailScreenState();
}

class _VideoGuideDetailScreenState extends State<VideoGuideDetailScreen> {
  Future<void> _play() async {
    final result = await Navigator.of(context).push<VideoPlaybackResult>(
      MaterialPageRoute<VideoPlaybackResult>(
        builder: (context) =>
            widget.playerBuilder?.call(
              context,
              widget.guide,
              widget.downloads,
            ) ??
            VideoGuidePlayerScreen(
              guide: widget.guide,
              downloads: widget.downloads,
            ),
      ),
    );
    if (!mounted || result != VideoPlaybackResult.completed) return;
    if (widget.onFinished != null) {
      widget.onFinished!();
    } else {
      Navigator.of(context).pop(VideoPlaybackResult.completed);
    }
  }

  Future<void> _remove(VideoGuideFormat selected) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove downloaded video?'),
        content: Text(
          'Remove the ${selected.label.toLowerCase()} copy from this device? You can still watch online or download it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep video'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove download'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await widget.downloads.remove(selected);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The download could not be removed. Please try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.guide.title)),
    backgroundColor: const Color(0xfffaf7ff),
    body: ListenableBuilder(
      listenable: widget.downloads,
      builder: (context, _) {
        final downloads = widget.downloads;
        final portrait =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        final format = widget.guide.formatForOrientation(portrait: portrait);
        final playback = widget.guide.playbackFormatForOrientation(
          portrait: portrait,
          isDownloaded: (f) => downloads.saved(f) != null,
        );
        final saved = downloads.saved(format);
        final playSaved = downloads.saved(playback);
        final saving = downloads.activeKey == format.key;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  widget.guide.category,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  widget.guide.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                Text(widget.guide.description),
                const SizedBox(height: 12),
                Text('${widget.guide.durationLabel} · British narration'),
                const SizedBox(height: 20),
                const Text(
                  'The video automatically matches your screen orientation.',
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${format.label}${format.sizeLabel.isEmpty ? '' : ' · ${format.sizeLabel}'}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          format.captions == null
                              ? 'Spoken guidance with Annie.'
                              : 'Spoken guidance with Annie and optional English captions.',
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          key: const Key('play-video'),
                          icon: const Icon(Icons.play_arrow),
                          label: Text(
                            playSaved == null
                                ? 'Play video'
                                : 'Play downloaded video',
                          ),
                          onPressed: _play,
                        ),
                        const SizedBox(height: 12),
                        if (playSaved != null && saved == null) ...[
                          Text(
                            'Your downloaded ${playback.label.toLowerCase()} copy will play without internet. Download the ${format.label.toLowerCase()} version below to match this screen.',
                          ),
                          TextButton.icon(
                            onPressed: () => _remove(playback),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Remove downloaded copy'),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (saved != null) ...[
                          const Text(
                            'Downloaded on this device. Ready to watch without internet.',
                          ),
                          TextButton.icon(
                            onPressed: () => _remove(format),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Remove download'),
                          ),
                        ] else if (saving) ...[
                          Text(
                            'Downloading · ${(downloads.progress * 100).round()}%',
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(value: downloads.progress),
                          TextButton(
                            onPressed: downloads.cancel,
                            child: const Text('Cancel download'),
                          ),
                          const Text(
                            'You can return to the list while this saves. Keep the App open until it finishes.',
                          ),
                        ] else if (downloads.supported) ...[
                          OutlinedButton.icon(
                            key: const Key('download-video'),
                            onPressed: downloads.activeKey == null
                                ? () async {
                                    try {
                                      await downloads.download(format);
                                    } catch (_) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Please finish the current download first.',
                                            ),
                                          ),
                                        );
                                      }
                                    }
                                  }
                                : null,
                            icon: const Icon(Icons.download),
                            label: const Text('Download for offline viewing'),
                          ),
                          Text(
                            downloads.activeKey == null
                                ? 'Save this format and its captions on this device. No internet is needed to play a completed download.'
                                : 'Another video is downloading. You can start this one when it finishes.',
                          ),
                        ] else
                          const Text(
                            'Offline downloads are available in the installed Windows, Mac, Android and iPhone/iPad App.',
                          ),
                        if (downloads.error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              downloads.error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Playback controls let you pause, rewind, seek and use full screen. Downloaded videos stay in the App until you remove them or uninstall the App.',
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
