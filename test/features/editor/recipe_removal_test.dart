import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/editor/editor.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import '../inventory/inventory_test_fixture.dart';
import 'editor_test_fixture.dart';

const _capture = ValueKey('editor-review');
final _folder = Platform.environment['BSL_EDITOR_CAPTURE_DIR'];

Future<void> _image(WidgetTester tester, String name) async {
  final folder = _folder;
  if (folder == null) return;
  for (final element in find.byType(Image).evaluate()) {
    final provider = (element.widget as Image).image;
    await tester.runAsync(() => precacheImage(provider, element));
  }
  await tester.pumpAndSettle();
  final surface = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_capture),
  );
  await tester.runAsync(() async {
    final image = await surface.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(folder).create(recursive: true);
    await File('$folder/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  if (Platform.isWindows) setUpAll(loadNativePreviewFonts);
  final name = editorForKey(EditorActionKeys.e04);
  final output = editorForKey(EditorActionKeys.e05);
  String value(WidgetTester t, Finder f) =>
      t.widget<EditableText>(f).controller.text;
  for (final (width, scale) in [(1500.0, 1.0), (1200.0, 1.3)]) {
    testWidgets('a saved recipe with inventory asks before removal at $width', (
      tester,
    ) async {
      final base = inventoryDocument(showDeleteTools: true);
      const item = 'Custom Elixir';
      final harness = EditorTestHarness(
        catalog: const BundledCatalogParser().parse(
          File('assets/data/app-data.json').readAsStringSync(),
        ),
        initialState: base.copyWith(
          alchemy: base.alchemy.copyWith(
            recipeEdits: {item: editorDeepDocument().alchemy.recipeEdits[item]},
            inventory: {...base.alchemy.inventory, item: 238},
          ),
        ),
      );
      final session = harness.session.forMode(CraftMode.alchemy);
      session.selectedName = item;
      session.search = 'elixir';
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, width == 1500 ? 940 : 752);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        RepaintBoundary(
          key: _capture,
          child: harness.host(
            textScaler: TextScaler.linear(scale),
            spec: WaterThemes.koiRain,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(value(tester, name), item);
      await tester.tap(find.byKey(EditorActionKeys.e18));
      await tester.pumpAndSettle();
      expect(find.text('Delete recipe'), findsOneWidget);
      expect(
        tester
            .widget<InventoryCountBadge>(find.byType(InventoryCountBadge))
            .owned,
        238,
      );
      expect(harness.controller.active.state.value.inventory[item], 238);
      expect(harness.deleteRequests, isEmpty);
      await _image(tester, 'after-${width.toInt()}');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(harness.deleteRequests, isEmpty);
      expect(value(tester, name), item);
      await tester.enterText(name, 'Amber Elixir');
      await tester.tap(find.byKey(EditorActionKeys.e18));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text(item)),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(harness.deleteRequests, isEmpty);
      expect(value(tester, name), 'Amber Elixir');
      await tester.tap(find.byKey(EditorActionKeys.e18));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete recipe'));
      await tester.pumpAndSettle();
      expect(harness.deleteRequests.single.itemName, item);
      expect(harness.transactionNotices, hasLength(1));
      expect(
        harness.controller.active.state.value.inventory['Sunrise Herb'],
        3,
      );
      expect(
        harness.controller.active.state.value.recipeEdits,
        isNot(contains(item)),
      );
      expect(
        harness.controller.active.state.value.inventory,
        isNot(contains(item)),
      );
      await finishEditor(tester, harness);
    });
  }

  testWidgets(
    'Hide shows the original item and preserves its stock when dismissed',
    (tester) async {
      final base = inventoryDocument(showDeleteTools: true);
      const item = 'Clear Liquid Reagent';
      final harness = EditorTestHarness(
        catalog: const BundledCatalogParser().parse(
          File('assets/data/app-data.json').readAsStringSync(),
        ),
        initialState: base.copyWith(
          alchemy: base.alchemy.copyWith(
            inventory: {...base.alchemy.inventory, item: 9132},
          ),
        ),
      );
      harness.session.forMode(CraftMode.alchemy).search = 'reagent';
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 680);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        RepaintBoundary(
          key: _capture,
          child: harness.host(
            textScaler: TextScaler.linear(1.4),
            spec: WaterThemes.koiRain,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(EditorActionKeys.e18));
      await tester.pumpAndSettle();
      expect(find.text('Hide recipe').hitTestable(), findsOneWidget);
      expect(
        tester
            .widget<InventoryCountBadge>(find.byType(InventoryCountBadge))
            .owned,
        9132,
      );
      await _image(tester, 'hide-960');
      await tester.tapAt(const Offset(50, 60));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(harness.deleteRequests, isEmpty);
      expect(harness.controller.active.state.value.inventory[item], 9132);
      expect(harness.controller.active.state.value.hiddenItems, isEmpty);
      await finishEditor(tester, harness);
    },
  );

  testWidgets(
    'canceling a removal with edits leaves the item and draft intact',
    (tester) async {
      final harness = EditorTestHarness();
      await pumpEditor(tester, harness);
      expect(find.text('Hide'), findsOneWidget);
      await tester.enterText(output, '4');
      await tester.tap(find.byKey(EditorActionKeys.e18));
      await tester.pumpAndSettle();
      expect(find.text('Hide recipe'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(harness.deleteRequests, isEmpty);
      expect(value(tester, output), '4');
      await finishEditor(tester, harness);
    },
  );

  testWidgets(
    'a fresh draft can only be discarded without a delete transaction',
    (tester) async {
      final harness = EditorTestHarness();
      await pumpEditor(tester, harness);
      await tester.tap(find.byKey(EditorActionKeys.e03));
      await tester.pumpAndSettle();
      expect(find.text('Discard'), findsOneWidget);
      await tester.enterText(name, 'Amber Elixir');
      await tester.tap(find.byKey(EditorActionKeys.e18));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(value(tester, name), 'Clear Liquid Reagent');
      expect(harness.deleteRequests, isEmpty);
      expect(harness.transactionNotices, isEmpty);
      await finishEditor(tester, harness);
    },
  );
}
