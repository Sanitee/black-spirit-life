import 'dart:io';
import 'dart:typed_data';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_controller.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info_view.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import '../planner/planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': ['C:/Windows/Fonts/segoeui.ttf'],
      'Georgia': ['C:/Windows/Fonts/georgia.ttf'],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final file in entry.value) {
        loader.addFont(File(file).readAsBytes().then(ByteData.sublistView));
      }
      await loader.load();
    }
  });

  for (final spec in RetainedThemeRegistry.themes) {
    for (final scenario in [
      ('Magical Shard', const Size(1100, 900), 1.0),
      ('Magical Shard', const Size(1100, 900), 2.0),
      ('Magical Shard', const Size(720, 600), 1.0),
      ('Remnants of Mystic Beasts', const Size(1100, 620), 1.0),
      ('Remnants of Mystic Beasts', const Size(1100, 620), 2.0),
    ]) {
      final (name, size, textScale) = scenario;
      testWidgets('$name scrolling stays stable ${spec.id} $textScale $size', (
        tester,
      ) async {
        tester.view.physicalSize = size;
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
        final info = book.itemInfoFor(name, mode: CraftMode.processing)!;
        await tester.pumpWidget(
          MaterialApp(
            theme: spec.materialTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 180, left: 24),
                    child: AnchoredPopover(
                      overlayId: 'scroll-stability',
                      placement: AnchoredPopoverPlacement.beside,
                      preferredWidth: 700,
                      maximumHeight: 850,
                      contentSizedWidth: true,
                      popoverBuilder: (context, close) => ItemReferenceCard(
                        controller: book,
                        mode: CraftMode.processing,
                        name: name,
                        info: info,
                        spec: spec,
                        maxWidth: 700,
                        onClose: close,
                      ),
                      anchorBuilder: (context, toggle, showing) => TextButton(
                        onPressed: toggle,
                        child: const Text('Open item'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open item'));
        await tester.pumpAndSettle();
        final popup = find.byType(ItemReferenceCard);
        final scrollable = find
            .descendant(
              of: name == 'Remnants of Mystic Beasts'
                  ? find.byKey(const ValueKey('exchange-list'))
                  : popup,
              matching: find.byType(Scrollable),
            )
            .first;
        final position = tester.state<ScrollableState>(scrollable).position;
        expect(position.maxScrollExtent, greaterThan(0));
        final rect = tester.getRect(popup);
        for (final fraction
            in (name == 'Magical Shard' ? [.25, .75, 1.0] : [.2, .5])) {
          final target = position.maxScrollExtent * fraction;
          position.jumpTo(target);
          for (var frame = 0; frame < 24; frame++) {
            // Stock/text/layout invalidations must not make a stationary reading
            // viewport clamp the offset to a temporary measurement height.
            if (frame % 8 == 0) {
              tester
                  .renderObject(
                    find.byKey(const ValueKey('attached-reference-scroll')),
                  )
                  .parent!
                  .markNeedsLayout();
            }
            await tester.pump(const Duration(milliseconds: 8));
            expect(
              position.pixels,
              closeTo(target, .01),
              reason: 'No replay/jump at $fraction, frame $frame',
            );
            expect(tester.getRect(popup), rect);
            expect(tester.takeException(), isNull);
          }
        }
        position.jumpTo(0);
        await tester.pump();
        for (var tick = 0; tick < 6; tick++) {
          final expected = (position.pixels + 80).clamp(
            0.0,
            position.maxScrollExtent,
          );
          await tester.sendEventToBinding(
            PointerScrollEvent(
              viewId: tester.view.viewId,
              kind: PointerDeviceKind.mouse,
              position: tester.getRect(scrollable).center,
              scrollDelta: const Offset(0, 80),
            ),
          );
          var previous = position.pixels;
          for (var frame = 0; frame < 45; frame++) {
            await tester.pump(const Duration(milliseconds: 8));
            expect(
              position.pixels,
              greaterThanOrEqualTo(previous - .01),
              reason: 'Wheel tick $tick moved backwards on frame $frame',
            );
            expect(position.pixels, lessThanOrEqualTo(expected + .01));
            previous = position.pixels;
            expect(tester.getRect(popup), rect);
            expect(tester.takeException(), isNull);
          }
          expect(position.pixels, closeTo(expected, .01));
        }
        await tester.tap(find.text('Open item'));
        await tester.pumpAndSettle();
        expect(popup, findsNothing);
      });
    }
  }
}
