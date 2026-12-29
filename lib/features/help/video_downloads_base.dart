import 'package:flutter/foundation.dart';
import 'video_guides_repository.dart';

class SavedVideo {
  const SavedVideo(this.video, this.captions, this.bytes);
  final Uri video;
  final Uri? captions;
  final int bytes;
}

abstract class VideoDownloads extends ChangeNotifier {
  bool get supported;
  String? get activeKey;
  double get progress;
  int get totalBytes;
  int get savedCount;
  String? get error;
  SavedVideo? saved(VideoGuideFormat format);
  Future<void> refresh(Iterable<VideoGuideFormat> formats);
  Future<void> download(VideoGuideFormat format);
  void cancel();
  Future<void> remove(VideoGuideFormat format);
}
