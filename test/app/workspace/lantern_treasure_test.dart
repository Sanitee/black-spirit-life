import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

final class _Offline implements OpportunityMarketTransport {
  @override
  Future<OpportunityHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    Future<void>? abortTrigger,
  }) async => OpportunityHttpResponse(
    statusCode: 200,
    bytes: Uint8List.fromList('{"resultCode":0,"resultMsg":""}'.codeUnits),
  );
  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_TREASURE_CAPTURE'];
  if (capture != null) setUpAll(loadNativePreviewFonts);
  testWidgets(
    'Treasure crafts keeps both skill headings and ingredient previews legible',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      for (final entry in const {
        'Sugar': 523854,
        'Salt': 125860,
        'Mineral Water': 789500,
        'Olive Oil': 208550,
        'Leavening Agent': 320652,
        'Potato': 415665,
        'Strawberry': 289962,
        'Chicken Meat': 399500,
        'Onion': 239700,
        'Essence of Liquor': 127300,
        'Cooking Honey': 190950,
        'Fig': 127585,
        'Corn Dough': 76551,
        'Egg': 22532,
        'Silver Azalea': 99980,
        'Purified Water': 153000,
        'Weeds': 147310,
        'Clear Liquid Reagent': 45438,
        'Sunrise Herb': 45065,
        'Pure Powder Reagent': 45650,
        'Cloud Mushroom': 28906,
        'Ash Sap': 25864,
        'Birch Sap': 15040,
        'Wolf Blood': 33976,
        'Dwarf Mushroom': 26282,
      }.entries) {
        expect(
          app.active.commitInventory(entry.key, entry.value.toString()),
          isTrue,
        );
      }
      final market = SharedMarketRepository(
        transport: _Offline(),
        requestSpacing: Duration.zero,
      );
      final boundary = GlobalKey();
      await t.pumpWidget(
        AppOverlayCoordinatorHost(
          child: ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.materialTheme(),
              builder: (_, child) =>
                  RepaintBoundary(key: boundary, child: child!),
              home: Scaffold(
                body: ApplicationWorkspace(
                  bundle: h.bundle,
                  marketGateway: const EmptyMarketGateway(),
                  sharedMarket: market,
                  enableOpportunityAutoCheck: false,
                  enableBetaUpdates: false,
                  diagnosticDeferFishPrewarm: true,
                  fishMapWorkspace: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 9; i++) {
          await t.pump(const Duration(milliseconds: 100));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(t.takeException(), isNull);
      }

      Future<void> snap(String name) async {
        if (capture == null) return;
        final layer =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await layer.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$capture/treasure-$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> tap(Finder f) async {
        await t.tap(f);
        await settle();
      }

      Finder keyed(String key) => find.byKey(ValueKey(key));

      try {
        await settle();
        await tap(keyed('top-workspace-tab-planner'));
        await tap(keyed('trial-treasure'));
        await settle();
        for (final (name, width, height, scale) in [
          ('desktop', 1570.0, 980.0, 1.0),
          ('compact', 1200.0, 752.0, 1.0),
          ('large-text', 1200.0, 752.0, 1.4),
        ]) {
          t.view.physicalSize = Size(width, height);
          t.platformDispatcher.textScaleFactorTestValue = scale;
          await settle();
          await snap(name);
          final title = find.text('Treasure crafts');
          expect(title, findsOneWidget);
          expect(
            t.widget<Text>(title).style!.fontSize,
            greaterThanOrEqualTo(32),
          );
          for (final skill in ['Cooking', 'Alchemy']) {
            final heading = find.descendant(
              of: keyed(skill),
              matching: find.text(skill),
            );
            expect(heading, findsOneWidget);
            expect(
              t.widget<Text>(heading).style!.fontSize,
              greaterThanOrEqualTo(28),
            );
            expect(
              t.getRect(heading).bottom,
              lessThan(t.getRect(keyed(skill)).bottom),
            );
          }
          // A larger font can put the second recipe outside the viewport.
          for (final dish in [
            'Vinegar',
            if (scale == 1) 'Beer',
            'Pure Powder Reagent',
          ]) {
            final recipe = keyed('skill-recipe-$dish');
            final art = find.descendant(
              of: recipe,
              matching: find.byType(ItemIconFrame),
            );
            expect(art, findsNWidgets(5));
            if (scale == 1 && capture != null) {
              expect(t.getSize(recipe).height, lessThan(76));
            }
            for (final item in art.evaluate().skip(1)) {
              final size = item.size!;
              expect(size.width, greaterThanOrEqualTo(32));
              expect(size.height, size.width);
            }
          }
        }
        t.view.physicalSize = const Size(1570, 980);
        t.platformDispatcher.textScaleFactorTestValue = 1;
        await settle();
        await t.enterText(
          find.descendant(
            of: keyed('treasure-search'),
            matching: find.byType(EditableText),
          ),
          'Aloe Cookie',
        );
        await settle();
        await tap(keyed('skill-recipe-Aloe Cookie'));
        final aloe = keyed('treasure-ingredient-Aloe');
        for (final badge in [MissingIngredientMark, InventoryCountBadge]) {
          expect(
            find.descendant(of: aloe, matching: find.byType(badge)),
            findsOneWidget,
          );
        }
        await snap('shortage');
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await settle();
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_ATELIER_TRIAL') ||
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW') ||
        !const bool.fromEnvironment('BSL_MARKET_EXCHANGE_TRIAL'),
  );
}
