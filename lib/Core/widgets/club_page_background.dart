import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/backgrounds/app_background_service.dart';

/// Club artwork for frequently used member screens in either environment.
/// Backgrounds sit behind the page; cards and form controls stay opaque.
class ClubPageBackground extends StatefulWidget {
  const ClubPageBackground({super.key, required this.child});
  final Widget child;

  @override
  State<ClubPageBackground> createState() => _ClubPageBackgroundState();
}

class _ClubPageBackgroundState extends State<ClubPageBackground> {
  int _branding = 0;

  @override
  void initState() {
    super.initState();
    _loadBranding();
  }

  Future<void> _loadBranding() async {
    final prefs = await SharedPreferences.getInstance();
    final requested = prefs.getInt('last_branding_set_no') ?? 0;
    if (mounted)
      setState(() => _branding = {0, 2}.contains(requested) ? requested : 0);
  }

  @override
  Widget build(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<AppBackgroundScope>();
    if (!AppBackgroundService.instance.enabled) return widget.child;
    final size = MediaQuery.sizeOf(context);

    final asset = builtinBackgroundForSize(size, branding: _branding);
    final seasonal = activeBackground(context, asset)?.seasonal == true;
    final theme = Theme.of(context);
    final cardColour =
        (theme.cardTheme.color ?? theme.colorScheme.surfaceContainerLow)
            .withAlpha(255);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: Image(
            image: appBackgroundProvider(context, asset),
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) =>
                ColoredBox(color: theme.colorScheme.surface),
          ),
        ),
        // Standard club artwork needs extra softening beneath text headings.
        if (!seasonal)
          const Positioned.fill(child: ColoredBox(color: Color(0xD9FFF9EF))),
        Theme(
          data: theme.copyWith(
            scaffoldBackgroundColor: Colors.transparent,
            cardTheme: theme.cardTheme.copyWith(
              color: cardColour,
              surfaceTintColor: Colors.transparent,
            ),
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              filled: true,
              fillColor: theme.colorScheme.surface.withAlpha(255),
            ),
          ),
          child: widget.child,
        ),
      ],
    );
  }
}
