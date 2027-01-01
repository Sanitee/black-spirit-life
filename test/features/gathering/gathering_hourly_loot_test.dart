import 'package:bdo_craft_planner_flutter/features/gathering/gathering_workspace.dart'
    show gatheringPaletteForTheme;
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:bdo_gathering_companion/domain/models.dart';
import 'package:bdo_gathering_companion/src/ui/field_guide.dart';
import 'package:bdo_gathering_companion/src/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Catalog catalog;
  setUpAll(() async {
    await loadNativePreviewFonts();
    catalog = await Catalog.load();
  });
  for (final (width, scale, route, q, id, expected) in [
    (1160.0, 1.0, 54, 'Magnetite Ore', '4017', '≈ 2.338/h'),
    (1030.0, 1.15, 55, 'Soft Ferri Feather', '6025', '≈ 43.544/h'),
  ]) {
    testWidgets('Hourly loot for $q at ${scale}x', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 1024);
      addTearDown(t.view.reset);

      Finder by(String x) => find.byKey(ValueKey(x));
      final guide = FieldGuide(
        catalog: catalog,
        bairogCalculatorData: catalog.bairogCalculatorData,
        initialFiltersExpanded: true,
        onUse: (_) {},
      );
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: companionTheme(
            opacityPercent: 80,
            visualPalette: gatheringPaletteForTheme(WaterThemes.koiRain),
          ),
          home: Scaffold(
            backgroundColor: WaterThemes.koiRain.palette.surface,
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 1024),
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: TickerMode(enabled: false, child: guide),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(by('spot-ranking-sharp'));
      await t.tap(by('spot-ranking-sharp'));
      await t.enterText(by('spot-search'), q);
      await t.pumpAndSettle();
      expect(by('spot-route-$route'), findsOneWidget);
      await t.tap(by('spot-route-$route'));
      await t.pumpAndSettle();
      expect(by('guide-loot-$id'), findsOneWidget);
      final rate = by('loot-rate-$id');
      expect(t.widget<Text>(rate).data, expected);
      final loot = by('guide-loot-$id');
      expect(t.getRect(loot).contains(t.getCenter(rate)), isTrue);
      await t.ensureVisible(loot);
      await t.tap(loot);
      await t.pumpAndSettle();
      expect(find.text(expected), findsNWidgets(2));
      await t.tap(find.text('Close').last);
      await t.pumpAndSettle();
      if (route == 54) {
        final rare = by('guide-loot-767359');
        expect(find.text('≈ 5,13/h'), findsNothing);
        await t.ensureVisible(rare);
        await t.tap(rare);
        await t.pumpAndSettle();
        expect(find.text('≈ 5,13/h'), findsOneWidget);
        await t.tap(find.text('Close').last);
        await t.pumpAndSettle();
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
