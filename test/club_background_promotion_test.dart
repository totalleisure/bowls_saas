import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:bowls_saas/core/widgets/club_page_background.dart';
import 'package:bowls_saas/services/backgrounds/app_background_service.dart';
import 'package:bowls_saas/utils/seasonal_background.dart';

void main() {
  testWidgets('Member page artwork works without the staging preview switch', (t) async {
    SharedPreferences.setMockInitialValues({});
    final service = AppBackgroundService.instance;
    final wasEnabled = service.enabled;
    final preview = SeasonalBackground.stagingPreviewEnabled;
    addTearDown(() { service.enabled = wasEnabled; SeasonalBackground.stagingPreviewEnabled = preview; });
    service.enabled = true;
    SeasonalBackground.stagingPreviewEnabled = false;
    await t.pumpWidget(MaterialApp(home: ClubPageBackground(child: Scaffold(body: Card(child: Text('Readable card'))))));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(t.widget<Card>(find.byType(Card)).color, isNull);
    final theme = Theme.of(t.element(find.byType(Card)));
    expect(theme.cardTheme.color!.a, 1);
    expect(find.text('Readable card'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
