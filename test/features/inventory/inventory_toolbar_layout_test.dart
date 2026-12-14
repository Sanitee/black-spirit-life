import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/features/inventory/inventory.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  setUpAll(() async {
    if (Platform.isWindows) await loadNativePreviewFonts();
  });
  for (final (width, scale) in [(1540.0, 1.0), (1000.0, 1.0), (1350.0, 2.0)]) {
    testWidgets('Inventory toolbar and material groups at width $width', (
      tester,
    ) async {
      configureApplicationTestSurface(
        tester,
        Size(width, scale == 1 ? 940 : 1100),
        textScaleFactor: scale,
      );
      final original = (await tester.runAsync(
        () => ApplicationTestHarness.create(
          backgroundId: SakuraNightGardenSpec.theme.id,
        ),
      ))!;
      final harness = original.rebindControllerInCurrentZone();
      await tester.runAsync(original.disposeControllerOnly);
      const screen = ValueKey('inventory-capture');
      try {
        await tester.pumpWidget(
          RepaintBoundary(
            key: screen,
            child: BdoCraftPlannerApp(
              enableOpportunityAutoCheck: false,
              applicationFuture: Future.value(harness.bundle),
              marketGateway: const EmptyMarketGateway(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ShellDestination.inventory.actionKey));
        await tester.pumpAndSettle();
        final all = find.byKey(InventoryActionKeys.filter('all'));
        await tester.tap(all);
        await tester.pumpAndSettle();
        final search = tester.getRect(find.byKey(InventoryActionKeys.i01));
        final filters = tester.getRect(all);
        final paste = tester.getRect(
          find.byKey(InventoryActionKeys.pasteScreenshot),
        );
        final choose = tester.getRect(
          find.byKey(InventoryActionKeys.chooseScreenshot),
        );
        expect(paste.bottom, lessThan(search.top));
        expect(paste.right, lessThan(choose.left));
        if (width > 1200 && scale == 1) {
          expect(filters.center.dy, closeTo(search.center.dy, 1));
        } else {
          expect(filters.top, greaterThan(search.bottom));
        }
        final firstGroup = tester.getRect(find.text('Blood Group 1'));
        final category = tester.getRect(find.text('Animal materials'));
        final firstCard = tester.getRect(
          find.byKey(const ValueKey('inventory-row:Cheetah Dragon Blood')),
        );
        expect(firstGroup.top - category.bottom, greaterThanOrEqualTo(38));
        expect(firstCard.top - firstGroup.bottom, inInclusiveRange(6, 12));
        final directory = Platform.environment['BSL_INVENTORY_CAPTURE_DIR'];
        if (directory != null) {
          await tester.runAsync(
            () => Future.wait([
              for (final node in find.byType(Image).evaluate())
                precacheImage((node.widget as Image).image, node),
            ]),
          );
          await tester.pumpAndSettle();
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(screen),
          );
          await tester.runAsync(() async {
            await Directory(directory).create(recursive: true);
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '$directory/inventory-${width.toInt()}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        final secondGroup = find.text('Blood Group 2');
        await tester.scrollUntilVisible(
          secondGroup,
          100,
          scrollable: find.ancestor(
            of: find.text('Blood Group 1'),
            matching: find.byType(Scrollable),
          ).first,
        );
        final lastCard = tester.getRect(
          find.byKey(const ValueKey('inventory-row:Wolf Blood')),
        );
        expect(
          tester.getTopLeft(secondGroup).dy - lastCard.bottom,
          greaterThanOrEqualTo(36),
        );
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(harness.dispose);
      }
    });
  }
}
