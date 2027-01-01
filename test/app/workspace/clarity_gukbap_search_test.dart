import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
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
  final capture = Platform.environment['BSL_CAPTURE'];
  if (Platform.isWindows) {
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
    'Find Gukbap meals by their Fitness levels',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(
          backgroundId: theme.id,
          activeMode: CraftMode.cooking,
          view: 'plan',
        ),
      ))!;
      final app = h.bundle.controller;
      app.setResourceMapNodeNetworkPreferences(
        app.resourceMapNodeNetworkPreferences.value.copyWith(
          contributionPointBudget: 600,
        ),
      );
      final cook = app.modes[CraftMode.cooking]!;
      cook.updateState(
        (s) => s.copyWith(
          cookingMastery: 1894,
          ignoreIngredientInventory: false,
          target: 'Beer',
          want: 100,
        ),
      );
      for (final entry in const {
        'Pork': 11,
        'Wheat': 265,
        'Sugar': 436,
        'Apple': 428,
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
            '$capture/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Finder keyed(String key) => find.byKey(ValueKey(key));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await settle();
      }

      Future<void> query(String text) async {
        await t.enterText(
          find.descendant(
            of: keyed('lantern-input'),
            matching: find.byType(TextField),
          ),
          text,
        );
        await settle();
      }

      try {
        await settle();
        await tap(keyed('lantern-open'));
        final guide = keyed('gukbap-fitness');
        expect(guide, findsNothing);
        for (final name in ['gukbap', 'COOKBOOK']) {
          await query(name);
          if (!GukbapLab.enabled) {
            expect(guide, findsNothing);
            continue;
          }
          expect(guide, findsOneWidget);
          for (final meal in GukbapLab.meals) {
            expect(keyed('lantern-hit-${meal.name}'), findsOneWidget);
          }
          for (final stat in ['Breath', 'Strength', 'Health']) {
            expect(
              find.descendant(of: guide, matching: find.text(stat)),
              findsOneWidget,
            );
          }
        }
        if (!GukbapLab.enabled) return;
        await query('gukbap');
        expect(keyed('lantern-product-Special: Moodle Gukbap'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle();
        expect(
          keyed('lantern-product-Special: Dalbeol Gukbap'),
          findsOneWidget,
        );
        await tap(keyed('lantern-hit-Yukjo Gukbap'));
        expect(keyed('lantern-ingredient-Pork'), findsOneWidget);
        expect(keyed('lantern-product-Special: Yukjo Gukbap'), findsOneWidget);
        await snap('finder-gukbap');
        await tap(keyed('lantern-product-Special: Yukjo Gukbap'));
        expect(guide, findsNothing);
        expect(keyed('lantern-ingredient-Yukjo Gukbap'), findsOneWidget);
        await tap(find.byIcon(Icons.arrow_back_rounded).last);
        expect(guide, findsOneWidget);
        expect(keyed('lantern-ingredient-Pork'), findsOneWidget);
        await query('cookbook');
        await tap(keyed('lantern-hit-Special: Yukjo Gukbap'));
        await snap('finder-cookbook');
        expect(keyed('lantern-ingredient-Yukjo Gukbap'), findsOneWidget);
        t.view.physicalSize = const Size(1024, 736);
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await settle();
        await snap('finder-cookbook-small');
        expect(
          keyed('lantern-hit-Special: Yukjo Gukbap').hitTestable(),
          findsOneWidget,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await settle();
        expect(keyed('lantern-ingredient-Bukpo Gukbap'), findsOneWidget);
        await query('Pork');
        expect(guide, findsNothing);
        await query('Special: Yukjo Gukbap');
        expect(guide, findsNothing);
        expect(keyed('lantern-ingredient-Yukjo Gukbap'), findsOneWidget);
        await query('cookbook');
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle();
        expect(keyed('lantern-search'), findsNothing);
        expect(find.text('Moodle Gukbap'), findsWidgets);
        expect(cook.state.value.target, 'Beer');

        // Start from another mode. Right-click a Special that isn't highlighted.
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        app.switchMode(CraftMode.alchemy);
        await settle();
        await tap(keyed('lantern-open'));
        await query('cookbook');
        const special = 'Special: Dalbeol Gukbap';
        final cell = keyed('lantern-hit-$special');
        await t.ensureVisible(cell);
        await settle();
        final art = find.descendant(
          of: cell,
          matching: find.byType(RecipeBookItemInfoHover),
        );
        final mouse = await t.createGesture(
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await mouse.addPointer(location: Offset.zero);
        final point = t.getCenter(art);
        final health = find.descendant(
          of: keyed('lantern-hit-Special: Byeot County Gukbap'),
          matching: find.byType(RecipeBookItemInfoHover),
        );
        await mouse.moveTo(t.getCenter(health));
        await settle();
        final healthInfo = find.byKey(
          RecipeBookKeys.itemInfo('Special: Byeot County Gukbap'),
        );
        expect(healthInfo, findsOneWidget);
        expect(t.getRect(healthInfo).overlaps(t.getRect(health)), isFalse);
        await snap('finder-health');
        await mouse.moveTo(point);
        await settle();
        expect(find.byKey(RecipeBookKeys.itemInfo(special)), findsOneWidget);
        await snap('finder-hover');
        expect(cook.state.value.target, 'Beer');
        await mouse.down(point);
        await mouse.up();
        await settle();
        expect(find.byKey(RecipeBookKeys.itemInfo(special)), findsNothing);
        await snap('finder-menu');
        await tap(find.text('Set planner target'));
        await mouse.moveTo(Offset.zero);
        expect(keyed('lantern-search'), findsNothing);
        expect(app.activeMode.value, CraftMode.cooking);
        expect(cook.state.value.target, special);

        await tap(keyed('lantern-open'));
        await query('Yukjo Gukbap');
        final hero = find.descendant(
          of: find.byKey(const ValueKey('gukbap-hero:Yukjo Gukbap')),
          matching: find.byType(RecipeBookItemInfoHover),
        );
        await mouse.moveTo(t.getCenter(hero));
        await settle();
        await snap('finder-single-hover');
        await tap(find.text('Set planner target').last);
        expect(keyed('lantern-search'), findsNothing);
        expect(cook.state.value.target, 'Yukjo Gukbap');
        await mouse.removePointer();
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip: !const bool.fromEnvironment('BSL_LOCAL_BETA'),
  );
}
