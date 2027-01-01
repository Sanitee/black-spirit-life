import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
  final capture = Platform.environment['BSL_LANTERN_CAPTURE'];
  if (capture != null) {
    setUpAll(() async {
      await loadNativePreviewFonts();
      await (FontLoader('BSLProcessing')..addFont(
            File(
              'assets/fonts/processing.otf',
            ).readAsBytes().then(ByteData.sublistView),
          ))
          .load();
    });
  }
  testWidgets(
    'Find items, recipes and fish without page hits or changing the active target',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      app.setResourceMapNodeNetworkPreferences(
        app.resourceMapNodeNetworkPreferences.value.copyWith(
          contributionPointBudget: 600,
        ),
      );
      final cook = app.modes[CraftMode.cooking]!;
      cook.updateState(
        (s) =>
            s.copyWith(cookingMastery: 1894, ignoreIngredientInventory: true),
      );
      for (final entry in const {
        'Essence of Liquor': 9730,
        'Strawberry': 4865,
        'Mineral Water': 24325,
        'Vedelona': 375,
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
            '$capture/finder-$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> tap(Finder f) async {
        await t.tap(f);
        await settle();
      }

      Finder keyed(String key) => find.byKey(ValueKey(key));
      final original = cook.state.value.target;
      Future<void> replaceQuery(String text) async {
        await t.enterText(
          find.descendant(
            of: keyed('lantern-input'),
            matching: find.byType(TextField),
          ),
          text,
        );
        await settle();
      }

      Future<void> search(String text, {bool hotkey = false}) async {
        if (hotkey) {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.keyK);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await settle();
        } else {
          await tap(keyed('lantern-open'));
        }
        expect(keyed('lantern-search'), findsOneWidget);
        await replaceQuery(text);
      }

      try {
        await settle();
        if (const bool.fromEnvironment('BSL_LOCAL_BETA')) {
          await tap(keyed('top-workspace-tab-market'));
        }
        await search('');
        expect(find.text('Find an item, recipe or fish'), findsOneWidget);
        expect(keyed('lantern-hit-Craft Planner'), findsNothing);
        expect(keyed('lantern-hit-Inventory'), findsNothing);
        expect(keyed('lantern-hit-Recipe Book'), findsNothing);
        final fullHeight = t.getSize(keyed('lantern-search')).height;
        await snap('opening');
        if (const bool.fromEnvironment('BSL_GUKBAP_LAB')) {
          await replaceQuery('Bukpo Gukbap');
          expect(t.widget<Text>(keyed('lantern-use-count')).data, '1');
          expect(
            keyed('lantern-product-Special: Bukpo Gukbap'),
            findsOneWidget,
          );
          await snap('bukpo');
        }
        await replaceQuery('Barley Flour');
        expect(keyed('lantern-product-Barley Dough'), findsOneWidget);
        await snap('barley-flour');
        await replaceQuery('Vedelona');
        await snap('vedelona');
        expect(
          t.widget<InventoryCountBadge>(keyed('lantern-owned')).owned,
          375,
        );
        expect(t.widget<Text>(keyed('lantern-use-count')).data, '30');
        expect(find.textContaining('worker node'), findsWidgets);
        final head = keyed(
          "lantern-product-Artisan's Special Stuffed Baby Belladonna Elephant Head",
        );
        expect(
          find.descendant(of: head, matching: find.byType(NeedCountBadge)),
          findsOneWidget,
        );
        expect(find.text('Need 10'), findsWidgets);
        await t.ensureVisible(head);
        await settle();
        await tap(head);
        expect(keyed('lantern-action-Recipe Book'), findsOneWidget);
        expect(keyed('lantern-ingredient-Vedelona'), findsOneWidget);
        await tap(find.byIcon(Icons.arrow_back_rounded).last);
        final detail = find.descendant(
          of: keyed('lantern-search'),
          matching: find.byType(CustomScrollView),
        );
        final workshop = keyed('lantern-product-Kamasylvia Drawers');
        expect(workshop, findsNothing);
        await t.scrollUntilVisible(
          workshop,
          230,
          scrollable: find
              .descendant(of: detail, matching: find.byType(Scrollable))
              .first,
        );
        await settle();
        await snap('uses-scrolled');
        await tap(workshop);
        expect(keyed('lantern-action-Recipe Book'), findsNothing);
        expect(keyed('lantern-action-Market'), findsNothing);
        expect(find.textContaining('Grána 2'), findsWidgets);
        expect(find.text('Vedelona ×75'), findsOneWidget);
        await snap('workshop');
        await tap(find.byIcon(Icons.arrow_back_rounded).last);
        expect(workshop.hitTestable(), findsOneWidget);
        final workshopY = t.getCenter(workshop).dy;
        await t.ensureVisible(keyed('lantern-action-Market'));
        await settle();
        await tap(keyed('lantern-action-Market'));
        expect(keyed('lantern-search'), findsNothing);
        await tap(keyed('app-title-return'));
        expect(keyed('lantern-hit-Vedelona'), findsOneWidget);
        expect(t.getCenter(workshop).dy, closeTo(workshopY, .5));
        await replaceQuery('DoesNotExist123');
        expect(find.text('No matches'), findsOneWidget);
        await replaceQuery('Corn');
        final beer = keyed('lantern-product-Beer');
        await t.scrollUntilVisible(
          beer,
          160,
          scrollable: find
              .descendant(of: detail, matching: find.byType(Scrollable))
              .first,
        );
        await settle();
        await tap(beer);
        expect(keyed('lantern-ingredient-Corn'), findsOneWidget);
        expect(find.text('Corn ×5'), findsOneWidget);
        await snap('corn-beer');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await search('Coconut', hotkey: true);
        await snap('coconut');
        expect(keyed('lantern-action-Market'), findsOneWidget);
        expect(find.textContaining('worker node'), findsWidgets);
        await tap(keyed('lantern-hit-Coconut Cocktail'));
        await snap('cocktail');
        await t.ensureVisible(keyed('lantern-ingredient-Mineral Water'));
        await settle();
        await tap(keyed('lantern-ingredient-Mineral Water'));
        expect(keyed('lantern-action-Find vendor'), findsOneWidget);
        expect(
          find.textContaining('NPC  30', findRichText: true),
          findsOneWidget,
        );
        await snap('water');
        await tap(find.byIcon(Icons.arrow_back_rounded).last);
        expect(keyed('lantern-ingredient-Mineral Water'), findsOneWidget);
        await t.ensureVisible(keyed('lantern-action-Market'));
        await settle();
        await tap(keyed('lantern-action-Market'));
        expect(cook.state.value.target, original);
        await snap('browse');
        expect(find.textContaining('Coconut Cocktail'), findsWidgets);
        await search('extra crystal');
        expect(keyed('lantern-hit-Crystal Extraction Tool'), findsOneWidget);
        await t.ensureVisible(keyed('lantern-action-Recipe Book'));
        await tap(keyed('lantern-action-Recipe Book'));
        await snap('recipe');
        expect(app.active.mode, CraftMode.processing);
        expect(find.textContaining('Crystal Extraction Tool'), findsWidgets);
        await search('Mineral Water');
        await t.ensureVisible(keyed('lantern-action-Inventory'));
        await tap(keyed('lantern-action-Inventory'));
        expect(app.active.state.value.view, 'inventory');
        await snap('inventory');
        expect(find.text('Mineral Water'), findsWidgets);
        await tap(keyed('app-title-return'));
        expect(keyed('lantern-hit-Mineral Water'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        expect(app.active.commitInventory('Mineral Water', '4321'), isTrue);
        await settle();
        await search('mineral water');
        await snap('stock-update');
        expect(
          t.widget<InventoryCountBadge>(keyed('lantern-owned')).owned,
          4321,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await search('');
        expect(keyed('lantern-hit-Mineral Water'), findsOneWidget);
        expect(keyed('lantern-hit-Inventory'), findsNothing);
        for (final page in [
          'Imperial',
          'Market',
          'Fishing Journal',
          'Fish Map',
          'Add haul',
          'Failstacks',
        ]) {
          await replaceQuery(page);
          expect(keyed('lantern-hit-$page'), findsNothing);
        }
        await replaceQuery('fish enjoyers');
        expect(find.text('No matches'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle();
        expect(keyed('lantern-search'), findsOneWidget);
        // Compare two nonempty queries in the same dialog, with the clear
        // button present on both. Its height differs from a blank input.
        final inputTop = t.getTopLeft(keyed('lantern-input'));
        await replaceQuery('Koi');
        expect(keyed('lantern-hit-Koi'), findsOneWidget);
        expect(keyed('lantern-hit-Appearance'), findsNothing);
        expect(keyed('lantern-action-Fish Map'), findsOneWidget);
        expect(keyed('lantern-owned'), findsNothing);
        expect(find.text('Prize · Rod'), findsOneWidget);
        expect(t.getTopLeft(keyed('lantern-input')), inputTop);
        expect(t.getSize(keyed('lantern-search')).height, lessThan(fullHeight));
        await snap('koi');
        await replaceQuery('sea bass');
        expect(keyed('lantern-hit-Sea Bass'), findsOneWidget);
        expect(keyed('lantern-hit-Golden Sea Bass'), findsOneWidget);
        await snap('sea-bass');
        await replaceQuery('Dried Surfperch');
        expect(keyed('lantern-hit-Dried Surfperch'), findsOneWidget);
        expect(keyed('lantern-action-Inventory'), findsOneWidget);
        await replaceQuery('820999');
        expect(keyed('lantern-hit-Koi'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle();
        expect(keyed('lantern-search'), findsNothing);
        await tap(keyed('app-title-return'));
        expect(keyed('lantern-hit-Koi'), findsOneWidget);
        expect(find.text('820999'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await tap(keyed('top-workspace-tab-market'));
        expect(keyed('app-title-return'), findsNothing);
        expect(keyed('lantern-search'), findsNothing);
        await search('');
        expect(keyed('lantern-hit-Koi'), findsOneWidget);
        expect(keyed('lantern-hit-Fish Map'), findsNothing);
        await snap('recent');
        t.view.physicalSize = const Size(1200, 752);
        t.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await settle();
        await replaceQuery('Albacore');
        expect(keyed('lantern-action-Fish Map').hitTestable(), findsOneWidget);
        await snap('large-fish');
        await replaceQuery('Coconut Cocktail');
        await snap('compact');
        await replaceQuery('Vedelona');
        await t.ensureVisible(head);
        await settle();
        await snap('large-uses');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        expect(keyed('lantern-search'), findsNothing);
        expect(cook.state.value.target, original);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_ATELIER_TRIAL') ||
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW') ||
        !const bool.fromEnvironment('BSL_MARKET_TRIAL'),
  );
}
