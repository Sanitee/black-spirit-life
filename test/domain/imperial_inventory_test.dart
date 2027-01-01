import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/formatting/compact_silver.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/application_test_harness.dart';
import '../support/imperial_market_fixture.dart';
import '../support/native_preview_fonts.dart';

class _Offline implements OpportunityMarketTransport {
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
  if (!const bool.fromEnvironment('BSL_LOCAL_BETA')) return;
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNativePreviewFonts);
  testWidgets(
    'Imperial compares packing and resale with finite orders and CP',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      rootBundle.clear();
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      app.setResourceMapNodeNetworkPreferences(
        app.resourceMapNodeNetworkPreferences.value.copyWith(
          contributionPointBudget: 550,
        ),
      );
      app.updateDocument(
        (d) => d.copyWith(
          marketTax: d.marketTax.copyWith(
            valuePack: true,
            familyFameBonus: 0.015,
            merchantRing: false,
          ),
          cooking: d.cooking.copyWith(cookingMastery: 1894),
          alchemy: d.alchemy.copyWith(alchemyMastery: 1894),
        ),
        immediate: true,
      );
      void own(String name, int units) {
        app.active.setInventoryStorageQuantity(
          locationId: 'unassigned',
          itemName: name,
          text: units.toString(),
        );
      }

      own('Butter-roasted Lobster', 5775);
      own('Crispy Honeycomb Cookie', 1650);
      own('Elixir of Armor', 1158);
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
        await seedImperialPrices(h.temporaryDirectory, repo.now);
        return repo;
      }))!;
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 90));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 24)),
          );
        }
        expect(t.takeException(), isNull);
      }

      Future<void> click(Finder finder) async {
        await t.tap(finder);
        await settle();
      }

      try {
        await t.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              theme: theme.materialTheme(),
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
        await settle();
        await click(find.byKey(const ValueKey('top-workspace-tab-market')));
        await click(find.byKey(const ValueKey('page-imperial')));
        await settle();
        expect(find.text('275 boxes a day'), findsOneWidget);
        Finder planned(int id) => find.byKey(ValueKey('plan-$id'));
        Finder inPlan(int id, String label) =>
            find.descendant(of: planned(id), matching: find.text(label));
        Finder money(int value) => find.text(formatCompactSilver(value));
        const seal = ValueKey('seal-link');
        // The independent purchase plan is unchanged.
        expect(inPlan(9207, '250 Master boxes'), findsOneWidget);
        expect(money(152634572), findsOneWidget);
        await click(find.text('In inventory'));
        // Packing all Lobster yields more from the NPC, but the Cookies are
        // worth far less to the market. Delivery slots go to the Cookies.
        expect(inPlan(9289, '275 Master boxes'), findsOneWidget);
        expect(inPlan(9477, 'Sell ×5.775'), findsOneWidget);
        expect(find.text('275 seals'), findsOneWidget);
        final cookies = 275 * 845526 - 27 * 1000 - 2 * 4890;
        final lobster = 5775 * 56000 * 85475 ~/ 100000;
        expect(money(cookies + lobster), findsOneWidget);
        await click(find.text('Show details'));
        expect(money(lobster), findsOneWidget);
        expect(money(cookies + lobster), findsOneWidget);
        await click(find.text('Hide details'));
        await click(find.text('Alchemy'));
        // Selling 1,155 leaves three. Even 1,152 plus one box pays less.
        final sellAll = (655 * 610000 + 500 * 605000) * 85475 ~/ 100000;
        expect(inPlan(1157, 'Sell ×1.155'), findsOneWidget);
        expect(find.byKey(seal), findsNothing);
        expect(money(sellAll), findsOneWidget);
        await click(planned(1157));
        expect(find.text('Sell ×1.155'), findsOneWidget);
        expect(find.text('Pack instead'), findsOneWidget);
        expect(money(sellAll), findsWidgets);
        await click(find.text('All options'));

        // Add enough to pack exactly one box after filling all bids.
        own('Elixir of Armor', 1161);
        await settle();
        expect(inPlan(1157, 'Sell ×1.155'), findsOneWidget);
        expect(inPlan(1157, '1 Guru box'), findsOneWidget);
        expect(inPlan(1157, 'Pack 6'), findsOneWidget);
        expect(find.text('1 seal'), findsOneWidget);
        expect(money(sellAll + 1229856), findsOneWidget);
        await click(planned(1157));
        expect(find.text('Pack from inventory'), findsOneWidget);
        expect(money(sellAll + 1229856), findsOneWidget);
        expect(money(sellAll), findsOneWidget);
        await click(find.text('All options'));
        t.view.physicalSize = const Size(1140, 780);
        await settle();
        await click(find.text('Show details'));
        expect(inPlan(1157, '1 Guru box'), findsOneWidget);
        expect(money(sellAll + 1229856), findsOneWidget);
        await click(find.text('Hide details'));

        // More stock than orders, with a binding CP limit and odd CP.
        own('Elixir of Armor', 1215);
        await t.enterText(find.byKey(const ValueKey('cp-preview')), '21');
        await settle();
        expect(inPlan(1157, '10 Guru boxes'), findsOneWidget);
        expect(find.text('10 seals'), findsOneWidget);
        expect(money(10 * 1229856 - 1000), findsWidgets);
        await t.enterText(find.byKey(const ValueKey('cp-preview')), '0');
        await settle();
        expect(planned(1157), findsNothing);
      } finally {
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
      }
    },
  );
}
