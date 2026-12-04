import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_inventory_input.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_shared.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  const name = '[Party] Harmony Draught - Demihuman';
  for (final spec in RetainedThemeRegistry.themes) {
    for (final view in [(1060.0, 1.0), (1440.0, 2.0), (720.0, 1.0)]) {
      for (final bonus in [false, true]) {
        testWidgets('adaptive ${bonus ? "Bonus" : "Recipe"} ${spec.id} $view', (
          tester,
        ) async {
          tester.view.physicalSize = Size(view.$1, 1400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final app = fixture.controller(
            catalog,
            CraftMode.alchemy,
            name,
            10000,
          );
          addTearDown(app.dispose);
          final mode = app.active;
          final actions = PlannerExternalActions(
            openRecipeBook: (_) {},
            copyName: (_) async {},
            checkPrices: (_) async => throw StateError('No live market'),
          );
          await tester.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('screen'),
              child: AppOverlayCoordinatorHost(
                child: MaterialApp(
                  theme: spec.materialTheme(),
                  home: ThemeSpecScope(
                    spec: spec,
                    child: MediaQuery(
                      data: MediaQueryData(
                        size: Size(view.$1, 1400),
                        textScaler: TextScaler.linear(view.$2),
                      ),
                      child: Scaffold(
                        backgroundColor: spec.palette.canvas,
                        body: bonus
                            ? BonusView(
                                controller: mode,
                                externalActions: actions,
                              )
                            : PlannerView(
                                controller: mode,
                                externalActions: actions,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final before = app.documentSnapshot.toJson();
          final chooser = find.byType(PlannerTargetChooser);
          final field = find.descendant(
            of: chooser,
            matching: find.byType(EditableText),
          );
          final editable = tester.widget<EditableText>(field);
          final render = tester.state<EditableTextState>(field).renderEditable;
          final painter = TextPainter(
            text: TextSpan(
              text: editable.controller.text,
              style: editable.style,
            ),
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.linear(view.$2),
          )..layout();
          expect(render.size.width, greaterThanOrEqualTo(painter.width + 2));
          painter.dispose();
          final clear = find.descendant(
            of: chooser,
            matching: find.byType(AppSearchClear),
          );
          final icon = find.descendant(
            of: clear,
            matching: find.byType(IconButton),
          );
          expect(tester.getSize(icon), const Size(28, 28));
          expect(tester.widget<IconButton>(icon).tooltip, isNull);
          expect(
            tester.getCenter(icon).dy,
            closeTo(tester.getCenter(field).dy, 1),
          );
          final command = find.byWidgetPredicate(
            (w) =>
                w.runtimeType.toString() ==
                (bonus ? '_BonusCommandBand' : '_PlannerCommandBand'),
          );
          final rect = tester.getRect(command);
          expect(rect.right, lessThanOrEqualTo(view.$1 + .1));
          expect(rect.height, lessThan(400));
          expect(tester.takeException(), isNull);
          await capture(
            tester,
            '${bonus ? "bonus" : "recipe"}-${spec.id}-${view.$1.toInt()}-${view.$2}',
            rect,
          );
          await tester.tap(clear);
          await tester.pumpAndSettle();
          expect(editable.controller.text, isEmpty);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          expect(app.documentSnapshot.toJson(), before);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
    for (final scale in [1.0, 2.0]) {
      for (final prices in [false, true]) {
        testWidgets('centered item artwork ${spec.id} $scale prices=$prices', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(1600, 1500);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final app = fixture.controller(
            catalog,
            CraftMode.alchemy,
            name,
            10000,
          );
          addTearDown(app.dispose);
          final mode = app.active;
          mode.commitInventory('Clear Liquid Reagent', '300');
          mode.setPricesVisible(prices);
          mode.replaceMarketValues(
            prices: {for (final row in mode.plan.value.missing) row.name: 1000},
            stock: {for (final row in mode.plan.value.missing) row.name: 300},
            unlistedItemNames: const [],
            fetchedAt: DateTime.now().millisecondsSinceEpoch,
            region: 'eu',
          );
          final before = app.documentSnapshot.toJson();
          await tester.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('screen'),
              child: AppOverlayCoordinatorHost(
                child: MaterialApp(
                  theme: spec.materialTheme(),
                  home: ThemeSpecScope(
                    spec: spec,
                    child: MediaQuery(
                      data: MediaQueryData(
                        size: const Size(1600, 1500),
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: Scaffold(
                        backgroundColor: spec.palette.canvas,
                        body: PlannerView(
                          controller: mode,
                          externalActions: PlannerExternalActions(
                            openRecipeBook: (_) {},
                            copyName: (_) async {},
                            checkPrices: (_) async =>
                                throw StateError('No live market'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          var checked = 0;
          for (final row in mode.plan.value.missing) {
            final icon = find.byKey(
              ValueKey('planner-need-leading:${row.key}'),
            );
            if (icon.evaluate().isEmpty) continue;
            final body = find.byKey(ValueKey('planner-need-body:${row.key}'));
            expect(
              tester.getCenter(icon).dy,
              closeTo(tester.getCenter(body).dy, .5),
            );
            expect(tester.getSize(icon), const Size(48, 48));
            checked++;
          }
          expect(checked, greaterThan(1));
          for (final element in find.byType(PlannerInventoryInput).evaluate()) {
            final input = element.widget as PlannerInventoryInput;
            final inputFinder = find.byWidget(input);
            final details = find.byKey(
              ValueKey('planner-queue-details:${input.itemName}'),
            );
            expect(
              tester.getCenter(inputFinder).dy,
              closeTo(tester.getCenter(details).dy, .5),
            );
          }
          expect(tester.takeException(), isNull);
          await capture(
            tester,
            'icons-${spec.id}-$scale-$prices',
            const Rect.fromLTWH(0, 0, 1600, 1250),
          );
          expect(app.documentSnapshot.toJson(), before);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
}

Future<void> capture(WidgetTester tester, String name, Rect rect) async {
  final directory = Platform.environment['BSL_ADAPTIVE_CAPTURE'];
  if (directory == null) return;
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('screen')),
  );
  await tester.runAsync(() async {
    final picture = await (boundary.debugLayer! as OffsetLayer).toImage(
      rect,
      pixelRatio: 1.25,
    );
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$directory/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    picture.dispose();
  });
}
