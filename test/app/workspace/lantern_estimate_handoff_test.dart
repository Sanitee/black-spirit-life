import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/imperial_market_fixture.dart';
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
  final capture = Platform.environment['BSL_COMPARE_CAPTURE'];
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
    'Imperial and Market Picks carry their quote to Planner and back',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      app.active.setMarketRegion('eu');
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
      cook.selectIngredientGrade(
        parentName: 'Coconut Cocktail',
        ingredientName: 'Makgeolli',
        grade: 'blue',
      );
      final grades = cook.state.value.ingredientGrades;
      final swaps = cook.state.value.substituteChoices;
      for (final entry in const {
        'Essence of Liquor': 9730,
        'Strawberry': 4865,
        'Mineral Water': 24325,
      }.entries) {
        expect(
          app.active.commitInventory(entry.key, entry.value.toString()),
          isTrue,
        );
      }
      final market = (await t.runAsync(() async {
        final day = imperialFixtureTime();
        await seedImperialPrices(h.temporaryDirectory, day);
        final repo = SharedMarketRepository(
          cacheStore: OpportunityMarketCacheStore(
            directory: h.temporaryDirectory,
          ),
          utcNow: () => day,
          transport: _Offline(),
          requestSpacing: Duration.zero,
        );
        await repo.ready;
        return repo;
      }))!;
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
            '$capture/handoff-$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> tap(Finder f) async {
        await t.tap(f);
        await settle();
      }

      Finder keyed(String key) => find.byKey(ValueKey(key));
      final send = find.text('Set planner target');
      try {
        await settle();
        if (const bool.fromEnvironment('BSL_LOCAL_BETA')) {
          await tap(keyed('top-workspace-tab-market'));
        }
        await tap(keyed('page-imperial'));
        await tap(find.text('Cook & pack'));
        await snap('cook');
        await tap(find.text('Shopping list'));
        await snap('imperial');
        expect(find.text('×16.200'), findsOneWidget);
        await tap(send);
        expect(app.active, same(cook));
        expect(cook.plan.value.target, 'Coconut Cocktail');
        expect(cook.plan.value.want, 16200);
        final inputs = cook.inputEstimate.value!.inputs;
        expect(inputs['Makgeolli'], (
          name: 'Makgeolli',
          owned: 0,
          quantity: 4865,
        ));
        expect(inputs['Essence of Liquor']!.owned, 9730);
        expect(cook.state.value.ingredientGrades, grades);
        expect(cook.state.value.substituteChoices, swaps);
        await tap(keyed('compare-planner-estimate'));
        await snap('comparison');
        final dialog = keyed('planner-estimate-detail');
        for (final name in [
          'Makgeolli',
          'Full-bodied Makgeolli',
          'Buy 4.865',
          'Use 4.865',
        ]) {
          expect(
            find.descendant(of: dialog, matching: find.text(name)),
            findsOneWidget,
          );
        }
        // Both Makgeolli and Strawberry require 4,865 units directly.
        expect(
          find.descendant(of: dialog, matching: find.text('Need 4.865')),
          findsNWidgets(2),
        );
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await tap(keyed('app-title-return'));
        expect(find.text('×16.200'), findsOneWidget);
        expect(find.text('Show stock'), findsOneWidget);
        await snap('return');
        await tap(keyed('page-picks'));
        await t.ensureVisible(send);
        await settle();
        await tap(send);
        expect(app.active.inputEstimate.value!.source, 'Market Picks');
        expect(app.active.inputEstimate.value!.inputs, isNotEmpty);
        await tap(keyed('app-title-return'));
        expect(find.text('Buyers waiting'), findsOneWidget);
        if (const bool.fromEnvironment('BSL_ATELIER_TRIAL')) {
          app.updateDocument(
            (d) => d.copyWith(
              marketTax: d.marketTax.copyWith(
                valuePack: true,
                familyFameBonus: 0.015,
              ),
            ),
          );
          await settle();
          final search = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'Find a recipe',
          );
          await t.enterText(search, 'Blue Tidal Draught');
          await settle();
          await t.tap(
            keyed('market-pick-title-Blue Tidal Draught'),
            buttons: kSecondaryMouseButton,
          );
          final action = find.descendant(
            of: find.byWidgetPredicate((w) => w is PopupMenuItem),
            matching: find.text('Set planner target'),
          );
          // The first context menu waits for the bundled map index.
          for (var i = 0; i < 30 && action.evaluate().isEmpty; i++) {
            await settle();
          }
          await settle();
          await snap('menu');
          await tap(action);
          final mode = app.active;
          expect(mode.state.value.want, 217);
          expect(mode.marketBatches.map((e) => e.crafts), [153, 64]);
          final split = mode.plan.value.steps.single;
          final totals = {
            for (final row in split.ingredients) row.name: row.need,
          };
          expect(totals['Elixir of Flowing Time'], 3672);
          expect(totals['Elixir of Time'], 4608);
          expect(totals["Fisher's Elixir"], 15624);
          expect(find.text('Completed 1'), findsNothing);
          await snap('split');
          t.view.physicalSize = const Size(1024, 710);
          await settle();
          await snap('split-small');
          t.view.physicalSize = const Size(1570, 980);
          await settle();
          expect(mode.completeStep(mode.plan.value.steps.single), isTrue);
          await settle();
          expect(mode.plan.value.steps, isEmpty);
          expect(find.text('Completed 1'), findsOneWidget);
          expect(mode.undoCompletion(), isTrue);
          await settle();
          expect(mode.plan.value.steps.single.marketBatches, hasLength(2));
          await tap(keyed('planner-clear-split'));
          expect(mode.marketBatches, isEmpty);
          expect(cook.state.value.ingredientGrades, grades);
          expect(cook.state.value.substituteChoices, swaps);
          await tap(keyed('app-title-return'));
          expect(
            t.widget<TextField>(search).controller!.text,
            'Blue Tidal Draught',
          );
          await t.enterText(search, '');
          await settle();
          final suffix = Platform.environment['BSL_COMPARE_PASS'] ?? 'final';
          final profile = keyed('lantern-profile').hitTestable();
          final appearance = keyed('lantern-appearance').hitTestable();
          await tap(profile);
          final tier = t.getRect(keyed('D17'));
          expect(tier.width, lessThan(t.getSize(keyed('D18')).width));
          expect(keyed('S11'), findsNothing);
          expect(keyed('S12'), findsNothing);
          await snap('profile-$suffix');
          await tap(profile);
          expect(find.text('Buyers waiting'), findsOneWidget);
          app.commitPlannerContentScale(1.25);
          await tap(appearance);
          expect(keyed('planner-size-title-action'), findsNothing);
          void checkScale() {
            final zoom = keyed('planner-appearance-zoom-slider').hitTestable();
            final slider = t.widget<AppSlider>(zoom);
            expect(slider.value, slider.max);
            expect(app.documentSnapshot.plannerContentScale, 1.25);
            final preview = t.widget<Transform>(
              find.descendant(
                of: keyed('koi-rain-theme-preview'),
                matching: keyed('planner-content-transform'),
              ),
            );
            expect(
              preview.transform.entry(0, 0),
              closeTo(slider.value / 100, .001),
            );
          }

          checkScale();
          // The harness starts with reduced motion. Check both the system
          // preference and the ordinary layout before measuring the cards.
          expect(find.text('Reduced motion is on'), findsOneWidget);
          expect(keyed('water-Speed'), findsNothing);
          t.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(disableAnimations: false);
          await settle();
          expect(keyed('water-Speed').hitTestable(), findsOneWidget);
          for (final name in [
            'Sakura Night Garden',
            'Classic Atelier',
            'Illuminated Ledger',
            for (final theme in WaterThemes.all) theme.displayName,
          ]) {
            expect(find.text(name), findsOneWidget);
          }
          expect(
            t.getRect(keyed('sakura-animated')).top,
            greaterThan(t.getRect(keyed('sakura-theme-preview')).bottom),
          );
          await snap('themes-$suffix');
          t.view.physicalSize = const Size(1200, 780);
          t.platformDispatcher.textScaleFactorTestValue = 1.4;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await settle();
          checkScale();
          await snap('themes-small-$suffix');
          t.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(disableAnimations: true);
          await settle();
          await tap(appearance);
          expect(find.text('Buyers waiting'), findsOneWidget);
          await tap(profile);
          await snap('profile-small-$suffix');
          await tap(profile);
          expect(find.text('Buyers waiting'), findsOneWidget);
          t.platformDispatcher.textScaleFactorTestValue = 1;
          t.view.physicalSize = const Size(1570, 980);
          await settle();
          expect(find.text('Ctrl K'), findsNothing);
          await tap(appearance);
          await tap(profile);
          await tap(keyed('app-title-return'));
          expect(find.text('Buyers waiting'), findsOneWidget);
          await tap(keyed('top-workspace-tab-planner'));
          await tap(keyed('S09'));
          expect(app.active.state.value.view, 'inventory');
          await tap(profile);
          await tap(appearance);
          await tap(appearance);
          expect(app.active.state.value.view, 'inventory');
          await tap(keyed('trial-treasure'));
          await tap(profile);
          await tap(profile);
          expect(app.active.state.value.view, isNot('data'));
          await tap(keyed('S07'));
          expect(app.active.state.value.view, 'plan');
          await snap('planner-clear');
        }
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW') ||
        !const bool.fromEnvironment('BSL_MARKET_TRIAL'),
  );
}
