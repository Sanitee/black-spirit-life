import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_controller.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_theme.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/mystic_beast_exchanges.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info_view.dart';
import 'package:bdo_craft_planner_flutter/features/shared/item_source_navigation_scope.dart';
import 'package:bdo_craft_planner_flutter/features/shared/mode_item_icon.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  setUpAll(_loadFonts);
  for (final spec in [
    SakuraNightGardenSpec.theme,
    StandardSpec.theme,
    IlluminatedLedgerSpec.theme,
  ]) {
    for (final config in [
      (width: 1100.0, height: 1100.0, scale: 1.0, five: true),
      (width: 640.0, height: 1100.0, scale: 1.0, five: true),
      (width: 860.0, height: 1100.0, scale: 2.0, five: false),
      (width: 1100.0, height: 760.0, scale: 1.0, five: true),
      (width: 1100.0, height: 520.0, scale: 1.0, five: false),
      (width: 860.0, height: 2000.0, scale: 2.0, five: true),
    ]) {
      for (final name in ['Remnants of Mystic Beasts', 'Mystical Parchment']) {
        final label =
            '${name.split(" ").first}-${spec.id}-${config.width.toInt()}x${config.height.toInt()}-${config.scale}';
        testWidgets(label, (tester) async {
          final harness = (await tester.runAsync(
            ApplicationTestHarness.create,
          ))!;
          final controller = (await tester.runAsync(() async {
            final controller = OpportunitiesController(
              appController: harness.bundle.controller,
              catalog: CatalogRepository(harness.bundle.catalog),
              directory: Directory(
                '${harness.temporaryDirectory.path}/opportunities',
              ),
            );
            await controller.ready;
            await controller.calculationSettled;
            return controller;
          }))!;
          configureApplicationTestSurface(
            tester,
            Size(config.width, config.height),
            textScaleFactor: config.scale,
          );
          final before = harness.bundle.controller.documentSnapshot;
          final captureKey = GlobalKey();
          PlannerMapLookupRequest? mapRequest;
          final info = controller.itemInfoController.itemInfoFor(name)!;
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: spec.materialTheme(),
              home: ThemeSpecScope(
                spec: spec,
                child: OpportunitiesTheme(
                  child: ItemSourceNavigationScope(
                    openMap: (request) => mapRequest = request,
                    child: Scaffold(
                      backgroundColor: spec.palette.canvasDeep,
                      body: Center(
                        child: RepaintBoundary(
                          key: captureKey,
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: ItemReferenceCard(
                              controller: controller.itemInfoController,
                              mode: harness.bundle.controller.active.mode,
                              name: name,
                              info: info,
                              maxWidth: config.width - 48,
                              spec: spec,
                              onClose: () {},
                            ),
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
          for (final element in find.byType(Image).evaluate().toList()) {
            await tester.runAsync(
              () => precacheImage((element.widget as Image).image, element),
            );
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byKey(ModeItemIconKeys.failure(name)), findsNothing);
          expect(find.text('How to Obtain'), findsOneWidget);
          if (name == 'Remnants of Mystic Beasts') {
            expect(
              find.text('Exchange at Dalishain', findRichText: true),
              findsOneWidget,
            );
            expect(find.textContaining('Towns and cities'), findsNothing);
            final labelBounds = tester.getRect(
              find.text('Exchange at Dalishain', findRichText: true),
            );
            final arrowBounds = tester.getRect(
              find.byKey(const ValueKey('exchange-disclosure')),
            );
            expect(arrowBounds.left - labelBounds.right, closeTo(4, .1));
            expect(arrowBounds.center.dy, closeTo(labelBounds.center.dy, .1));
            expect(arrowBounds.width, 28);
            expect(arrowBounds.height, 28);
            // Hovering the wording must never paint a full-width control.
            final mouse = await tester.createGesture(
              kind: PointerDeviceKind.mouse,
            );
            await mouse.addPointer(location: labelBounds.center);
            await mouse.moveTo(labelBounds.center);
            await tester.pumpAndSettle();
            addTearDown(mouse.removePointer);
            final a = tester.getRect(
              find.byKey(const ValueKey('source-exchange:56221')),
            );
            final b = tester.getRect(
              find.byKey(const ValueKey('source-exchange:65212')),
            );
            final two = config.width == 1100 && config.scale == 1;
            expect(
              b.left > a.left + a.width,
              two,
              reason: '$label two columns',
            );
            if (two) {
              expect(b.top, closeTo(a.top, .1));
              expect(b.height, closeTo(a.height, .1));
            }
            final listBounds = tester.getRect(
              find.byKey(const ValueKey('exchange-list')),
            );
            if (config.five) {
              for (final row in mysticBeastExchanges.take(two ? 10 : 5)) {
                final rect = tester.getRect(
                  find.byKey(ValueKey('source-exchange:${row.id}')),
                );
                expect(rect.top, greaterThanOrEqualTo(listBounds.top - .1));
                expect(
                  rect.bottom,
                  lessThanOrEqualTo(listBounds.bottom + .1),
                  reason: '$label five whole rows: ${row.name}',
                );
              }
            }
            // Search, column labels and the durability note all stay visible.
            if (config.scale == 1) {
              final note = tester.getRect(
                find.text(
                  'Furniture: full durability. Open the received bundle.',
                ),
              );
              expect(note.bottom, lessThanOrEqualTo(config.height - 1));
              expect(
                listBounds.top,
                greaterThan(
                  tester
                      .getRect(find.byKey(const ValueKey('exchange-search')))
                      .bottom,
                ),
              );
            }
          } else {
            expect(find.text('Talishia'), findsOneWidget);
            expect(find.text('Grána · Kamasylvia'), findsOneWidget);
          }
          final bounds = tester.getRect(find.byType(ItemReferenceCard));
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(config.width));
          expect(bounds.bottom, lessThanOrEqualTo(config.height));
          await _capture(tester, captureKey, label);
          if (name == 'Remnants of Mystic Beasts') {
            final fullListHeight = tester
                .getSize(find.byKey(const ValueKey('exchange-list')))
                .height;
            await tester.enterText(
              find.byKey(const ValueKey('exchange-search')),
              'shadow lio',
            );
            await tester.pumpAndSettle();
            final expandedHeight = tester
                .getSize(find.byType(ItemReferenceCard))
                .height;
            final disclosure = find.byKey(
              const ValueKey('exchange-disclosure'),
            );
            await tester.tap(disclosure);
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('exchange-search')), findsNothing);
            expect(find.byKey(const ValueKey('exchange-list')), findsNothing);
            expect(
              find.text(
                'Furniture: full durability. Open the received bundle.',
              ),
              findsNothing,
            );
            expect(
              find.bySemanticsLabel('Show exchanges at Dalishain'),
              findsOneWidget,
            );
            expect(
              tester.getSize(find.byType(ItemReferenceCard)).height,
              lessThan(expandedHeight),
            );
            await _capture(tester, captureKey, '$label-collapsed');
            final editable = tester.widget<EditableText>(
              find.byType(EditableText, skipOffstage: false),
            );
            expect(editable.focusNode.hasFocus, isFalse);
            tester.widget<IconButton>(disclosure).focusNode!.requestFocus();
            await tester.pump();
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('exchange-search')),
              findsOneWidget,
            );
            expect(editable.controller.text, 'shadow lio');
            expect(
              find.bySemanticsLabel('Hide exchanges at Dalishain'),
              findsOneWidget,
            );
            if (config.five) {
              expect(
                find.textContaining('Shadow Lion', findRichText: true),
                findsNWidgets(5),
              );
              final filteredBounds = tester.getRect(
                find.byKey(const ValueKey('exchange-list')),
              );
              for (final match
                  in find
                      .textContaining('Shadow Lion', findRichText: true)
                      .evaluate()) {
                expect(
                  tester.getRect(find.byWidget(match.widget)).bottom,
                  lessThanOrEqualTo(filteredBounds.bottom),
                );
              }
            }
            if (config.five && config.width == 1100 && config.scale == 1) {
              expect(
                tester
                    .getSize(find.byKey(const ValueKey('exchange-list')))
                    .height,
                lessThanOrEqualTo(fullListHeight),
              );
            }
            await tester.enterText(
              find.byKey(const ValueKey('exchange-search')),
              'Breath of',
            );
            await tester.pumpAndSettle();
            expect(
              tester
                  .getSize(find.byKey(const ValueKey('exchange-list')))
                  .height,
              lessThan(fullListHeight),
            );
            await tester.enterText(
              find.byKey(const ValueKey('exchange-search')),
              'master special belladonna',
            );
            await tester.pumpAndSettle();
            expect(
              find.textContaining(
                "Master's Special Stuffed",
                findRichText: true,
              ),
              findsWidgets,
            );
            expect(find.text('150'), findsWidgets);
            expect(tester.takeException(), isNull);
            await tester.enterText(
              find.byKey(const ValueKey('exchange-search')),
              'nonesuch',
            );
            await tester.pumpAndSettle();
            expect(find.text('No matches'), findsOneWidget);
            await tester.tap(find.bySemanticsLabel('Clear search'));
            await tester.pumpAndSettle();
            expect(find.text('No matches'), findsNothing);
            if (config.height == 760) {
              // A smaller window must not leave the list stuck at fewer rows
              // when the user enlarges it again.
              tester.view.physicalSize = Size(config.width, 520);
              await tester.pumpAndSettle();
              expect(
                tester
                    .getSize(find.byKey(const ValueKey('exchange-list')))
                    .height,
                lessThan(fullListHeight),
              );
              expect(tester.takeException(), isNull);
              tester.view.physicalSize = Size(config.width, config.height);
              await tester.pumpAndSettle();
              expect(
                tester
                    .getSize(find.byKey(const ValueKey('exchange-list')))
                    .height,
                closeTo(fullListHeight, .1),
              );
            }
            await tester.drag(
              find.byKey(const ValueKey('exchange-list')),
              const Offset(0, -900),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final list = tester.widget<ListView>(
              find.byKey(const ValueKey('exchange-list')),
            );
            final position = list.controller!.offset;
            expect(position, greaterThan(0));
            await tester.tap(disclosure);
            await tester.pumpAndSettle();
            tester.widget<IconButton>(disclosure).focusNode!.requestFocus();
            await tester.pump();
            await tester.sendKeyEvent(LogicalKeyboardKey.space);
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('exchange-list')), findsOneWidget);
            expect(list.controller!.offset, closeTo(position, .1));
            expect(tester.takeException(), isNull);
          } else {
            final pin = find.byKey(const ValueKey('vendor-map:Talishia'));
            await tester.ensureVisible(pin);
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('source-vendor:Talishia')),
              buttons: kSecondaryMouseButton,
            );
            await tester.pumpAndSettle();
            expect(find.text('Show on map'), findsOneWidget);
            await tester.tap(find.text('Show on map'));
            await tester.pumpAndSettle();
            expect(mapRequest?.vendorId, 'npc:45540:1:location:0');
            expect(mapRequest?.materialName, 'Mystical Parchment');
          }
          expect(harness.bundle.controller.documentSnapshot, same(before));
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() async {
            controller.dispose();
            await harness.dispose();
          });
        });
      }
    }
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String label) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '${Platform.environment["ITEM_REFERENCE_CAPTURE_DIR"]}/$label.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> _loadFonts() async {
  final windows = Platform.environment['WINDIR'] ?? r'C:\Windows';
  var sdk = File(Platform.resolvedExecutable).parent;
  while (!Directory(
    '${sdk.path}/bin/cache/artifacts/material_fonts',
  ).existsSync()) {
    if (sdk.parent.path == sdk.path) {
      throw StateError('Flutter fonts not found');
    }
    sdk = sdk.parent;
  }
  for (final family in <String, List<String>>{
    'Segoe UI': [
      '$windows/Fonts/segoeui.ttf',
      '$windows/Fonts/seguisb.ttf',
      '$windows/Fonts/segoeuib.ttf',
    ],
    'Georgia': ['$windows/Fonts/georgia.ttf', '$windows/Fonts/georgiab.ttf'],
    'Roboto': [
      '${sdk.path}/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
      '${sdk.path}/bin/cache/artifacts/material_fonts/roboto-bold.ttf',
    ],
    'MaterialIcons': [
      '${sdk.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    ],
  }.entries) {
    final loader = FontLoader(family.key);
    for (final path in family.value) {
      loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}
