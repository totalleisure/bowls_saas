import 'dart:ui';

/// Local staging review only; normal entrypoints keep the club's usual artwork.
class SeasonalBackground {
  static bool stagingPreviewEnabled = false;

  static String? forDevice(String device, {DateTime? date}) {
    final now = date ?? DateTime.now();
    if (!stagingPreviewEnabled || now.year != 2026 || now.month != 12) {
      return null;
    }
    return 'assets/images/christmas_$device.png';
  }

  static String? forSize(Size size) => forDevice(
    size.width >= 1000 ? 'pc' : size.shortestSide >= 600 ? 'tablet' : 'phone',
  );
}
