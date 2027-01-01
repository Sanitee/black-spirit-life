import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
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
  // The local Beta includes the full Market, Imperial and Exchanges workflow.
  const fullMarket =
      bool.fromEnvironment('BSL_TRIAL_TEST') ||
      bool.fromEnvironment('BSL_LOCAL_BETA');
  setUpAll(loadNativePreviewFonts);
  for (final theme in [SakuraNightGardenSpec.theme, WaterThemes.koiRain]) {
    testWidgets(
      'EU preview in ${theme.id}',
      (t) async {
        configureApplicationTestSurface(t, const Size(1570, 980));
        // Do not share fake-async futures between independent test bindings.
        rootBundle.clear();
        final h = (await t.runAsync(
          () => ApplicationTestHarness.create(backgroundId: theme.id),
        ))!;
        if (fullMarket) {
          final c = h.bundle.controller;
          c.setResourceMapNodeNetworkPreferences(
            c.resourceMapNodeNetworkPreferences.value.copyWith(
              contributionPointBudget: 600,
            ),
          );
          h.bundle.controller.updateDocument(
            (d) => d.copyWith(
              marketTax: d.marketTax.copyWith(
                valuePack: true,
                familyFameBonus: 0.015,
              ),
              cooking: d.cooking.copyWith(cookingMastery: 1894),
              alchemy: d.alchemy.copyWith(alchemyMastery: 1914),
            ),
            immediate: true,
          );
        }
        for (final entry in const {
          'Wheat': 1500,
          'Potato': 2500,
          'Strawberry': 460,
          'Egg': 150,
          if (fullMarket) 'Sute Tea': 342,
          if (fullMarket) 'Vinegar': 800,
          if (fullMarket) 'Honey': 2000,
          if (fullMarket) 'Pickled Vegetables': 1520,
          if (bool.fromEnvironment('BSL_MARKET_EXCHANGE_TRIAL')) 'Milk': 600,
          'Mineral Water': 12000,
          'Apple': 840,
          'Sugar': 4300,
          'Salt': 2800,
          'Chicken Meat': 630,
          'Olive Oil': 440,
          'Deep Frying Oil': 220,
          'Paprika': 310,
          'Purified Water': 1120,
          'Weeds': 851,
          'Wild Grass': 478,
          'Sunrise Herb': 333,
          'Silver Azalea': 735,
          'Ash Sap': 332,
          'Wolf Blood': 260,
          'Trace of Nature': 240,
          'Powder of Flame': 415,
          'Dwarf Mushroom': 240,
          'Clear Liquid Reagent': 153,
          'Pure Powder Reagent': 283,
          'Bloody Tree Knot': 166,
          'Maple Sap': 50,
          'Birch Sap': 128,
          'Fir Sap': 325,
          'White Cedar Sap': 103,
          'Red Tree Lump': 49,
          'Deer Blood': 158,
          'Troll Blood': 235,
          'Fire Flake Flower': 235,
          'Silk Honey Grass': 345,
        }.entries) {
          h.bundle.controller.active.setInventoryStorageQuantity(
            locationId: 'unassigned',
            itemName: entry.key,
            text: entry.value.toString(),
          );
        }
        final market = (await t.runAsync(() async {
          final repo = SharedMarketRepository(
            utcNow: imperialFixtureTime,
            cacheStore: OpportunityMarketCacheStore(
              directory: h.temporaryDirectory,
            ),
            transport: _Offline(),
            requestSpacing: Duration.zero,
            orderBookRequestSpacing: Duration.zero,
          );
          await repo.ready;
          if (fullMarket) {
            await seedImperialPrices(h.temporaryDirectory, repo.now);
          }
          return repo;
        }))!;
        final boundary = GlobalKey();
        await t.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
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
        );
        Future<void> settle() async {
          for (var i = 0; i < 9; i++) {
            await t.pump(const Duration(milliseconds: 90));
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 24)),
            );
          }
          expect(t.takeException(), isNull);
        }

        Future<void> click(Finder f) async {
          await t.tap(f);
          await settle();
        }

        Future<void> snap(String n) async {
          final dir = Platform.environment['BSL_MARKET_CAPTURE'];
          if (dir == null) return;
          final layer =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          await t.runAsync(() async {
            final image = await layer.toImage(pixelRatio: 1);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$dir/${theme.id}-$n.png',
            ).writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }

        await settle();
        if (fullMarket) {
          if (!const bool.fromEnvironment('BSL_MARKET_TRIAL') ||
              const bool.fromEnvironment('BSL_LOCAL_BETA')) {
            await click(find.byKey(const ValueKey('top-workspace-tab-market')));
          }
          await settle();
          expect(find.text('Buyers waiting'), findsOneWidget);
          await snap('stock');
          expect(find.text('Budget'), findsNothing);
          expect(find.text('Max crafts'), findsNothing);
          await click(find.text('Inventory only'));
          await snap('owned');
          await click(find.text('Buy missing'));
          await snap('mixed');
          await click(find.text('Demand'));
          await snap('buyers');
          expect(find.text('Low yield'), findsNothing);
          expect(find.text('Needs a buyer'), findsNothing);
          await click(find.byKey(const ValueKey('page-imperial')));
          await settle();
          await snap('imperial');
          expect(find.text('300 boxes a day'), findsOneWidget);
          expect(find.text('Delivered'), findsNothing);
          expect(find.text('Full quota'), findsNothing);
          expect(find.text('Sold in 7 days'), findsNothing);
          await click(find.text('Show details'));
          expect(find.text('Sold in 7 days'), findsOneWidget);
          await snap('details');
          await click(find.text('Hide details'));
          await click(find.text('Slow sellers'));
          await snap('slow');
          await click(find.text('Slow sellers'));
          await click(find.text('Cook & pack'));
          await snap('make');
          final firstMake = find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('plan-'),
          );
          await click(firstMake.first);
          await snap('make-detail');
          expect(find.text('Set planner target'), findsOneWidget);
          await click(find.text('Slow sellers'));
          await snap('cook-slow');
          expect(find.text('Sour Dongchimi'), findsOneWidget);
          expect(find.text('Crispy Mungbean Jeon'), findsOneWidget);
          expect(
            find.text('Nutritious Chanterelle and Potato Stew'),
            findsOneWidget,
          );
          expect(find.text('Spicy Chanterelle Stew'), findsOneWidget);
          expect(find.text('Chanterelle and Potato Stew'), findsWidgets);
          await click(find.text('Slow sellers'));
          await click(find.text('In inventory'));
          await snap('pantry');
          await t.enterText(find.byKey(const ValueKey('cp-preview')), '108');
          await settle();
          expect(find.text('54 boxes a day'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key as ValueKey<String>).value.startsWith('plan-'),
              ),
              matching: find.text('19 Master boxes'),
            ),
            findsOneWidget,
          );
          expect(find.textContaining('35 Professional boxes'), findsOneWidget);
          await click(find.text('Alchemy'));
          expect(
            t
                .widget<TextField>(
                  find.byKey(const ValueKey('imperial-mastery')),
                )
                .controller!
                .text,
            '1914',
          );
          expect(
            h
                .bundle
                .controller
                .resourceMapNodeNetworkPreferences
                .value
                .recipeWorkers
                .budget,
            108,
          );
          expect(
            h
                .bundle
                .controller
                .resourceMapNodeNetworkPreferences
                .value
                .contributionPointBudget,
            108,
          );
          await t.enterText(
            find.byKey(const ValueKey('imperial-mastery')),
            '2010',
          );
          await t.testTextInput.receiveAction(TextInputAction.done);
          await settle();
          expect(
            h.bundle.controller.documentSnapshot.alchemy.alchemyMastery,
            2010,
          );
          expect(
            h.bundle.controller.documentSnapshot.cooking.cookingMastery,
            1894,
          );
          expect(find.text('54 boxes a day'), findsOneWidget);
          await click(find.text('Cooking'));
          expect(
            t
                .widget<TextField>(
                  find.byKey(const ValueKey('imperial-mastery')),
                )
                .controller!
                .text,
            '1894',
          );
          expect(find.text('54 boxes a day'), findsOneWidget);
          t.view.physicalSize = const Size(1200, 752);
          await settle();
          await snap('compact');
          await click(find.byKey(const ValueKey('seal-link')));
          await snap('exchanges');
          expect(find.text('Buy orders'), findsOneWidget);
          expect(
            t
                .widget<TextField>(find.byKey(const ValueKey('owned-coins')))
                .controller!
                .text,
            '54',
          );
          t.view.physicalSize = const Size(1570, 980);
          await t.enterText(find.byKey(const ValueKey('owned-coins')), '300');
          await settle();
          await snap('wallet');
          await click(find.text('By item'));
          await click(find.byKey(const ValueKey('want-9065')));
          await snap('exchange-item');
          await click(find.byKey(const ValueKey('top-workspace-tab-planner')));
          await click(find.byKey(const ValueKey('trial-treasure')));
          await settle();
          await snap('treasure');
          expect(find.text('Bowl recipe'), findsOneWidget);
        } else if (const bool.fromEnvironment('BSL_MARKET_EXCHANGE_TRIAL')) {
          await click(find.byKey(const ValueKey('top-workspace-tab-market')));
          await settle();
          await snap('market-picks');
          await click(find.byKey(const ValueKey('page-currencies')));
          await snap('market-wallet');
          await click(find.text('List for sale'));
          await snap('market-listed');
          await click(find.text('Buy orders'));
          await click(find.text('By item'));
          await click(find.byKey(const ValueKey('want-9065')));
          await snap('market-milk');
          expect(find.text('2.744.610'), findsOneWidget);
          await t.enterText(find.byKey(const ValueKey('wanted-count')), '650');
          await settle();
          expect(find.text('Silver left after buying Milk'), findsNothing);
          await t.enterText(find.byKey(const ValueKey('wanted-count')), '600');
          FocusManager.instance.primaryFocus?.unfocus();
          t.view.physicalSize = const Size(1200, 752);
          await settle();
          await snap('market-compact');
          t.view.physicalSize = const Size(1570, 980);
          await settle();
          await click(find.byKey(const ValueKey('page-imperial')));
          await settle();
          await snap('market-imperial');
          await click(find.byKey(const ValueKey('seal-link')));
          expect(find.text('Buy orders'), findsOneWidget);
          await click(find.byKey(const ValueKey('page-assistant')));
          await click(find.byKey(const ValueKey('page-craft')));
          await t.enterText(
            find.descendant(
              of: find.byKey(const ValueKey('centered-market-search')),
              matching: find.byType(EditableText),
            ),
            'Milk',
          );
          await settle();
          await click(find.widgetWithText(ListTile, 'Milk').first);
          await snap('market-link');
          await click(find.text('Compare exchanges'));
          expect(find.text('2.744.610'), findsOneWidget);
          await click(find.text('By currency'));
          await t.enterText(find.byKey(const ValueKey('owned-coins')), '4000');
          await settle();
          await click(find.text('By item'));
          await click(find.byKey(const ValueKey('want-9065')));
          await t.enterText(find.byKey(const ValueKey('wanted-count')), '4700');
          await settle();
          expect(find.text('Silver left after buying Milk'), findsNothing);
          await t.enterText(find.byKey(const ValueKey('wanted-count')), '4600');
          await settle();
          expect(find.text('Silver left after buying Milk'), findsOneWidget);
          await click(find.text('By currency'));
          expect(find.text('Egg  ×16.000'), findsNothing);
          await t.enterText(find.byKey(const ValueKey('owned-coins')), '300');
          await settle();
          expect(find.text('Egg  ×1.200'), findsOneWidget);
          await click(find.byKey(const ValueKey('top-workspace-tab-planner')));
          await click(find.byKey(const ValueKey('trial-treasure')));
          await settle();
          await snap('planner-treasure');
          expect(find.text('Bowl recipe'), findsOneWidget);
          await click(find.byKey(const ValueKey('S07')));
        } else {
          await click(
            find.byKey(const ValueKey('top-workspace-tab-opportunities')),
          );
          if (const bool.fromEnvironment('BSL_CAPTURE_PREVIOUS')) {
            await t.enterText(
              find.descendant(
                of: find.byKey(const ValueKey('exchange-search')),
                matching: find.byType(EditableText),
              ),
              'imperial',
            );
            await settle();
            await click(
              find.byKey(const ValueKey('exchange-currency-wallet-890061')),
            );
            final balance = find.descendant(
              of: find.byKey(const ValueKey('exchange-toolbar')),
              matching: find.byType(EditableText),
            );
            await t.enterText(balance, '300');
            await t.testTextInput.receiveAction(TextInputAction.done);
            FocusManager.instance.primaryFocus?.unfocus();
            await settle();
            await snap('previous');
            await click(find.byKey(const ValueKey('top-workspace-tab-market')));
            await click(find.widgetWithText(TextButton, 'Treasure crafts'));
            await settle();
            await snap('previous-treasure');
          } else {
            await snap('rewards');
            expect(find.text('Egg  ×1.200'), findsOneWidget);
            await t.enterText(find.byKey(const ValueKey('owned-coins')), '100');
            await settle();
            expect(find.text('Egg  ×400'), findsOneWidget);
            await t.enterText(find.byKey(const ValueKey('owned-coins')), '300');
            FocusManager.instance.primaryFocus?.unfocus();
            await settle();
            await click(find.text('List for sale'));
            await snap('reward-listing');
            await click(find.byKey(const ValueKey('page-imperial')));
            for (
              var i = 0;
              i < 6 && find.text('Sute Tea').evaluate().isEmpty;
              i++
            ) {
              await settle();
            }
            await snap('imperial');
            expect(find.text('Sute Tea'), findsWidgets);
            await click(find.byKey(const ValueKey('compare-9342')));
            await snap('stew');
            await click(find.text('All options'));
            await click(find.text('Alchemy').last);
            await snap('alchemy');
            await click(find.byKey(const ValueKey('seal-link')));
            await snap('reward-alchemy');
            await click(find.byKey(const ValueKey('page-imperial')));
            await t.enterText(find.byKey(const ValueKey('cp-preview')), '401');
            await settle();
            expect(find.text('200 boxes per day'), findsOneWidget);
            await click(find.text('Cooking').last);
            t.view.physicalSize = const Size(1200, 752);
            await settle();
            await snap('compact');
            await click(find.byKey(const ValueKey('page-currencies')));
            await snap('compact-rewards');
            t.view.physicalSize = const Size(1570, 980);
            await settle();
            await click(find.byKey(const ValueKey('page-treasure')));
            await settle();
            await snap('treasure');
            await click(find.byKey(const ValueKey('top-workspace-tab-market')));
            await snap('picks');
            expect(
              find.text('Caphras Essence limits this batch to 13 crafts.'),
              findsOneWidget,
            );
            await click(find.byKey(const ValueKey('pick-Carrot Confit')));
            await snap('listing');
            await click(find.text('Buyers only'));
            expect(find.text('Carrot Confit'), findsNothing);
            await t.enterText(
              find.byKey(const ValueKey('budget-preview')),
              '100',
            );
            await settle();
            expect(find.text('4 to sell'), findsOneWidget);
            FocusManager.instance.primaryFocus?.unfocus();
            t.view.physicalSize = const Size(1200, 752);
            await settle();
            await snap('compact-picks');
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
        var done = false;
        final finish = market
            .close()
            .then((_) => h.dispose())
            .whenComplete(() => done = true);
        for (var i = 0; i < 400 && !done; i++) {
          await t.pump(const Duration(milliseconds: 25));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        await finish;
      },
      skip:
          !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW') &&
          !const bool.fromEnvironment('BSL_CAPTURE_PREVIOUS'),
    );
  }
}
