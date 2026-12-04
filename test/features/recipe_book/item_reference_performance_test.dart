import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_controller.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info_view.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import '../planner/planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'Georgia': 'C:/Windows/Fonts/georgia.ttf',
      'MaterialIcons':
          'D:/Tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(entry.key);
      loader.addFont(
        File(entry.value).readAsBytes().then(ByteData.sublistView),
      );
      await loader.load();
    }
  });
  testWidgets('item reference tab and scroll timing', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
    final app = fixture.controller(
      catalog,
      CraftMode.processing,
      'Magical Shard',
      2000,
    );
    final book = RecipeBookController(
      modeController: app.active,
      catalogRepository: CatalogRepository.cached(catalog),
      callingContext: RecipeBookCallingContext.planner,
      allowedTargets: app.active.craftableNames,
    );
    addTearDown(book.dispose);
    addTearDown(app.dispose);
    final info = book.itemInfoFor('Magical Shard', mode: CraftMode.processing)!;
    final before = app.documentSnapshot.toJson();
    await tester.pumpWidget(
      MaterialApp(
        theme: SakuraNightGardenSpec.theme.materialTheme(),
        home: ThemeSpecScope(
          spec: SakuraNightGardenSpec.theme,
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: RepaintBoundary(
                  key: const ValueKey('reference-performance-capture'),
                  child: ItemReferenceCard(
                    controller: book,
                    mode: CraftMode.processing,
                    name: 'Magical Shard',
                    info: info,
                    maxWidth: 700,
                    spec: SakuraNightGardenSpec.theme,
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final timing = <String, List<int>>{'used': [], 'recipe': []};
    for (
      var pass = 0;
      pass < (Platform.environment['BSL_SHAPE_ONLY'] == '1' ? 1 : 4);
      pass++
    ) {
      for (final tab in ['used', 'recipe']) {
        final watch = Stopwatch()..start();
        await tester.tap(find.byKey(ValueKey('attached-reference-tab:$tab')));
        await tester.pump();
        timing[tab]!.add(watch.elapsedMicroseconds);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
    await tester.tap(find.byKey(const ValueKey('attached-reference-tab:used')));
    await tester.pumpAndSettle();
    final scrollable = find
        .descendant(
          of: find.byType(ItemReferenceCard),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    final samples = <int>[];
    for (var index = 0; index < 30; index++) {
      final watch = Stopwatch()..start();
      position.jumpTo(
        (position.maxScrollExtent * index / 30).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
      samples.add(watch.elapsedMicroseconds);
      expect(tester.takeException(), isNull);
    }
    samples.sort();
    position.jumpTo(0);
    await tester.pumpAndSettle();
    final wheelSamples = <int>[];
    for (var index = 0; index < 30; index++) {
      final watch = Stopwatch()..start();
      position.jumpTo(
        (position.pixels + 24).clamp(0.0, position.maxScrollExtent),
      );
      await tester.pump();
      wheelSamples.add(watch.elapsedMicroseconds);
      expect(tester.takeException(), isNull);
    }
    wheelSamples.sort();
    debugPrint(
      'ITEM_REFERENCE_SHAPE ${jsonEncode({
        'cardHeight': tester.getSize(find.byType(ItemReferenceCard)).height,
        'viewportHeight': position.viewportDimension,
        'useCounts': {
          for (final name in ['Magical Shard', 'Magical Lightstone Crystal', 'Water', 'Milk', 'Beer']) name: book.itemInfoFor(name, mode: CraftMode.processing)?.craftUses.length,
        },
      })}',
    );
    debugPrint(
      'ITEM_REFERENCE_TIMING ${jsonEncode({'uses': info.craftUses.length, 'tabs': timing, 'scrollP50': samples[15], 'scrollP95': samples[28], 'scrollMax': samples.last, 'wheelP50': wheelSamples[15], 'wheelP95': wheelSamples[28], 'wheelMax': wheelSamples.last})}',
    );
    expect(app.documentSnapshot.toJson(), before);
    if (Platform.environment['BSL_REFERENCE_CAPTURE_DIR'] case final folder?) {
      position.jumpTo(0);
      await tester.pumpAndSettle();
      await _capture(tester, folder, 'used');
      await tester.tap(
        find.byKey(const ValueKey('attached-reference-tab:recipe')),
      );
      await tester.pumpAndSettle();
      await _capture(tester, folder, 'recipe');
      await tester.tap(
        find.byKey(const ValueKey('attached-reference-tab:used')),
      );
      await tester.pumpAndSettle();
    }
    if (Platform.environment['BSL_BASELINE'] != '1') {
      final mountedFormulas = find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith(
              'recipe-book-item-info-formula:',
            ),
      );
      expect(mountedFormulas.evaluate().length, lessThan(20));
      position.jumpTo(position.maxScrollExtent * .6);
      await tester.pumpAndSettle();
      final saved = position.pixels;
      for (var pass = 0; pass < 3; pass++) {
        await tester.tap(
          find.byKey(const ValueKey('attached-reference-tab:recipe')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('attached-reference-tab:used')),
        );
        await tester.pumpAndSettle();
        final restored = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(ItemReferenceCard),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        expect(restored, same(position));
        expect(restored.pixels, closeTo(saved, .01));
      }
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 8));
        expect(position.pixels, closeTo(saved, .01));
      }
      position.jumpTo(0);
      await tester.pumpAndSettle();
      app.active.updateState(
        (state) => state.copyWith(
          inventory: {...state.inventory, 'Magical Shard': 1234567},
        ),
        immediate: true,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<InventoryCountBadge>(find.byType(InventoryCountBadge))
            .any((badge) => badge.owned == 1234567),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
}

Future<void> _capture(WidgetTester tester, String folder, String name) async {
  final context = tester.element(find.byType(ItemReferenceCard));
  final images = tester.widgetList<Image>(find.byType(Image)).toList();
  await tester.runAsync(() async {
    await Future.wait(
      images.map((widget) => precacheImage(widget.image, context)),
    );
  });
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('reference-performance-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(folder).createSync(recursive: true);
    await File('$folder/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
