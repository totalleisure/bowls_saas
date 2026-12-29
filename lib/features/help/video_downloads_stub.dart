import 'video_downloads_base.dart';
import 'video_guides_repository.dart';

final VideoDownloads videoDownloads = BrowserVideoDownloads();

class BrowserVideoDownloads extends VideoDownloads {
  @override
  bool get supported => false;
  @override
  String? get activeKey => null;
  @override
  double get progress => 0;
  @override
  int get totalBytes => 0;
  @override
  int get savedCount => 0;
  @override
  String? get error => null;
  @override
  SavedVideo? saved(VideoGuideFormat format) => null;
  @override
  Future<void> refresh(Iterable<VideoGuideFormat> formats) async {}
  @override
  Future<void> download(VideoGuideFormat format) async =>
      throw UnsupportedError('Use the installed App to save videos.');
  @override
  void cancel() {}
  @override
  Future<void> remove(VideoGuideFormat format) async {}
}
