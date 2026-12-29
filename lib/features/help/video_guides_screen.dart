import 'package:flutter/material.dart';
import 'video_guides_repository.dart';
import 'video_guide_detail_screen.dart';
import 'video_downloads.dart';
import 'video_playback_end.dart';

class VideoGuidesScreen extends StatefulWidget {
  const VideoGuidesScreen({
    super.key,
    this.guideId,
    this.repository,
    this.downloads,
    this.playerBuilder,
  });
  final String? guideId;
  final VideoGuidesRepository? repository;
  final VideoDownloads? downloads;
  final VideoGuidePlayerBuilder? playerBuilder;
  @override
  State<VideoGuidesScreen> createState() => _VideoGuidesScreenState();
}

class _VideoGuidesScreenState extends State<VideoGuidesScreen> {
  late final _repository = widget.repository ?? VideoGuidesRepository();
  late final _downloads = widget.downloads ?? videoDownloads;
  late Future<List<VideoGuide>> _guides;
  final _search = TextEditingController();
  String _query = '', _category = 'All topics';
  bool _savedOnly = false, _showLinkedGuide = true;
  String? _selectedGuideId;
  bool _completed = false;
  final _scroll = ScrollController();
  final _guideKeys = <String, GlobalKey>{};

  void _pointTo(String id, {required bool completed}) {
    setState(() {
      _selectedGuideId = id;
      _completed = completed;
      _showLinkedGuide = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _guideKeys[id]?.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .25,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
  }

  Future<void> _openGuide(VideoGuide guide) async {
    final result = await Navigator.of(context).push<VideoPlaybackResult>(
      MaterialPageRoute<VideoPlaybackResult>(
        builder: (_) => VideoGuideDetailScreen(
          guide: guide,
          downloads: _downloads,
          playerBuilder: widget.playerBuilder,
        ),
      ),
    );
    if (!mounted) return;
    // A removed download must remain visible when returning with this filter on.
    if (_savedOnly &&
        !guide.availableFormats.any((f) => _downloads.saved(f) != null)) {
      _savedOnly = false;
    }
    _pointTo(guide.id, completed: result == VideoPlaybackResult.completed);
  }

  Future<List<VideoGuide>> _load() async {
    final guides = await _repository.load();
    await _downloads.refresh(guides.expand((g) => g.availableFormats));
    return guides;
  }

  @override
  void initState() {
    super.initState();
    _guides = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<VideoGuide>>(
    future: _guides,
    builder: (context, snapshot) {
      if (snapshot.hasData && widget.guideId != null && _showLinkedGuide) {
        final matches = snapshot.data!.where((g) => g.id == widget.guideId);
        if (matches.isNotEmpty) {
          return VideoGuideDetailScreen(
            guide: matches.first,
            downloads: _downloads,
            playerBuilder: widget.playerBuilder,
            onFinished: () => _pointTo(matches.first.id, completed: true),
          );
        }
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Video guides')),
        backgroundColor: const Color(0xfffaf7ff),
        body: snapshot.connectionState != ConnectionState.done
            ? const Center(child: CircularProgressIndicator())
            : snapshot.hasError
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Video guides could not be loaded. Please try again.',
                      ),
                      FilledButton(
                        onPressed: () => setState(() {
                          _guides = _load();
                        }),
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              )
            : ListenableBuilder(
                listenable: _downloads,
                builder: (context, _) {
                  final all = snapshot.data!;
                  final categories = [
                    'All topics',
                    ...{for (final g in all) g.category},
                  ];
                  final visible = all
                      .where(
                        (g) =>
                            (_category == 'All topics' ||
                                g.category == _category) &&
                            (!_savedOnly ||
                                g.availableFormats.any(
                                  (f) => _downloads.saved(f) != null,
                                )) &&
                            '${g.title} ${g.description} ${g.category}'
                                .toLowerCase()
                                .contains(_query),
                      )
                      .toList();
                  return SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Learn at your own pace',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Short, practical guides and full walkthroughs with Annie. Open a guide to play it here or save it on this device. The video automatically fits your screen.',
                        ),
                        const SizedBox(height: 12),
                        if (_downloads.supported)
                          Text(
                            '${_downloads.savedCount} formats saved on this device · ${(_downloads.totalBytes / 1000000).toStringAsFixed(1)} MB',
                          ),
                        if (_downloads.activeKey != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Downloading a video · ${(_downloads.progress * 100).round()}%',
                          ),
                          LinearProgressIndicator(value: _downloads.progress),
                          TextButton(
                            onPressed: _downloads.cancel,
                            child: const Text('Cancel download'),
                          ),
                        ],
                        if (_downloads.error != null)
                          Text(
                            _downloads.error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _search,
                          decoration: const InputDecoration(
                            labelText: 'Search videos',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) => setState(
                            () => _query = value.trim().toLowerCase(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _category,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Topic',
                            border: OutlineInputBorder(),
                          ),
                          items: categories
                              .map(
                                (c) =>
                                    DropdownMenuItem(value: c, child: Text(c)),
                              )
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _category = value ?? 'All topics'),
                        ),
                        const SizedBox(height: 8),
                        if (_downloads.supported)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilterChip(
                              label: const Text('Downloaded only'),
                              selected: _savedOnly,
                              avatar: const Icon(Icons.download_done),
                              onSelected: (value) =>
                                  setState(() => _savedOnly = value),
                            ),
                          ),
                        if (widget.guideId != null &&
                            !all.any((g) => g.id == widget.guideId))
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text(
                              'That video is not currently available. Choose another guide below.',
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          '${visible.length} guides',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (visible.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'No videos match. Try another topic or search, or turn off Downloaded only.',
                            ),
                          ),
                        for (var i = 0; i < visible.length; i++) ...[
                          if (i == 0 ||
                              visible[i].category != visible[i - 1].category)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 20,
                                bottom: 8,
                              ),
                              child: Text(
                                visible[i].category,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                          KeyedSubtree(
                            key: _guideKeys.putIfAbsent(
                              visible[i].id,
                              () => GlobalKey(),
                            ),
                            child: _card(visible[i]),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
      );
    },
  );

  Widget _card(VideoGuide guide) {
    final saved = guide.availableFormats.where(
      (f) => _downloads.saved(f) != null,
    );
    final selected = guide.id == _selectedGuideId;
    return Card(
      color: selected ? const Color(0xffe9e1fa) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? const Color(0xff6650a4) : Colors.transparent,
          width: 2,
        ),
      ),
      child: ListTile(
        key: ValueKey('video-guide-${guide.id}'),
        contentPadding: const EdgeInsets.all(16),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: MediaQuery.sizeOf(context).width < 500 ? 88 : 128,
            height: 72,
            child: Image.asset(
              'assets/video-guides/thumbnails/${guide.id}.jpg',
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const ColoredBox(
                color: Color(0xffe9e1fa),
                child: Icon(Icons.ondemand_video, color: Color(0xff6650a4)),
              ),
            ),
          ),
        ),
        title: Text(
          '${guide.number > 0 ? '${guide.number}. ' : ''}${guide.title}',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: const Color(0xff4f2c7f),
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selected)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _completed ? 'Just watched' : 'Selected video',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xff4f2c7f),
                    ),
                  ),
                ),
              Text(guide.description),
              const SizedBox(height: 8),
              Text('${guide.durationLabel} · British narration'),
              if (guide.availableFormats.any((f) => f.captions != null))
                const Text('English captions'),
              const Text('Automatically matches your screen'),
              if (saved.isNotEmpty)
                Text('Downloaded: ${saved.map((f) => f.label).join(', ')}'),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openGuide(guide),
      ),
    );
  }
}

class BookingVideoLink extends StatelessWidget {
  const BookingVideoLink({super.key, this.inToolbar = false});
  final bool inToolbar;
  @override
  Widget build(BuildContext context) {
    void open() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const VideoGuidesScreen(guideId: bookingVideoGuideId),
      ),
    );
    if (inToolbar && MediaQuery.sizeOf(context).width < 700) {
      return IconButton(
        key: const Key('watch-booking-video'),
        tooltip: 'Watch: How to book a rink',
        icon: const Icon(Icons.play_circle_outline),
        onPressed: open,
      );
    }
    final button = TextButton.icon(
      key: const Key('watch-booking-video'),
      icon: const Icon(Icons.play_circle_outline),
      label: const Text('Watch: How to book a rink', softWrap: true),
      onPressed: open,
    );
    return inToolbar
        ? button
        : Align(alignment: Alignment.centerLeft, child: button);
  }
}
