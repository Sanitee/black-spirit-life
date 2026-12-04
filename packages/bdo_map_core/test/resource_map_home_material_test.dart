import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bdo_map_core/src/widgets/resource_map_chrome_theme.dart';
import 'package:bdo_map_core/src/widgets/resource_map_discovery_home.dart';
import 'package:bdo_map_core/src/widgets/resource_map_field_desk.dart';
import 'package:bdo_map_core/src/widgets/resource_map_glass_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/map_menu_capture.dart';

void main() {
  setUpAll(loadMapMenuCaptureFonts);
  testWidgets(
    'the dock catches light on a blank map and frosts moving terrain',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const scene = ValueKey('glass over map');
      const night = Color(0xFF141218);
      const land = Color(0xFFB09870);
      Future<ByteData> render(
        double opacity,
        Color rightHalf, {
        bool floating = false,
        bool destinations = false,
        bool expanded = false,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: scene,
                child: SizedBox(
                  width: 186,
                  height: destinations ? 745 : 600,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: ColoredBox(
                              color: night,
                              child: SizedBox.expand(),
                            ),
                          ),
                          Expanded(
                            child: ColoredBox(
                              color: rightHalf,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ],
                      ),
                      ResourceMapChromeTheme(
                        data: _sakura().withUiOpacity(opacity),
                        child: floating
                            ? const ResourceMapGlassPane(
                                child: SizedBox.expand(),
                              )
                            : ResourceMapFieldDesk(
                                navigation: destinations
                                    ? ResourceMapDiscoveryHome(
                                        onFindMaterial: () {},
                                        onWorkerIncome: () {},
                                        onSaved: () {},
                                        onTodoList: () {},
                                        onPlanMaterials: () {},
                                        onBrowseWorkerNodes: () {},
                                        onSetup: () {},
                                      )
                                    : const SizedBox.shrink(),
                                onHome: () {},
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (expanded) {
          await tester.tap(
            find.byKey(const ValueKey('resource-map-home-more-tools')),
          );
          await tester.pumpAndSettle();
        }
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(scene),
        );
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          } finally {
            image.dispose();
          }
        }))!;
      }

      int red(ByteData pixels, int x, int y) =>
          pixels.getUint8((y * 186 + x) * 4);
      final blank = await render(.7, night);
      expect(
        (red(blank, 26, 245) - red(blank, 152, 245)).abs(),
        greaterThan(8),
      );

      final clear = await render(0, land);
      expect(red(clear, 92, 420), 0x14);
      expect(red(clear, 93, 420), 0xB0);
      final frosted = await render(.7, land);
      expect(red(frosted, 120, 420) - red(blank, 120, 420), greaterThan(15));
      // At the shoreline, reflected colour alone cannot soften the step.
      expect(red(frosted, 92, 420) - red(blank, 92, 420), greaterThan(8));
      expect(
        (red(frosted, 93, 420) - red(frosted, 92, 420)).abs(),
        lessThan(10),
      );

      // More of the same underlying terrain shows through at the lower edge.
      final topContrast = red(frosted, 150, 100) - red(blank, 150, 100);
      final lowerContrast = red(frosted, 150, 565) - red(blank, 150, 565);
      expect(lowerContrast, greaterThan(topContrast + 22));

      final floatingLand = await render(.6, land, floating: true);
      final floatingNight = await render(.6, night, floating: true);
      final upper = red(floatingLand, 150, 100) - red(floatingNight, 150, 100);
      final lower = red(floatingLand, 150, 565) - red(floatingNight, 150, 565);
      expect(lower, greaterThan(upper + 20));

      // The clear window follows the real menu and footer, even as the latter
      // changes height. A hard shoreline exposes lingering blur in the gap.
      final menu = await render(.6, land, destinations: true);
      final lastRow = find.byKey(const ValueKey('resource-map-home-checklist'));
      final more = find.byKey(const ValueKey('resource-map-home-more-tools'));
      final start = tester.getRect(lastRow).bottom.ceil();
      final end = tester.getRect(more).top.floor();
      final mid = (start + end) ~/ 2;
      expect(end - start, greaterThan(180));
      int contrast(ByteData pixels, int y) =>
          red(pixels, 93, y) - red(pixels, 92, y);
      expect(contrast(menu, start), lessThan(18));
      expect(contrast(menu, (start + mid) ~/ 2), inInclusiveRange(20, 140));
      expect(contrast(menu, mid), 0xB0 - 0x14);
      expect(red(menu, 185, mid), 0xB0); // Includes the panel's far rim.
      expect(contrast(menu, end - 1), lessThan(18));
      final open = await render(.6, land, destinations: true, expanded: true);
      final openEnd = tester.getRect(more).top.floor();
      expect(openEnd, lessThan(end));
      expect(
        contrast(open, (start + openEnd) ~/ 2),
        lessThan(contrast(menu, mid)),
      );

      final opaqueLand = await render(1, land, destinations: true);
      final opaqueNight = await render(1, night, destinations: true);
      expect(red(opaqueLand, 150, 420), red(opaqueNight, 150, 420));
    },
  );
  for (final height in [944.0, 600.0, 320.0]) {
    testWidgets('map destinations and bottom controls at $height high', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(800, height));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final calls = <String>[];
      final tools = find.byKey(const ValueKey('resource-map-home-more-tools'));
      final opacity = find.byKey(const ValueKey('footer'));
      final search = find.byKey(const ValueKey('search'));
      final title = find.text('Resource Map');
      final pane = find.byType(ResourceMapFieldDesk);
      await tester.pumpWidget(
        MaterialApp(
          home: ResourceMapChromeTheme(
            data: _sakura().withUiOpacity(.6),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 242,
                  height: height,
                  child: ResourceMapFieldDesk(
                    onHome: () => calls.add('home'),
                    headerOrnament: const SizedBox(
                      width: 192,
                      height: 20,
                      key: ValueKey('blossoms'),
                    ),
                    controls: const SizedBox(
                      height: 46,
                      key: ValueKey('footer'),
                    ),
                    navigation: ResourceMapDiscoveryHome(
                      search: const SizedBox(
                        height: 32,
                        key: ValueKey('search'),
                      ),
                      selectedAction: 'find-material',
                      onFindMaterial: () => calls.add('materials'),
                      onWorkerIncome: () {},
                      onHouses: () {},
                      onSaved: () {},
                      onTodoList: () => calls.add('to-do'),
                      onPlanMaterials: () {},
                      onBrowseWorkerNodes: () {},
                      onSetup: () => calls.add('setup'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(search).top - tester.getRect(title).bottom,
        greaterThanOrEqualTo(16),
      );
      expect(tester.getRect(pane).bottom - tester.getRect(opacity).bottom, 12);
      final blossomBottom = tester
          .getRect(find.byKey(const ValueKey('blossoms')))
          .bottom;
      final searchTop = tester.getRect(search).top;
      expect(searchTop - blossomBottom, height >= 600 ? 45 : 24);
      if (height >= 600) {
        expect(
          tester.getRect(opacity).top - tester.getRect(tools).bottom,
          lessThanOrEqualTo(6),
        );
      }
      await tester.ensureVisible(tools);
      expect(tools.hitTestable(), findsOneWidget);
      final materials = find.byKey(
        const ValueKey('resource-map-home-find-material'),
      );
      expect(tester.getSize(materials).height, greaterThanOrEqualTo(42));
      expect(
        tester.widget<Text>(find.text('Materials')).style!.fontFamily,
        'Georgia',
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      final oldFooter = tester.getRect(opacity);
      await tester.ensureVisible(materials);
      await tester.tap(materials);
      await tester.ensureVisible(tools);
      await tester.tap(tools);
      await tester.pumpAndSettle();
      if (height >= 600) expect(tester.getRect(search).top, searchTop);
      final setup = find.text('Your setup');
      await tester.ensureVisible(setup);
      await tester.tap(setup);
      await tester.ensureVisible(tools);
      await tester.tap(tools);
      await tester.pumpAndSettle();
      final todo = find.text('To-do list');
      await tester.ensureVisible(todo);
      await tester.tap(todo);
      expect(tester.getRect(opacity), oldFooter);
      expect(calls, ['materials', 'setup', 'to-do']);
      expect(tester.takeException(), isNull);
    });
  }
}

// These are the actual semantic roles from the shared Sakura Appearance.
ResourceMapChromeThemeData _sakura() {
  const base = ResourceMapChromeThemeData.fieldAtlas;
  return base.withPalette(
    canvas: const Color(0xFF141218),
    surface: const Color(0xFF211A20),
    raised: const Color(0xFF2B2028),
    inset: const Color(0xFF100E12),
    foreground: const Color(0xFFEEE5DC),
    secondaryForeground: const Color(0xFFB9A7A2),
    primary: const Color(0xFFCF7F98),
    primaryBright: const Color(0xFFE8B0BF),
    trim: const Color(0xFF6B3C48),
    trimBright: const Color(0xFFA66C69),
    positive: base.positive,
    warning: base.warning,
    error: base.error,
    shadow: Colors.black,
  );
}
