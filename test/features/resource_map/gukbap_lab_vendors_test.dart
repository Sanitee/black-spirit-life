import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/market/market_refresh_coordinator.dart';
import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/gukbap_lab_catalog.dart';
import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/market/market_cancellation.dart';
import 'package:bdo_craft_planner_flutter/domain/market/market_price_gateway.dart';
import 'package:bdo_craft_planner_flutter/domain/market/market_price_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_map_quick_lookup.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/gukbap_lab_vendors.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BdoResourceMapDataset original, map;
  late CatalogRepository repository;
  setUpAll(() async {
    original = BdoResourceMapLoader.parse(
      await rootBundle.loadString(BdoResourceMapLoader.bundledAsset),
    );
    map = withGukbapVendors(original);
    repository = CatalogRepository.cached(
      const BundledCatalogParser().parseBytes(
        File('assets/data/app-data.json').readAsBytesSync(),
      ),
    );
  });
  if (!GukbapLab.enabled) {
    test('retains the original map without both preview flags', () {
      expect(map, same(original));
      expect(map.vendorListingsForItem(GukbapLab.broth), isEmpty);
      expect(map.vendorListingsForItem(GukbapLab.sauce), isEmpty);
    });
    return;
  }

  test(
    'six Big Aunties, including Ahryung, without duplicate pins or unknown-ID collisions',
    () {
      expect(map.vendorNpcs, same(original.vendorNpcs));
      expect(map.workerNodes, same(original.workerNodes));
      expect(map.gatheringPointsById, same(original.gatheringPointsById));
      expect(map.workerNodesById, same(original.workerNodesById));
      expect(
        map.vendorListingsForItem('Rice', itemId: 9082),
        same(original.vendorListingsForItem('Buckwheat', itemId: 9082)),
      );
      expect(
        map.vendorListings,
        hasLength(original.vendorListings.length + 12),
      );
      expect(withGukbapVendors(map), same(map));
      expect(map.vendorListingsForItem('unknown', itemId: 0), isEmpty);
      for (final (name, price) in const [
        (GukbapLab.sauce, 1000000),
        (GukbapLab.broth, 2500000),
        ('Buckwheat', 1700),
      ]) {
        final lookup = resolvePlannerMapLookupAvailability(map, name);
        expect(lookup.hasNpcVendors, isTrue);
        expect(lookup.npcVendorCount, 6);
        expect(lookup.hasWorkerNodes, isFalse);
        expect(
          map.vendorNpcsForItem(name).map((npc) => npc.name),
          unorderedEquals([
            'Ahryung',
            'Gyehyang',
            'Maksoon',
            'Mihyang',
            'Wolim',
            'Yeongsim',
          ]),
        );
        final items = map.vendorListingsForItem(name.toLowerCase(), itemId: 0);
        expect(items, hasLength(6));
        final id = switch (name) {
          GukbapLab.sauce => 821499,
          GukbapLab.broth => 821498,
          _ => 9082,
        };
        expect(items.every((item) => item.itemId == id), isTrue);
        expect(map.vendorListingsForItem('unknown', itemId: id), items);
        for (final item in items) {
          expect(item.priceSilver, price);
          expect(item.itemName, name);
          expect(map.vendorListingsForVendor(item.vendorId), contains(item));
        }
      }
      for (final name in [
        'Rice',
        'Soy Sauce',
        'Soybean Paste',
        'Pork',
        'Radish',
        'Napa Cabbage',
      ]) {
        expect(map.vendorListingsForItem(name), isEmpty, reason: name);
      }
    },
  );

  test('CP planner excludes shop ingredients and keeps crops', () {
    final catalog = repository.snapshot;
    final worker = RecipeWorkerCatalog.fromModes(
      {
        for (final mode in CraftMode.values)
          mode.key: catalog.forMode(mode).items,
      },
      const PlannerAssembly().plannerRules(
        catalog.supportingData,
        npcPurchasePrices: repository.npcPurchasePrices,
      ),
    );
    final resources = RecipeWorkerResources(map);
    final route = worker.workerRoutes('Special: Bukpo Gukbap', resources).first;
    final shop = {
      for (final leaf in route)
        if (leaf.vendor) leaf.name,
    };
    expect(
      shop,
      containsAll([
        GukbapLab.sauce,
        GukbapLab.broth,
        'Buckwheat',
        'Salt',
        'Spring Water',
        'Mineral Water',
      ]),
    );
    expect(shop, isNot(contains('Soy Sauce')));
    final names = resources.demands(route).map((item) => item.name);
    expect(names, containsAll(['Rice', 'Napa Cabbage', 'Radish']));
    for (final item in shop) {
      expect(names, isNot(contains(item)));
    }
    expect(worker.sourceFor('Buckwheat').npcPrice, 1700);
  });

  test(
    'market quotes are joined by ID even before the feed localizes names',
    () async {
      final gateway = _QuoteGateway();
      final names = {
        ...GukbapLab.bowlIds.keys,
        ...repository.snapshot.cooking.items['Yukjo Gukbap']!.ingredients
            .singleWhere((item) => item.substituteGroup == 'BDO group 4')
            .options,
      };
      final result =
          await MarketRefreshCoordinator(
            gateway: gateway,
            catalogRepository: repository,
          ).refresh(
            mode: CraftMode.cooking,
            assembledRecipes: repository.snapshot.cooking.items,
            currentMarket: MarketState(),
            missingMaterialNames: [...names, ...gukbapShopPrices.keys],
          );
      expect(gateway.ids, hasLength(27));
      for (final name in names) {
        final id = repository.bundledMarketId(name)!;
        expect(gateway.ids, contains(id));
        expect(result.prices[name], int.parse(id) * 2, reason: name);
        expect(result.stock[name], int.parse(id) % 17, reason: name);
      }
      for (final name in gukbapShopPrices.keys) {
        expect(result.prices, isNot(contains(name)));
      }
    },
  );

  test('NPC prices never become Central Market prices or IDs', () async {
    for (final name in gukbapShopPrices.keys) {
      expect(repository.bundledMarketId(name), isNull);
      expect(repository.snapshot.cooking.items[name]!.marketId, isNull);
    }
    final gateway = _OfflineGateway();
    final result =
        await MarketRefreshCoordinator(
          gateway: gateway,
          catalogRepository: repository,
        ).refresh(
          mode: CraftMode.cooking,
          assembledRecipes: repository.snapshot.cooking.items,
          currentMarket: MarketState(),
          missingMaterialNames: [...gukbapShopPrices.keys, 'Buckwheat'],
        );
    expect(gateway.calls, 0);
    expect(result.status, MarketRefreshStatus.npcPricesOnly);
    expect(result.prices, isEmpty);
    expect(result.tradeMarketIds, isEmpty);
    expect(result.stock, isEmpty);
  });

  testWidgets('secondary click opens an NPC lookup for the exact ingredient', (
    tester,
  ) async {
    for (final name in gukbapShopPrices.keys) {
      PlannerMapLookupRequest? opened;
      final theme = WaterThemes.koiRain;
      await tester.pumpWidget(
        ThemeSpecScope(
          spec: theme,
          child: MaterialApp(
            theme: theme.materialTheme(),
            home: Scaffold(
              body: Center(
                child: PlannerMapQuickLookupRegion(
                  materialName: name,
                  stableId: name,
                  externalActions: PlannerExternalActions(
                    openRecipeBook: (_) {},
                    copyName: (_) async {},
                    checkPrices: (_) =>
                        throw StateError('Unexpected market lookup'),
                    resolveMapLookup: (name) async =>
                        resolvePlannerMapLookupAvailability(map, name),
                    openMapLookup: (request) => opened = request,
                  ),
                  child: Text(name),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(name), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show NPC vendors'));
      await tester.pumpAndSettle();
      expect(opened?.materialName, name);
      expect(opened?.source, PlannerMapLookupSource.npcVendors);
    }
  });
}

class _QuoteGateway implements MarketPriceGateway {
  final ids = <String>{};

  @override
  Future<MarketPriceFetchResult> fetch(
    Iterable<MarketPriceRequest> requests, {
    MarketCancellationToken? cancellationToken,
  }) async {
    final time = DateTime.utc(2026, 12, 31);
    ids.addAll(requests.map((r) => r.id));
    return MarketPriceFetchResult(
      region: 'eu',
      language: 'en',
      fetchedAt: time,
      items: [
        for (final r in requests)
          MarketPriceRow(
            name: 'NONAME',
            id: r.id,
            ok: true,
            price: int.parse(r.id) * 2,
            stock: int.parse(r.id) % 17,
            source: MarketPriceSource.arshaV2Batch,
            fetchedAt: time,
            diagnosticCode: MarketDiagnosticCode.none,
          ),
      ],
      attemptedSources: const [MarketPriceSource.arshaV2Batch],
    );
  }
}

class _OfflineGateway implements MarketPriceGateway {
  int calls = 0;
  @override
  Future<MarketPriceFetchResult> fetch(
    Iterable<MarketPriceRequest> requests, {
    MarketCancellationToken? cancellationToken,
  }) {
    calls++;
    throw StateError('NPC purchases must not reach the market gateway');
  }
}
