import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunity_silver_amount.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/npc_source_marker.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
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
  setUpAll(() async {
    await loadNativePreviewFonts();
    await (FontLoader('BSLProcessing')..addFont(
          File(
            'assets/fonts/processing.otf',
          ).readAsBytes().then(ByteData.sublistView),
        ))
        .load();
  });

  testWidgets(
    'trial keeps the quote and dish list anchored across Market views',
    (t) async {
      final theme = WaterThemes.koiRain;
      configureApplicationTestSurface(t, const Size(1570, 980));
      rootBundle.clear();
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final c = h.bundle.controller;
      c.active.setMarketRegion('eu');
      final catalog = CatalogRepository.cached(h.bundle.catalog);
      c.setResourceMapNodeNetworkPreferences(
        c.resourceMapNodeNetworkPreferences.value.copyWith(
          contributionPointBudget: 600,
        ),
      );
      c.updateDocument(
        (d) => d.copyWith(
          cooking: d.cooking.copyWith(cookingMastery: 1894),
          alchemy: d.alchemy.copyWith(alchemyMastery: 1914),
          marketTax: d.marketTax.copyWith(
            valuePack: true,
            familyFameBonus: 0.015,
          ),
        ),
        immediate: true,
      );
      for (final e in const {
        'Strawberry': 460,
        'Mineral Water': 12000,
        'Wheat': 1500,
        'Milk': 600,
        'Ash Timber': 12000,
        'Iron Ore': 700,
        'Potato': 280,
        'Wool': 340,
        'Trace of Nature': 240,
        'Clear Liquid Reagent': 153,
        'Metal Solvent': 135,
      }.entries) {
        expect(c.active.commitInventory(e.key, e.value.toString()), isTrue);
      }
      final market = (await t.runAsync(() async {
        // The Browse and Craft fixtures use only this test's local cache.
        // Pin the clock to the day of the packaged trial order books.
        final day = imperialFixtureTime();
        final books =
            jsonDecode(
                  await File('assets/data/trial-books.json').readAsString(),
                )
                as Map;
        final cache = OpportunityMarketCacheStore(
          directory: h.temporaryDirectory,
        );
        List<OpportunityMarketLevel> levels(List rows) => [
          for (final List row in rows)
            OpportunityMarketLevel(price: row[0], quantity: row[1]),
        ];
        final quotes = <String, OpportunityMarketItem>{};
        for (final name in [
          'Beer',
          'Cold Draft Beer',
          'Wheat',
          'Wheat Flour',
          'Milk',
          'Ash Timber',
          'Ash Plank',
          'Ash Plywood',
        ]) {
          final id = catalog.bundledMarketId(name);
          final book = books[id] as List?;
          if (id == null || book == null) continue;
          final bids = levels(book[1]), asks = levels(book[0]);
          quotes[id] = OpportunityMarketItem(
            itemId: id,
            basePrice: asks.firstOrNull?.price ?? bids.firstOrNull?.price,
            stock: asks.fold<int>(0, (n, l) => n + l.quantity),
            quoteFetchedAt: day,
            bookFetchedAt: day,
            asks: asks,
            bids: bids,
          );
        }
        await cache.save({'eu': quotes});
        final repo = SharedMarketRepository(
          cacheStore: cache,
          utcNow: () => day,
          transport: _Offline(),
          requestSpacing: Duration.zero,
          orderBookRequestSpacing: Duration.zero,
        );
        await repo.ready;
        return repo;
      }))!;
      final directory = (await t.runAsync(
        () => seedImperialPrices(h.temporaryDirectory, market.now),
      ))!;
      final offline = DailyMarketFeed(cacheDirectory: directory);
      addTearDown(offline.close);
      final boundary = GlobalKey();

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

      PlannerTargetRequest? request;
      final actions = PlannerExternalActions(
        openRecipeBook: (_) {},
        copyName: (_) async {},
        checkPrices: (_) => throw StateError('Unexpected live price check'),
        openPlannerTarget: (target) {
          request = target;
        },
      );
      MarketDestination? jump;
      Future<void> render({double scale = 1, bool still = false}) async {
        await t.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              theme: theme.materialTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: still,
                ),
                child: RepaintBoundary(key: boundary, child: child!),
              ),
              home: Scaffold(
                body: MarketWorkspace(
                  dailyFeed: offline,
                  app: c,
                  catalog: catalog,
                  market: market,
                  itemActions: actions,
                  active: true,
                  destination: jump,
                ),
              ),
            ),
          ),
        );
        await settle();
      }

      Finder key(String id) => find.byKey(ValueKey(id));
      int silver(String id) => t
          .widget<OpportunitySilverAmount>(key('pick-silver-$id'))
          .value!
          .toInt();
      void checkTotals({required bool mixed}) {
        final spent = -silver('purchases');
        final inventory = mixed ? -silver('inventory') : 0;
        final cost = spent + inventory;
        final output = request!.quantity!;
        expect(spent, greaterThan(0));
        if (mixed) expect(inventory, greaterThan(0));
        expect(request!.exactName, 'Metal Solvent');
        expect(
          request!.estimatedInputs.values.fold<int>(
            0,
            (total, name) => total + silver('input-$name'),
          ),
          cost,
        );
        expect(silver('payout'), silver('gross') * 85475 ~/ 100000);
        expect(silver('payout') - cost, silver('profit'));
        final displayed = int.parse(
          t.widget<Text>(key('pick-break-even')).data!.replaceAll('.', ''),
        );
        int payout(int price) => output * price * 85475 ~/ 100000;
        expect(payout(displayed), greaterThanOrEqualTo(cost));
        expect(payout(displayed - 1), lessThan(cost));
      }

      try {
        await render();
        await settle();
        await snap('picks');
        expect(find.text('Low yield'), findsNothing);
        expect(key('pick-owned-Metal Solvent'), findsWidgets);
        expect(key('pick-book-Metal Solvent'), findsWidgets);
        expect(key('pick-owned-Trace of Nature'), findsOneWidget);
        await click(find.text('Buy missing'));
        await snap('mixed');
        expect(find.byType(BuyCountBadge), findsNWidgets(4));
        expect(find.text('Buy 10.610'), findsOneWidget);
        expect(find.text('Buy 5.272'), findsOneWidget);
        expect(find.text('Buy 16.275'), findsOneWidget);
        expect(find.text('Buy 21.700'), findsOneWidget);
        expect(key('pick-silver-purchases'), findsNothing);
        final spend = silver('spend');
        final profit = silver('profit');
        t.view.physicalSize = const Size(1024, 710);
        await render(scale: 1.5, still: true);
        await Scrollable.ensureVisible(
          t.element(key('market-pick-limit-Trace of Nature')),
          alignment: 0.94,
        );
        await settle();
        await snap('mixed-large-inputs');
        expect(find.text('Buy 10.610'), findsOneWidget);
        t.view.physicalSize = const Size(1570, 980);
        await render();
        await t.tap(find.text('Show details'));
        await t.pump(const Duration(milliseconds: 36));
        await t.tap(find.text('Hide details'));
        await t.pump(const Duration(milliseconds: 20));
        await click(find.text('Show details'));
        await click(find.text('Set planner target'));
        checkTotals(mixed: true);
        expect(silver('purchases'), -spend);
        expect(silver('profit'), profit);
        expect(request!.estimatedOwned['Trace of Nature'], 240);
        expect(request!.estimatedOwned['Clear Liquid Reagent'], 153);
        // All Trace asks are spent. The remaining 240 use bids. Purchased
        // Reagent consumes the first ask so all 153 use the second level.
        // Selling to willing buyers is a separate after-tax comparison.
        expect(silver('inventory'), -(240 * 204000 + 153 * 14800));
        final original = silver('profit');
        await click(key('pick-inventory-compare'));
        expect(
          silver('alternative'),
          (240 * 204000 * 85475 ~/ 100000) + (153 * 13000 * 85475 ~/ 100000),
        );
        expect(silver('profit'), original);
        await snap('comparison');
        await click(key('pick-inventory-compare'));
        expect(key('market-pick-limit-Trace of Nature'), findsOneWidget);
        final limitArt = find.descendant(
          of: key('market-pick-limit-Trace of Nature'),
          matching: key('Trace of Nature'),
        );
        await click(limitArt);
        expect(find.text('How to Obtain'), findsOneWidget);
        await snap('bottleneck');
        await t.tapAt(const Offset(20, 20));
        await settle();
        expect(find.text('How to Obtain'), findsNothing);
        await click(key('pick-silver-inventory'));
        expect(find.textContaining('51.224.400'), findsOneWidget);
        await click(key('pick-silver-inventory'));
        t.view.physicalSize = const Size(1200, 752);
        await render(still: true);
        await snap('mixed-compact');
        t.view.physicalSize = const Size(1570, 980);
        await render();
        // The book has buyers for just 5,000 Rough Stone. The partial bid
        // must never be shown as a sale of all 6,500 used from inventory.
        expect(c.active.commitInventory('Rough Stone', '6500'), isTrue);
        await render();
        expect(key('pick-owned-Rough Stone'), findsOneWidget);
        expect(key('pick-inventory-compare'), findsNothing);
        expect(c.active.commitInventory('Rough Stone', '0'), isTrue);
        await render();
        expect(key('pick-inventory-compare'), findsOneWidget);
        await click(find.text('Demand'));
        await snap('demand');
        expect(find.text('Needs a buyer'), findsNothing);
        await click(find.text('Demand'));
        await click(find.text('Inventory only'));
        await snap('owned');
        expect(key('pick-silver-purchases'), findsNothing);
        expect(silver('payout') + silver('inventory'), silver('profit'));
        await click(find.text('Buy ingredients'));
        await t.enterText(key('market-pick-crafts'), '12');
        await settle();
        await click(find.text('Set planner target'));
        checkTotals(mixed: false);
        expect(request!.estimateSource, 'Market Picks');
        expect(request!.estimatedInputs, isNotEmpty);
        expect(request!.quantity, 38);
        expect(request!.estimatedOwned.values.every((v) => v == 0), isTrue);
        jump = MarketDestination('imperial');
        await render();
        final totalCp = key('cp-preview');
        final network = c.resourceMapNodeNetworkPreferences;
        // A map edit must supersede an Imperial draft even when focus is
        // retained across tabs. Blurring that editor cannot write stale CP.
        await t.enterText(totalCp, '599');
        await settle();
        expect(find.text('299 boxes a day'), findsOneWidget);
        c.setResourceMapNodeNetworkPreferences(
          network.value.copyWith(contributionPointBudget: 550),
        );
        await settle();
        expect(t.widget<TextField>(totalCp).controller!.text, '550');
        expect(find.text('Total CP'), findsOneWidget);
        expect(find.text('275 boxes a day'), findsOneWidget);
        expect(find.text('275 seals'), findsOneWidget);
        await snap('imperial-550-cp');
        await click(find.text('Alchemy'));
        expect(network.value.contributionPointBudget, 550);
        expect(network.value.recipeWorkers.budget, 550);
        expect(find.text('275 boxes a day'), findsOneWidget);
        await t.enterText(totalCp, '551');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await settle();
        expect(network.value.contributionPointBudget, 551);
        expect(network.value.recipeWorkers.budget, 551);
        await click(find.text('Cooking'));
        await click(find.text('Cook & pack'));
        expect(find.text('275 boxes a day'), findsOneWidget);
        expect(find.text('275 seals'), findsOneWidget);
        await snap('imperial-275');
        await t.enterText(totalCp, '');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await settle();
        expect(t.widget<TextField>(totalCp).controller!.text, '551');
        expect(find.text('275 boxes a day'), findsOneWidget);
        c.setResourceMapNodeNetworkPreferences(
          network.value.copyWith(contributionPointBudget: 600),
        );
        await settle();
        expect(find.text('300 boxes a day'), findsOneWidget);
        expect(find.text('300 seals'), findsOneWidget);
        await snap('cook');
        final compare = find.text('Compare dishes');
        expect(key('imperial-split-recipe'), findsOneWidget);
        final grid = key('imperial-ingredient-grid');
        Finder ingredientBadges(Type type) =>
            find.descendant(of: grid, matching: find.byType(type));
        expect(ingredientBadges(InventoryCountBadge), findsWidgets);
        expect(ingredientBadges(MarketCountBadges), findsWidgets);
        expect(ingredientBadges(NpcSourceMarker), findsWidgets);
        expect(ingredientBadges(BuyCountBadge), findsNothing);
        expect(find.text('Packing'), findsNothing);
        expect(t.getSize(key('imperial-split-recipe')).height, lessThan(185));
        expect(
          t.getTopLeft(find.text('Coconut')).dy,
          closeTo(t.getTopLeft(find.text('Makgeolli')).dy, 2),
        );
        await click(find.text('Show details'));
        expect(find.text('Packing'), findsWidgets);
        await snap('cook-details');
        await click(find.text('Coconut Cocktail').last);
        expect(find.text('Central Market'), findsOneWidget);
        expect(find.byType(MarketCountBadges), findsWidgets);
        expect(find.byType(BuyCountBadge), findsWidgets);
        await snap('dish-details');
        await click(find.text('All options'));
        await click(find.text('Hide details'));
        expect(find.text('Packing'), findsNothing);
        final before = t.getTopLeft(compare);
        final dish = find
            .byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key as ValueKey<String>).value.startsWith('plan-'),
            )
            .first;
        await click(dish);
        await snap('ingredients');
        expect(ingredientBadges(MarketCountBadges), findsNothing);
        expect(ingredientBadges(NpcSourceMarker), findsWidgets);
        expect(ingredientBadges(BuyCountBadge), findsNWidgets(5));
        expect(find.text('Buy 12.325'), findsOneWidget);
        expect(find.text('Buy 4.405'), findsOneWidget);
        expect(t.getTopLeft(compare), before);
        // Reverse the stock transition twice before it can settle. The
        // comparison target should remain under the user's pointer.
        await t.tap(dish);
        await t.pump(const Duration(milliseconds: 75));
        expect(t.getTopLeft(compare), before);
        await t.tap(dish);
        await t.pump(const Duration(milliseconds: 55));
        expect(t.getTopLeft(compare), before);
        await settle();
        expect(find.text('Show stock'), findsOneWidget);
        await click(find.text('Set planner target'));
        expect(request!.estimateSource, 'Imperial');
        expect(request!.exactName, 'Coconut Cocktail');
        expect(request!.quantity, 16200);
        expect(request!.estimatedInputs['Makgeolli'], 'Makgeolli');
        expect(request!.estimatedQuantities['Makgeolli'], 4865);
        expect(request!.estimatedOwned['Mineral Water'], 12000);
        expect(request!.ingredientSelections, isEmpty);
        t.view.physicalSize = const Size(1200, 752);
        await render(scale: 1.25, still: true);
        expect(key('imperial-split-recipe'), findsNothing);
        await snap('ingredients-small');
        await t.tap(dish);
        await t.pump();
        expect(find.text('Set planner target'), findsNothing);
        await t.tap(dish);
        await t.pump();
        expect(find.text('Set planner target'), findsOneWidget);
        await click(key('seal-link'));
        await snap('seals-small');
        t.view.physicalSize = const Size(1570, 980);
        await render();
        await snap('seals');
        await click(find.text('By item'));
        await click(key('want-9065'));
        await snap('milk');
        await t.enterText(key('wanted-count'), '601');
        await settle();
        expect(find.text('49 extra'), findsOneWidget);
        expect(find.text('Missing 25'), findsOneWidget);
        await click(find.text('Price history'));
        expect(find.text('Milk'), findsWidgets);
        jump = MarketDestination('browse', item: 'Beer');
        await render();
        await snap('browse');
        expect(find.text('Beer'), findsWidgets);
        await click(key('page-assistant'));
        await click(key('page-craft'));
        await snap('inventory');
        await click(key('market-starter-Wheat'));
        await click(find.text('Set planner target'));
        expect(request!.exactName, 'Wheat Flour');
        await click(find.text('Price history'));
        await click(find.text('Compare uses'));
        expect(key('grouped-route-Wheat Flour'), findsOneWidget);
        jump = MarketDestination('craft', item: 'Wheat');
        await render();
        await snap('craft');
        expect(find.text('Wheat'), findsWidgets);
        t.view.physicalSize = const Size(1200, 752);
        await render(scale: 1.25, still: true);
        await snap('craft-small');
        jump = MarketDestination('browse', item: 'Beer');
        await render(scale: 1.25, still: true);
        await snap('browse-small');
        await click(key('page-picks'));
        await snap('picks-small');
        expect(find.text('≈ 38 to sell'), findsOneWidget);
        t.view.physicalSize = const Size(1024, 710);
        await render(scale: 1.5, still: true);
        await snap('picks-large-text');
        await Scrollable.ensureVisible(
          t.element(key('market-pick-limit-Trace of Nature')),
          alignment: 0.94,
        );
        await settle();
        await snap('picks-large-materials');
        for (final section in ['imperial', 'currencies', 'browse', 'craft']) {
          jump = MarketDestination(
            section,
            item: section == 'browse'
                ? 'Beer'
                : section == 'craft'
                ? 'Ash Timber'
                : null,
          );
          await render(scale: 1.5, still: true);
          await snap('$section-large-text');
        }
        // Limited supply in the captured EU book. Preserve 153 cheap crafts,
        // use regular Time for 64 more, then show what the next craft loses.
        t.view.physicalSize = const Size(1570, 980);
        jump = MarketDestination('picks');
        await render();
        final search = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Find a recipe',
        );
        await t.enterText(search, 'Blue Tidal Draught');
        await settle();
        final quantity = key('market-pick-crafts');
        await click(find.text('Hide details'));
        await snap('tidal-auto');
        await click(find.text('Show details'));
        expect(key('pick-Blue Tidal Draught'), findsOneWidget);
        expect(silver('profit'), 504944700);
        expect(silver('next'), -5728300);
        expect(silver('spend'), 8769092800);
        expect(silver('batch-0'), 419973700);
        expect(silver('batch-0') + silver('batch-1'), silver('profit'));
        for (final name in ['pick-row', 'pick-icon', 'pick-title']) {
          request = null;
          await t.tap(
            key('market-$name-Blue Tidal Draught'),
            buttons: kSecondaryMouseButton,
          );
          await settle();
          await click(
            find.descendant(
              of: find.byWidgetPredicate((w) => w is PopupMenuItem),
              matching: find.text('Set planner target'),
            ),
          );
          expect(request!.quantity, 217);
          final batches = request!.marketBatches;
          expect(batches.map((b) => b.crafts), [153, 64]);
          expect(batches.first.units['Elixir of Flowing Time'], 24);
          expect(batches.last.units['Elixir of Time'], 72);
        }
        expect(find.text('Set planner target'), findsOneWidget);
        Finder target(int index) => key('pick-batch-target-$index');
        await click(target(0));
        expect(request!.exactName, 'Blue Tidal Draught');
        expect(request!.quantity, 153);
        expect(request!.estimatedQuantities['Elixir of Flowing Time'], 3672);
        await click(target(1));
        expect(request!.quantity, 64);
        expect(request!.estimatedInputs.values, contains('Elixir of Time'));
        expect(request!.estimatedQuantities.values, contains(4608));
        await click(find.byKey(const ValueKey('pick-increase')));
        expect(t.widget<TextField>(quantity).controller!.text, '218');
        expect(silver('profit'), 499216400);
        expect(silver('below-auto'), -5728300);
        await snap('tidal-extra');
        await click(find.text('Auto'));
        expect(silver('profit'), 504944700);
        await t.enterText(quantity, '999999999999999999999999999');
        await settle();
        expect(t.widget<TextField>(quantity).controller!.text, '364');
        await t.enterText(quantity, '154');
        await settle();
        expect(silver('profit'), 421320600);
        await t.enterText(quantity, '153');
        await settle();
        expect(silver('profit'), 419973700);
        expect(key('pick-batch-0'), findsNothing);
        await t.enterText(quantity, '1');
        await settle();
        await snap('tidal-single');
        expect(silver('profit'), 3080100);
        expect(silver('spend'), 39657400);
        await t.enterText(quantity, '0');
        await settle();
        expect(t.widget<TextField>(quantity).controller!.text, '1');
        await click(find.text('Set planner target'));
        expect(request!.quantity, 1);
        expect(request!.estimatedQuantities['Elixir of Flowing Time'], 24);
        expect(request!.estimatedQuantities['Elixir of Improved Mastery'], 24);
        await t.enterText(search, 'Celerity Draught');
        await settle();
        expect(silver('spend'), 323022000);
        expect(silver('profit'), 164527400);
        await t.enterText(quantity, '1');
        await settle();
        expect(find.text('Elixir of Expert Training'), findsOneWidget);
        expect(silver('spend'), 6989000);
        expect(silver('profit'), 3609900);
        await click(find.text('Set planner target'));
        expect(
          request!.estimatedInputs.values,
          contains('Elixir of Expert Training'),
        );
        await t.enterText(search, 'Blue Tidal Draught');
        await settle();
        t.view.physicalSize = const Size(1024, 710);
        await render(scale: 1.5, still: true);
        await Scrollable.ensureVisible(
          t.element(key('pick-batch-0')),
          alignment: 0.4,
        );
        await settle();
        await snap('tidal-narrow');
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        // MarketHistory flushes asynchronously on dispose. Let Windows
        // release the temporary history file before deleting the test cache.
        await settle();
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
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_WELCOME_TRIAL') ||
        !const bool.fromEnvironment('BSL_ATELIER_TRIAL') ||
        !const bool.fromEnvironment('BSL_MARKET_TRIAL') ||
        !const bool.fromEnvironment('BSL_MARKET_EXCHANGE_TRIAL') ||
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW'),
  );
}
