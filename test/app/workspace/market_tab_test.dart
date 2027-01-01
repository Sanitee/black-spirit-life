import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:bdo_craft_planner_flutter/data/market/market_activity_archive.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_codec.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/market/market_calculations.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_history.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunity_silver_amount.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/shared/availability_game_icon.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/npc_source_marker.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) setUpAll(loadNativePreviewFonts);
  test('today uses the latest observed price in this region and UTC day', () {
    final h = MarketHistory(null);
    final now = DateTime.now().toUtc();
    final midday = DateTime.utc(now.year, now.month, now.day, 12);
    final key = SharedMarketKey(region: 'eu', itemId: '6214');
    final other = SharedMarketKey(region: 'na', itemId: '6214');
    OpportunityMarketItem reading(int price, int hoursAgo) =>
        OpportunityMarketItem(
          itemId: key.itemId,
          basePrice: price,
          quoteFetchedAt: midday.subtract(Duration(hours: hoursAgo)),
        );
    num? last(SharedMarketKey regionKey, OpportunityMarketItem q) =>
        (h.window(regionKey, 7, midday, quote: q)['price'] as List).last
            as num?;
    expect(last(key, reading(39800, 24)), isNull);
    expect(last(key, reading(41400, -1)), isNull);
    h.observe(key, reading(39500, 2));
    h.importActivity(key, [
      (
        at: midday.subtract(const Duration(hours: 1)),
        price: 39800,
        stock: null,
        total: null,
      ),
    ], midday);
    expect(last(key, reading(39000, 3)), 39800);
    expect(last(key, reading(40200, 0)), 40200);
    expect(last(key, reading(0, 0)), 39800);
    expect(last(other, reading(39000, 24)), isNull);
    expect(h.needsPriceBackfill(key, 7, midday), isTrue);
  });
  test(
    'daily totals use consecutive observations and keep regions separate',
    () async {
      final temp = await Directory.systemTemp.createTemp('bsl-market-history-');
      addTearDown(() => temp.delete(recursive: true));
      final now = DateTime.now().toUtc(),
          h = MarketHistory(File('${temp.path}/market.json'));
      final eu = SharedMarketKey(region: 'eu', itemId: '4603'),
          na = SharedMarketKey(region: 'na', itemId: '4603');
      for (final (offset, total) in [(6, 40), (2, 80), (1, 90), (0, 110)]) {
        final at = now.subtract(Duration(days: offset));
        h.observe(
          eu,
          OpportunityMarketItem(
            itemId: '4603',
            basePrice: 100,
            stock: 12,
            totalTrades: total,
            quoteFetchedAt: at,
          ),
        );
      }
      await h.save();
      final next = MarketHistory(h.file);
      await next.load();
      expect(next.window(eu, 7, now)['sales'], [
        null,
        null,
        null,
        null,
        null,
        10,
        20,
      ]);
      expect((next.window(na, 7, now)['analysis'] as Map)['sales'], isNull);
    },
  );
  test(
    'a saved quick check is specific to the region, inventory and hour',
    () async {
      final temp = await Directory.systemTemp.createTemp('bsl-pick-check-');
      addTearDown(() => temp.delete(recursive: true));
      final today = DateTime.now().toUtc();
      final start = DateTime.utc(today.year, today.month, today.day, 23, 45);
      final until = start.add(sharedMarketFreshness);
      final key = SharedMarketKey(region: 'eu', itemId: '100');
      final history = MarketHistory(File('${temp.path}/history.json'));
      history.rememberPickCheck('eu', 'inventory-a', start, until, true, {
        key: start,
      });
      await history.save();
      final saved = MarketHistory(history.file);
      await saved.load();
      final at = start.add(const Duration(minutes: 30));
      final record = saved.pickCheck('eu', 'inventory-a', at)!;
      expect(record['book/$key'], start.millisecondsSinceEpoch);
      expect(record['more'], 1);
      expect(saved.pickCheck('na', 'inventory-a', at), isNull);
      expect(saved.pickCheck('eu', 'inventory-b', at), isNull);
      expect(saved.pickCheck('eu', 'inventory-a', until), isNull);
      saved.rememberPickCheck('eu', 'inventory-b', at, until, false, {
        key: at,
      }, partial: true);
      expect(saved.pickCheck('eu', 'inventory-a', at), isNull);
      expect(saved.pickCheck('eu', 'inventory-b', at)!['more'], 0);
      expect(saved.pickCheck('eu', 'inventory-b', at)!['partial'], 1);
    },
  );
  test(
    'daily prices survive reopening, keep gaps, and never imply sales',
    () async {
      final temp = await Directory.systemTemp.createTemp('bsl-market-series-');
      addTearDown(() => temp.delete(recursive: true));
      final now = DateTime.now().toUtc();
      final eu = SharedMarketKey(region: 'eu', itemId: '9213');
      final na = SharedMarketKey(region: 'na', itemId: '9213');
      final saved = MarketHistory(File('${temp.path}/market.json'));
      final prices = List<int?>.generate(90, (i) => 1000 + i)..[84] = null;
      for (var i = 1; i <= 65; i++) {
        saved.importDailyPrices(
          SharedMarketKey(region: 'eu', itemId: '$i'),
          MarketPriceHistory(now, prices),
        );
      }
      final checkpoint = saved.save();
      saved.importDailyPrices(eu, MarketPriceHistory(now, prices));
      await Future.wait([checkpoint, saved.save()]);
      final reopened = MarketHistory(saved.file);
      await reopened.load();
      expect(reopened.hasDailyPrices(eu, now), isTrue);
      expect(reopened.hasDailyPrices(na, now), isFalse);
      expect(
        reopened.hasDailyPrices(eu, now.add(const Duration(days: 1))),
        isFalse,
      );
      for (final size in [7, 30, 90]) {
        final window = reopened.window(eu, size, now);
        expect(window['price'], [...prices.skip(90 - size), null]);
        for (final field in ['orders', 'stock', 'sales']) {
          expect((window[field] as List).whereType<num>(), isEmpty);
        }
      }
    },
  );
  test(
    'history packets keep zero-price gaps and reject incomplete responses',
    () {
      Uint8List packet(List<String> values, {int code = 0}) =>
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({'resultCode': code, 'resultMsg': values.join('-')}),
            ),
          );
      final values = List.filled(90, '3000')..[8] = '0';
      expect(decodeDailyMarketPrices(packet(values))[8], isNull);
      expect(
        () => decodeDailyMarketPrices(packet(values.take(89).toList())),
        throwsFormatException,
      );
      expect(
        () => decodeDailyMarketPrices(packet(values, code: 21)),
        throwsFormatException,
      );
      values[4] = 'x';
      expect(
        () => decodeDailyMarketPrices(packet(values)),
        throwsFormatException,
      );
    },
  );
  test(
    'archived daily counts are isolated, sparse and survive reopening',
    () async {
      final dir = await Directory.systemTemp.createTemp('bsl-market-archive-');
      addTearDown(() => dir.delete(recursive: true));
      final key = SharedMarketKey(region: 'eu', itemId: '15270');
      final other = SharedMarketKey(region: 'na', itemId: '15270');
      final file = File('${dir.path}/history.json');
      final h = MarketHistory(file);
      final now = DateTime.now().toUtc();
      final today = DateTime.utc(now.year, now.month, now.day);
      String stamp(int days) => today
          .subtract(Duration(days: days))
          .toIso8601String()
          .replaceAll('Z', '');
      final body = jsonEncode({
        'result': {
          'data': {
            'itemId': 15270,
            'enhancementLevels': [
              {
                'enhancementLevel': 0,
                'history': [
                  {'time': stamp(0), 'inStock': -1, 'totalTrades': 3},
                  {
                    'time': stamp(1),
                    'price': 143000000,
                    'inStock': 4,
                    'totalTrades': 10,
                  },
                  {
                    'time': stamp(2),
                    'price': 142000000,
                    'inStock': 0,
                    'totalTrades': 10,
                  },
                  {'time': stamp(3), 'inStock': 1, 'totalTrades': 8},
                  {'time': stamp(5), 'inStock': 25, 'totalTrades': 5},
                ],
              },
            ],
          },
        },
      });
      expect(
        decodeMarketActivity(
          body,
          SharedMarketKey(region: 'eu', itemId: '15269'),
        ),
        isEmpty,
      );
      expect(
        decodeMarketActivity(
          body,
          SharedMarketKey(region: 'eu', itemId: '15270', subId: 1),
        ),
        isEmpty,
      );
      final samples = decodeMarketActivity(body, key);
      expect(samples.first.at, today);
      h.importDailyPrices(key, MarketPriceHistory(now, [142500000, null]));
      h.importActivity(key, samples, now);
      await h.save();
      final next = MarketHistory(file);
      await next.load();
      for (final days in [7, 30, 90]) {
        final w = next.window(key, days, now);
        expect((w['sales'] as List).reversed.take(5), [null, 0, 2, null, null]);
        expect((w['stock'] as List).reversed.take(6), [
          null,
          4,
          0,
          1,
          null,
          25,
        ]);
        expect((w['orders'] as List).whereType<num>(), isEmpty);
      }
      expect((next.window(key, 7, now)['price'] as List).reversed.take(4), [
        null,
        143000000,
        142500000,
        null,
      ]);
      expect(next.archivePricesChecked(key, now), isTrue);
      expect(next.hasActivityArchive(key, now), isTrue);
      expect(next.hasActivityArchive(other, now), isFalse);
      expect(
        next.hasActivityArchive(key, today.add(const Duration(days: 1))),
        isFalse,
      );
    },
  );
  testWidgets('workspace tabs keep Market beside Planner and Exchanges last', (
    tester,
  ) async {
    configureApplicationTestSurface(tester, const Size(1500, 950));
    final theme = SakuraNightGardenSpec.theme;
    final harness = (await tester.runAsync(
      () => ApplicationTestHarness.create(backgroundId: theme.id),
    ))!;
    await tester.pumpWidget(
      ThemeSpecScope(
        spec: theme,
        child: MaterialApp(
          theme: theme.materialTheme(),
          home: Scaffold(
            body: ApplicationWorkspace(
              bundle: harness.bundle,
              marketGateway: const EmptyMarketGateway(),
              enableOpportunityAutoCheck: false,
              enableBetaUpdates: false,
              diagnosticDeferFishPrewarm: true,
              fishMapWorkspace: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final positions = [
      for (final tab in [
        'planner',
        'market',
        'resource-map',
        'gathering',
        'fish-map',
        'opportunities',
      ])
        tester.getCenter(find.byKey(ValueKey('top-workspace-tab-$tab'))).dx,
    ];
    expect(positions, orderedEquals([...positions]..sort()));
    await tester.tap(find.byKey(const ValueKey('top-workspace-tab-fish-map')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await harness.dispose();
    });
  });

  testWidgets('Treasure crafts shows both new skills and the bowl guide', (
    tester,
  ) async {
    configureApplicationTestSurface(tester, const Size(1500, 950));
    final harness = (await tester.runAsync(
      () => ApplicationTestHarness.create(),
    ))!;
    final catalog = CatalogRepository.cached(harness.bundle.catalog);
    final market = (await tester.runAsync(() async {
      final repo = SharedMarketRepository(
        cacheStore: OpportunityMarketCacheStore(
          directory: harness.temporaryDirectory,
        ),
        transport: _BrowseTransport(catalog.bundledMarketId('Beer')!),
        requestSpacing: Duration.zero,
        orderBookRequestSpacing: Duration.zero,
      );
      await repo.ready;
      return repo;
    }))!;
    const theme = SakuraNightGardenSpec.theme;
    await tester.pumpWidget(
      ThemeSpecScope(
        spec: theme,
        child: MaterialApp(
          theme: theme.materialTheme(),
          home: Scaffold(
            body: MarketWorkspace(
              app: harness.bundle.controller,
              catalog: catalog,
              market: market,
              active: true,
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      expect(tester.takeException(), isNull);
    }

    await settle();
    await tester.tap(find.widgetWithText(TextButton, 'Treasure crafts'));
    await settle();
    final search = find.descendant(
      of: find.byKey(const ValueKey('treasure-search')),
      matching: find.byType(TextField),
    );
    for (final (name, ingredient) in [
      ('Skewer', 'Matsul'),
      ('Broken Alchemy Stone Shard', 'Shining Powder'),
    ]) {
      await tester.enterText(search, name);
      await settle();
      final row = find.byKey(ValueKey('skill-recipe-$name'));
      await tester.tap(find.descendant(of: row, matching: find.text(name)));
      await settle();
      if (name == 'Broken Alchemy Stone Shard') {
        expect(find.text('Failed Alchemy Stone synthesis'), findsOneWidget);
      }
      expect(
        find.byKey(ValueKey('treasure-ingredient-$ingredient')),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('Bowl recipe'));
    await settle();
    expect(find.text('Simple Cooking'), findsOneWidget);
    expect(find.text('Crystal of Flavor'), findsOneWidget);
    expect(find.text('Jar of Plenty'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    var done = false;
    final finish = market
        .close()
        .then((_) => harness.dispose())
        .whenComplete(() => done = true);
    for (var i = 0; i < 400 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(done, isTrue);
    await finish;
  });

  testWidgets(
    'Market opens from the title bar, uses inventory and regional quotes, and opens Craft or sell empty',
    (tester) async {
      configureApplicationTestSurface(tester, const Size(1500, 950));
      final harness = (await tester.runAsync(
        () => ApplicationTestHarness.create(
          backgroundId: SakuraNightGardenSpec.theme.id,
        ),
      ))!;
      final app = harness.bundle.controller;
      app.updateDocument(
        (s) => s.copyWith(marketTax: MarketTax(valuePack: true)),
      );
      final catalog = CatalogRepository.cached(harness.bundle.catalog);
      final region = app.active.state.value.market.region.toLowerCase();
      final cache = OpportunityMarketCacheStore(
        directory: harness.temporaryDirectory,
      );
      final now = DateTime.now().toUtc();
      final prices = {
        'Beef': 20700,
        'Pine Timber': 2200,
        'Pine Plank': 5600,
        'Pine Plywood': 15000,
        'Ash Timber': 1900,
        'Ash Plank': 10000,
        'Ash Plywood': 20000,
        'Ship Repair Material': 50000,
      };
      final items = <String, OpportunityMarketItem>{};
      for (final e in prices.entries) {
        final id = catalog.bundledMarketId(e.key)!;
        items[id] = OpportunityMarketItem(
          itemId: id,
          basePrice: e.value,
          stock:
              ({
                'Pine Timber': 51400,
                'Pine Plank': 7400,
                'Pine Plywood': 7300,
              }[e.key] ??
              1900),
          quoteFetchedAt: now,
          bookFetchedAt: now,
          asks: const [],
          bids: const [],
        );
      }
      final otherRegion = region == 'eu' ? 'na' : 'eu';
      final ashId = catalog.bundledMarketId('Ash Timber')!;
      await tester.runAsync(
        () => cache.save({
          region: items,
          otherRegion: {
            ashId: OpportunityMarketItem(
              itemId: ashId,
              basePrice: 700,
              stock: 17,
              quoteFetchedAt: now,
              bookFetchedAt: now,
              asks: const [],
              bids: const [],
            ),
          },
        }),
      );
      final transport = _BrowseTransport(catalog.bundledMarketId('Beer')!);
      final market = (await tester.runAsync(() async {
        final repo = SharedMarketRepository(
          cacheStore: cache,
          transport: transport,
          quoteBatchSize: 200,
          requestSpacing: Duration.zero,
          orderBookRequestSpacing: Duration.zero,
        );
        await repo.ready;
        return repo;
      }))!;
      app.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Test storage',
        quantities: {'Pine Timber': 1000, 'Beef': 10},
      );
      final boundary = GlobalKey();
      const theme = SakuraNightGardenSpec.theme;
      await tester.pumpWidget(
        ThemeSpecScope(
          spec: theme,
          child: MaterialApp(
            theme: theme.materialTheme(),
            builder: (context, child) =>
                RepaintBoundary(key: boundary, child: child!),
            home: Scaffold(
              body: ApplicationWorkspace(
                bundle: harness.bundle,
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
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(tester.takeException(), isNull);
      }

      Future<void> capture(String name) async {
        final dir = Platform.environment['BSL_MARKET_CAPTURE'];
        if (dir == null) return;
        final layer =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await layer.toImage(pixelRatio: 1.5);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await settle();
      expect(find.byType(MarketWorkspace), findsNothing);
      await tester.tap(find.byKey(const ValueKey('top-workspace-tab-market')));
      await settle();
      expect(
        find.byKey(const ValueKey('market-browse-search')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('centered-market-search')),
        findsNothing,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Craft or sell'));
      await settle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('centered-market-search')),
        matching: find.byType(TextField),
      );
      void checkEmpty() {
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
        expect(find.text('Compare'), findsNothing);
        expect(find.text('Recipe'), findsNothing);
        expect(find.byType(InventoryCountBadge), findsNothing);
      }

      Future<void> pickItem(String item) async {
        await tester.tap(field);
        await tester.enterText(field, item);
        await settle();
        await tester.tap(find.widgetWithText(ListTile, item));
        await settle();
      }

      checkEmpty();
      final craftSearch = tester.getRect(field);
      final craftIcon = tester.getRect(
        find.descendant(of: field, matching: find.byIcon(Icons.search)),
      );
      final craftHint = tester.getRect(find.text('Find an item'));
      BoxDecoration marketSurface() => tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.byType(OpenItemSearch),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .firstWhere(
            (decoration) =>
                decoration.color == theme.palette.surface.withAlpha(233),
          );
      final craftSurface = marketSurface();
      final heading = tester.widget<Text>(
        find.byKey(const ValueKey('centered-market-title')),
      );
      expect(heading.style!.fontFamily, 'Georgia');
      expect(heading.style!.fontFeatures, const [
        ui.FontFeature.enable('smcp'),
      ]);
      await capture('market-empty');
      await pickItem('Ash Timber');
      Finder routeRow(String name) =>
          find.byKey(ValueKey('grouped-route-$name'));
      num? proceeds(String name) => tester
          .widget<OpportunitySilverAmount>(
            find.descendant(
              of: routeRow(name),
              matching: find.byType(OpportunitySilverAmount),
            ),
          )
          .value;
      final ashExample = find.text('Example · 100 Ash Timber');
      expect(ashExample, findsOneWidget);
      expect(app.active.state.value.inventory['Ash Timber'] ?? 0, 0);
      expect(
        tester
            .widget<InventoryCountBadge>(
              find.byWidgetPredicate(
                (w) => w is InventoryCountBadge && w.showLabel,
              ),
            )
            .owned,
        0,
      );
      expect(proceeds('Ash Timber'), closeTo(160550, .01));
      Finder switchTo(String target) => find.descendant(
        of: find.byType(MarketWorkspace),
        matching: find.byKey(ValueKey('market-region:$target')),
      );
      await tester.tap(switchTo(otherRegion));
      await settle();
      expect(proceeds('Ash Timber'), closeTo(59150, .01));
      expect(
        find.descendant(of: routeRow('Ash Timber'), matching: find.text('17')),
        findsOneWidget,
      );
      await tester.tap(switchTo(region));
      await settle();
      expect(proceeds('Ash Timber'), closeTo(160550, .01));
      expect(proceeds('Ash Plank'), closeTo(422500, .01));
      expect(proceeds('Ash Plywood'), closeTo(211250, .01));
      expect(
        find.descendant(
          of: routeRow('Ash Timber'),
          matching: find.text('${compact(1900)} each'),
        ),
        findsOneWidget,
      );
      expect(proceeds('Ship Repair Material'), greaterThan(0));
      await tester.tap(routeRow('Ship Repair Material'));
      await settle();
      expect(find.text('≈ 0'), findsNothing);
      await capture('ash-timber-example');
      app.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Test storage',
        quantities: {'Pine Timber': 1000, 'Ash Timber': 1, 'Beef': 10},
      );
      await settle();
      expect(ashExample, findsNothing);
      expect(proceeds('Ash Timber'), closeTo(1605.5, .01));
      expect(proceeds('Ash Plank'), 0);
      await tester.enterText(field, '');
      await settle();
      checkEmpty();
      await tester.tap(field);
      await settle();
      expect(find.byType(ListTile), findsNothing);
      await pickItem('Pine Timber');
      await tester.enterText(field, '');
      await settle();
      checkEmpty();
      await pickItem('Pine Timber');
      expect(
        find.byKey(const ValueKey('grouped-route-Pine Plank')),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<InventoryCountBadge>(find.byType(InventoryCountBadge))
            .any((b) => b.owned == 1000),
        isTrue,
      );
      final amounts = tester.widgetList<OpportunitySilverAmount>(
        find.byType(OpportunitySilverAmount),
      );
      expect(
        amounts.map((a) => a.value?.round()),
        containsAll([1859000.0, 2366000.0, 1584375.0]),
      );
      await capture('market-wide');
      final browse = find.widgetWithText(TextButton, 'Browse');
      final craft = find.widgetWithText(TextButton, 'Craft or sell');
      void checkNavigation() {
        final title = tester.getRect(find.byType(AppBrandLockup));
        final first = tester.getRect(browse);
        final second = tester.getRect(craft);
        expect(title.size, const Size(200, 166));
        expect(first.size, const Size(200, 52));
        expect(second.size, first.size);
        expect(first.top - title.bottom, 38);
        expect(second.top - first.bottom, 6);
        expect(first.center.dx, title.center.dx);
        expect(second.center.dx, title.center.dx);
        for (final label in ['Browse', 'Craft or sell']) {
          final style = tester.widget<Text>(find.text(label).first).style!;
          expect(style.fontFamily, 'Georgia');
          expect(style.fontSize, 19.5);
          expect(style.fontFeatures, const [ui.FontFeature.enable('smcp')]);
        }
      }

      checkNavigation();
      tester.view.physicalSize = const Size(1200, 800);
      await settle();
      checkNavigation();
      await capture('market-compact');
      app.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Test storage',
        quantities: {'Pine Timber': 500, 'Ash Timber': 200},
      );
      await settle();
      expect(
        tester
            .widgetList<InventoryCountBadge>(find.byType(InventoryCountBadge))
            .any((badge) => badge.owned == 500),
        isTrue,
      );
      expect(
        tester
            .widgetList<OpportunitySilverAmount>(
              find.byType(OpportunitySilverAmount),
            )
            .map((value) => value.value?.round()),
        contains(929500),
      );
      await tester.tap(
        find.byKey(const ValueKey('grouped-route-Pine Plywood')),
      );
      await settle();
      expect(find.text('Pine Plank'), findsAtLeastNWidgets(2));
      await tester.tap(find.byType(TextField).last);
      await tester.enterText(find.byType(TextField).last, 'Ash Timber');
      await settle();
      await tester.tap(find.widgetWithText(ListTile, 'Ash Timber'));
      await settle();
      expect(
        find.byKey(const ValueKey('grouped-route-Ash Plank')),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<InventoryCountBadge>(find.byType(InventoryCountBadge))
            .any((b) => b.owned == 200),
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('top-workspace-tab-planner')));
      await settle();
      await tester.tap(find.byKey(const ValueKey('top-workspace-tab-market')));
      await settle();
      checkEmpty();
      await pickItem('Ash Timber');
      Focus.of(tester.element(find.text('Browse'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle();
      expect(find.text('Gathering'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        Focus.of(
          tester.element(
            find.descendant(of: craft, matching: find.text('Craft or sell')),
          ),
        ).hasPrimaryFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await settle();
      checkEmpty();
      await tester.tap(browse);
      await settle();
      final rail = find
          .ancestor(of: browse, matching: find.byType(CustomScrollView))
          .first;
      final scroller = find
          .descendant(of: rail, matching: find.byType(Scrollable))
          .first;
      await tester.tap(
        find.descendant(of: rail, matching: find.text('Gathering')),
      );
      await settle();
      final stock = find.descendant(of: rail, matching: find.text('Stock'));
      await tester.scrollUntilVisible(stock, 150, scrollable: scroller);
      await settle();
      expect(stock.hitTestable(), findsOneWidget);
      await tester.scrollUntilVisible(browse, -200, scrollable: scroller);
      await settle();
      // Collapse the gathering methods so Food is back in view.
      await tester.tap(
        find.descendant(of: rail, matching: find.text('All items')).first,
      );
      await settle();
      await tester.tap(find.text('Food'));
      await settle();
      expect(find.text('Beer'), findsOneWidget);
      final card = find.byKey(
        ValueKey('consistent-market-${transport.foodId}'),
      );
      Finder toggle(String mode) =>
          find.byKey(ValueKey('market-graph-toggle-$mode'));
      List<MarketGraphPainter> graphsIn(Finder parent) => tester
          .widgetList<CustomPaint>(
            find.descendant(of: parent, matching: find.byType(CustomPaint)),
          )
          .map((paint) => paint.painter)
          .whereType<MarketGraphPainter>()
          .toList();
      MarketGraphPainter beerGraph(String mode) =>
          graphsIn(card).singleWhere((p) => p.mode == mode);
      for (final days in [30, 7, 90]) {
        await tester.tap(find.text('$days days'));
        await settle();
        expect(graphsIn(card).map((p) => p.mode), ['price']);
        expect(beerGraph('price').data['price'], [
          ...List.generate(days, (i) => 1090 - days + i),
          100,
        ]);
        expect(transport.historyReads[transport.foodId], 1);
      }
      await tester.tap(find.text('Sales').first);
      await settle();
      expect(
        (beerGraph('sales').data['sales'] as List).whereType<num>(),
        isEmpty,
      );
      await tester.tap(find.text('Price').first);
      await settle();
      expect(transport.historyReads[transport.foodId], 1);
      expect(find.text('Most traded · all time'), findsOneWidget);
      expect(find.text('Trades to date'), findsOneWidget);
      expect(find.text('Sales rising'), findsNothing);
      await tester.tap(find.text('All items').first);
      await settle();
      expect(find.text('In your inventory'), findsWidgets);
      expect(find.text('Profitable to craft'), findsWidgets);
      await tester.tap(find.text('7 days'));
      await settle();
      Rect browseSearchBox() =>
          tester.getRect(find.byKey(const ValueKey('market-browse-search')));
      Rect inventoryBox() =>
          tester.getRect(find.byKey(const ValueKey('market-use-inventory')));
      Rect graphBox() => tester.getRect(toggle('price'));
      Rect periodBox() =>
          tester.getRect(find.widgetWithText(TextButton, '7 days'));
      void checkColumns({bool searchAbove = false}) {
        final middle = tester.getCenter(toggle('stock'));
        final search = browseSearchBox();
        final icon = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('market-browse-search')),
            matching: find.byIcon(Icons.search),
          ),
        );
        final hint = tester.getRect(find.text('Find an item'));
        expect(
          search.left,
          closeTo(
            tester
                .getRect(find.byKey(const ValueKey('calm-market-scroll')))
                .left,
            1,
          ),
        );
        expect(search.width, closeTo(craftSearch.width, 1));
        expect(search.height, closeTo(craftSearch.height, 1));
        expect(icon.height, closeTo(craftIcon.height, 1));
        expect(
          icon.left - search.left,
          closeTo(craftIcon.left - craftSearch.left, 1),
        );
        expect(hint.height, closeTo(craftHint.height, 1));
        expect(
          hint.left - search.left,
          closeTo(craftHint.left - craftSearch.left, 1),
        );
        expect(marketSurface(), craftSurface);
        expect(tester.getCenter(toggle('price')).dx, closeTo(middle.dx, 1));
        expect(tester.getCenter(toggle('sales')).dy, greaterThan(middle.dy));
        final midPeriod = tester.getCenter(
          find.widgetWithText(TextButton, '30 days'),
        );
        expect(midPeriod.dy, closeTo(middle.dy, 1));
        expect(inventoryBox().center.dy, closeTo(middle.dy, 1));
        final manual = tester.getCenter(
          find.widgetWithText(TextButton, 'Manual'),
        );
        final suggested = tester.getCenter(
          find.widgetWithText(TextButton, 'Suggested'),
        );
        expect(manual.dx, closeTo(suggested.dx, 1));
        expect((manual.dy + suggested.dy) / 2, closeTo(middle.dy, 1));
        if (searchAbove) {
          expect(search.bottom, lessThan(graphBox().top));
        } else {
          expect(search.center.dy, closeTo(middle.dy, 1));
        }
      }

      checkColumns();
      expect(graphBox().width, greaterThanOrEqualTo(95));
      expect(periodBox().height, greaterThanOrEqualTo(32));
      await capture('suggested-compact');
      tester.view.physicalSize = const Size(1572, 988);
      await settle();
      expect(
        tester.getSize(find.widgetWithText(TextButton, 'Browse')).height,
        greaterThanOrEqualTo(42),
      );
      expect(
        tester.widget<Text>(find.text('Browse')).style!.fontSize,
        greaterThanOrEqualTo(16),
      );
      expect(browseSearchBox().right + 22, lessThan(graphBox().left));
      expect(
        browseSearchBox().center.dy,
        inInclusiveRange(inventoryBox().top, inventoryBox().bottom),
      );
      expect(
        periodBox().left - tester.getTopRight(toggle('sales')).dx,
        greaterThanOrEqualTo(16),
      );
      final pageRight = tester
          .getRect(find.byKey(const ValueKey('calm-market-scroll')))
          .right;
      expect(inventoryBox().right, closeTo(pageRight, 1));
      expect(graphBox().width, greaterThan(110));
      await capture('suggested-wide');
      final wideGraphWidth = graphBox().width;
      tester.view.physicalSize = const Size(1920, 1080);
      await settle();
      checkColumns();
      expect(graphBox().width, greaterThan(wideGraphWidth));
      await capture('suggested-large');
      tester.view.physicalSize = const Size(920, 900);
      await settle();
      checkColumns(searchAbove: true);
      await capture('search-stacked');
      tester.view.physicalSize = const Size(1572, 988);
      await settle();
      await tester.tap(find.text('Manual'));
      await settle();
      expect(find.text('30 days'), findsOneWidget);
      await tester.tap(find.text('7 days'));
      await settle();
      await capture('market-browse');
      final marketTab = find.byKey(const ValueKey('top-workspace-tab-market'));
      final emblem = tester.widget<AvailabilityGameIcon>(
        find.descendant(
          of: marketTab,
          matching: find.byType(AvailabilityGameIcon),
        ),
      );
      expect(emblem.artwork, AvailabilityArtwork.stock);
      Future<void> chooseBrowse(String label) async {
        final choice = find
            .descendant(of: rail, matching: find.text(label))
            .first;
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await settle();
      }

      Future<void> searchBrowse(String name) async {
        final field = find.descendant(
          of: find.byKey(const ValueKey('market-browse-search')),
          matching: find.byType(EditableText),
        );
        await tester.enterText(field, name);
        await tester.pump(const Duration(milliseconds: 350));
        await settle();
      }

      Finder itemCard(String name) =>
          find.byKey(ValueKey('market-browse-$name'));
      await chooseBrowse('All items');
      await searchBrowse('Great Ocean Oil');
      final oil = itemCard('Great Ocean Oil');
      await tester.ensureVisible(oil);
      await tester.tap(
        find
            .descendant(
              of: oil,
              matching: find.byKey(const ValueKey('Great Ocean Oil')),
            )
            .first,
      );
      await settle();
      final info = find.byKey(
        const ValueKey(
          'planner-acquisition-card:market-browse-Great Ocean Oil',
        ),
      );
      expect(info, findsOneWidget);
      expect(
        find.descendant(
          of: info,
          matching: find.textContaining('Blue Whale', findRichText: true),
        ),
        findsWidgets,
      );
      await tester.tapAt(const Offset(1, 1));
      await settle();
      expect(info, findsNothing);
      await chooseBrowse('Gathering');
      expect(
        find.descendant(of: rail, matching: find.text('Milking')),
        findsNothing,
      );
      await searchBrowse('Milk');
      expect(itemCard('Milk'), findsOneWidget);
      await chooseBrowse('Fluid collecting');
      expect(itemCard('Milk'), findsNothing);
      await searchBrowse('Troll Blood');
      expect(itemCard('Troll Blood'), findsOneWidget);
      await searchBrowse('Lion Blood');
      expect(itemCard('Lion Blood'), findsOneWidget);
      await chooseBrowse('Butchering');
      await searchBrowse('Scorpion Meat');
      expect(itemCard('Scorpion Meat'), findsOneWidget);
      await chooseBrowse('Hunting');
      expect(itemCard('Scorpion Meat'), findsOneWidget);
      await searchBrowse('Lion Blood');
      expect(itemCard('Lion Blood'), findsOneWidget);
      await searchBrowse('Troll Blood');
      expect(itemCard('Troll Blood'), findsNothing);
      await searchBrowse('Beef');
      await tester.tap(find.text('Suggested'));
      await tester.tap(
        find.descendant(of: rail, matching: find.text('Gathering')),
      );
      await settle();
      final beef = find.byKey(const ValueKey('market-browse-Beef'));
      await tester.ensureVisible(beef);
      await tester.tap(beef, buttons: kSecondaryMouseButton);
      final showLocations = find.text('Show gathering locations');
      for (var i = 0; i < 30 && showLocations.evaluate().isEmpty; i++) {
        await settle();
      }
      expect(showLocations, findsOneWidget);
      expect(find.text('Add to to-do list'), findsOneWidget);
      await capture('beef-sources');
      await tester.tap(showLocations);
      await settle();
      final map = tester.widget<ResourceMapWorkspace>(
        find.byType(ResourceMapWorkspace),
      );
      expect(map.controller!.request?.materialName, 'Beef');
      expect(map.controller!.request?.resourceId, 'item:7906');
      expect(map.controller!.request?.source.name, 'manualGathering');
      // Mount Browse against a new store, just as on first use.
      final inventoryHarness = (await tester.runAsync(
        () => ApplicationTestHarness.create(
          backgroundId: SakuraNightGardenSpec.theme.id,
        ),
      ))!;
      final inventoryApp = inventoryHarness.bundle.controller;
      inventoryApp.updateDocument(
        (s) => s.copyWith(marketTax: MarketTax(valuePack: true)),
      );
      final archive = _FixtureArchive();
      // A stocked kitchen and warehouse exercise both groups and multi-row layouts.
      const pickMarket = {
        'Wheat Flour': (
          price: 1450,
          stock: 0,
          bids: 870,
          daily: 84210,
          owned: 0,
        ),
        'Flax Thread': (
          price: 7480,
          stock: 640,
          bids: 0,
          daily: 57000,
          owned: 0,
        ),
        'Flax': (price: 560, stock: 3144, bids: 0, daily: 24000, owned: 1900),
        'Ash Plank': (
          price: 25500,
          stock: 6400,
          bids: 0,
          daily: 26000,
          owned: 0,
        ),
        'Ash Timber': (
          price: 1300,
          stock: 7200,
          bids: 0,
          daily: 90000,
          owned: 6500,
        ),
        'Melted Zinc Shard': (
          price: 12400,
          stock: 820,
          bids: 0,
          daily: 42600,
          owned: 0,
        ),
        'Zinc Ore': (
          price: 1800,
          stock: 7000,
          bids: 0,
          daily: 81000,
          owned: 3100,
        ),
        'Tough Hide': (
          price: 15700,
          stock: 6100,
          bids: 0,
          daily: 39050,
          owned: 1250,
        ),
        'Perfume of Courage': (
          price: 4200000,
          stock: 1830,
          bids: 660,
          daily: 4620,
          owned: 336,
        ),
        'Chicken Meat': (
          price: 8900,
          stock: 45100,
          bids: 0,
          daily: 1400000,
          owned: 19200,
        ),
        'Milk': (
          price: 18000,
          stock: 10950,
          bids: 0,
          daily: 312000,
          owned: 1400,
        ),
        'Egg': (
          price: 13500,
          stock: 24000,
          bids: 910,
          daily: 416300,
          owned: 810,
        ),
      };
      for (final e in pickMarket.entries) {
        archive.dailySales[catalog.bundledMarketId(e.key)!] = e.value.daily;
      }
      transport.missingDaily = true;
      transport.wheatId = catalog.bundledMarketId('Wheat')!;
      var marketTime = DateTime.now().toUtc();
      final fresh = SharedMarketRepository(
        transport: transport,
        utcNow: () => marketTime,
        requestSpacing: Duration.zero,
        orderBookRequestSpacing: Duration.zero,
        quoteBatchSize: 200,
      );
      final sharedFile = _PublishedPriceFixture();
      addTearDown(sharedFile.close);
      await tester.pumpWidget(
        ThemeSpecScope(
          spec: theme,
          child: MaterialApp(
            theme: theme.materialTheme(),
            builder: (_, child) =>
                RepaintBoundary(key: boundary, child: child!),
            home: Scaffold(
              body: MarketWorkspace(
                app: inventoryApp,
                catalog: catalog,
                market: fresh,
                dailyFeed: sharedFile,
                active: true,
                activityArchive: archive,
              ),
            ),
          ),
        ),
      );
      await settle();
      await tester.tap(find.widgetWithText(TextButton, 'Browse'));
      await settle();
      await tester.tap(find.text('Food'));
      await settle();
      expect((beerGraph('price').data['price'] as List).reversed.take(2), [
        100,
        1400,
      ]);
      await tester.tap(find.text('Sales').first);
      await settle();
      expect(
        archive.keys.where((k) => k.itemId == transport.foodId),
        hasLength(1),
      );
      for (final days in [7, 30, 90]) {
        await tester.tap(find.text('$days days'));
        await settle();
        expect(beerGraph('sales').data['sales'], List.filled(days, 3));
      }
      await capture('archive-sales');
      await tester.tap(toggle('stock'));
      await settle();
      expect(graphsIn(card).map((p) => p.mode), ['price', 'stock', 'sales']);
      expect(
        (beerGraph('stock').data['stock'] as List).whereType<num>().length,
        91,
      );
      expect(
        archive.keys.where((k) => k.itemId == transport.foodId),
        hasLength(1),
      );
      expect(
        find.descendant(of: card, matching: find.text('Orders 0')),
        findsNothing,
      );
      expect(find.text('Preorders'), findsNothing);
      await tester.tap(card);
      await settle();
      final detail = find.byKey(
        ValueKey('market-charts-detail-${transport.foodId}'),
      );
      expect(graphsIn(detail).map((p) => p.mode), ['price', 'stock', 'sales']);
      expect(tester.getSize(detail).width, greaterThan(380));
      expect(
        tester.getTopLeft(detail).dx,
        greaterThan(tester.getTopRight(card).dx),
      );
      expect(find.text('Profit at finish'), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^(Sell ingredients|Skip crafting)$')),
        findsOneWidget,
      );
      expect(find.text('This step'), findsOneWidget);
      expect(find.text('From start'), findsOneWidget);
      expect(find.text('Recipe'), findsOneWidget);
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await tester.ensureVisible(detail);
      await settle();
      final chartTop =
          tester.getTopLeft(detail) +
          Offset(tester.getSize(detail).width / 2, 24);
      await mouse.addPointer(location: chartTop);
      await mouse.moveTo(chartTop + const Offset(5, 0));
      await tester.pump();
      final cursorDays = graphsIn(detail).map((p) => p.dayIndex).toSet();
      expect(cursorDays, hasLength(1));
      expect(cursorDays.single, inInclusiveRange(44, 47));
      await mouse.moveTo(
        Offset(tester.getTopRight(detail).dx - 4, chartTop.dy),
      );
      await tester.pump();
      expect(graphsIn(detail).first.dayIndex, 90);
      expect(
        find.descendant(of: detail, matching: find.text('100')),
        findsWidgets,
      );
      await mouse.removePointer();
      await tester.pump();
      await capture('comparison-wide');
      tester.view.physicalSize = const Size(920, 900);
      await settle();
      expect(
        tester.getTopLeft(detail).dy,
        greaterThan(tester.getBottomLeft(card).dy),
      );
      await tester.ensureVisible(find.byTooltip('Close details'));
      await settle();
      await capture('comparison-compact');
      await tester.tap(find.byTooltip('Close details'));
      await settle();
      expect(detail, findsNothing);
      tester.view.physicalSize = const Size(1572, 988);
      await tester.ensureVisible(toggle('stock'));
      await settle();
      await tester.tap(toggle('price'));
      await tester.tap(toggle('stock'));
      await tester.tap(toggle('sales'));
      await settle();
      expect(graphsIn(card).map((p) => p.mode), ['sales']);
      await tester.tap(toggle('stock'));
      await tester.tap(toggle('price'));
      await settle();
      expect(graphsIn(card).map((p) => p.mode), ['price', 'stock', 'sales']);
      expect(
        archive.keys.where((k) => k.itemId == transport.foodId),
        hasLength(1),
      );
      final browseField = find.descendant(
        of: find.byKey(const ValueKey('market-browse-search')),
        matching: find.byType(TextField),
      );
      final inventoryButton = find.byKey(
        const ValueKey('market-use-inventory'),
      );
      final periods = [
        for (final days in [7, 30, 90])
          tester.getCenter(find.text('$days days').first),
      ];
      expect(periods[0].dx, closeTo(periods[2].dx, 1));
      expect(periods[0].dy, lessThan(periods[1].dy));
      expect(periods[1].dy, lessThan(periods[2].dy));
      await tester.enterText(browseField, 'pickled vegetables');
      await settle();
      final pickVegetables = find.widgetWithText(
        ListTile,
        'Pickled Vegetables',
      );
      expect(pickVegetables, findsOneWidget);
      expect(
        tester.getRect(pickVegetables).width,
        closeTo(browseSearchBox().width, 1),
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle();
      expect(find.byTooltip('Close details'), findsOneWidget);
      expect(card, findsNothing);
      final branch = find.byKey(
        const ValueKey('market-branch-Pickled Vegetables/Vinegar'),
      );
      expect(branch, findsOneWidget);
      Future<void> tapVisible(Finder target) async {
        await tester.ensureVisible(target);
        await settle();
        await tester.tap(target);
        await settle();
      }

      await tapVisible(branch);
      expect(
        tester
            .widget<Semantics>(
              find.ancestor(of: branch, matching: find.byType(Semantics)).first,
            )
            .properties
            .expanded,
        isTrue,
      );
      await tapVisible(find.text('Final step'));
      expect(find.text('Vinegar'), findsOneWidget);
      await tapVisible(find.text('From scratch'));
      expect(find.text('Vinegar'), findsNWidgets(2));
      await tapVisible(find.text('Recipe'));
      expect(branch, findsNothing);
      await tapVisible(find.text('Recipe'));
      expect(branch, findsOneWidget);
      await tester.ensureVisible(browseField);
      await settle();
      // Separate known quotes from the partial-price checks above.
      for (final name in [
        'Corn Flour',
        'Corn Dough',
        'Soft Bread',
        'Eilton Sandwich',
        'Cooking Honey',
        'Citron Juice',
        'Citron Candy',
        'Balacs Lunchbox',
        'Corn',
        'Egg',
        'Milk',
        'Citron',
        'Wild Beehive',
      ]) {
        final id = catalog.bundledMarketId(name)!;
        transport.lunchboxPrices[id] = name == 'Corn Dough' ? 25000 : 100;
      }
      await tester.enterText(browseField, 'Balacs Lunchbox');
      await settle();
      await tester.tap(find.widgetWithText(ListTile, 'Balacs Lunchbox'));
      await settle();
      expect(find.text('Soft Bread'), findsOneWidget);
      expect(find.text('Best stop'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey('market-branch-Balacs Lunchbox/Eilton Sandwich'),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('From scratch'));
      await settle();
      final routeFigures = [
        for (final scratch in [true, false])
          find.byKey(ValueKey('route-finish-$scratch')),
      ];
      final gains = [
        for (final f in routeFigures) tester.widget<Text>(f).data!,
      ];
      expect(gains, isNot(contains('—')));
      expect(gains[0], isNot(gains[1]));
      final doughAmount = find.byKey(
        const ValueKey('route-total-Corn Dough-true'),
      );
      final amountText = find.descendant(
        of: doughAmount,
        matching: find.byType(Text),
      );
      final abbreviated = tester.widget<Text>(amountText).data;
      await tester.ensureVisible(doughAmount);
      await settle();
      final hover = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await hover.addPointer(location: tester.getCenter(doughAmount));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<Text>(amountText).data, abbreviated);
      expect(
        find.ancestor(of: doughAmount, matching: find.byType(Tooltip)),
        findsNothing,
      );
      await hover.removePointer();
      await tapVisible(doughAmount);
      expect(tester.widget<Text>(amountText).data, isNot(abbreviated));
      await tapVisible(doughAmount);
      expect(tester.widget<Text>(amountText).data, abbreviated);
      await tester.ensureVisible(find.text('From scratch'));
      await settle();
      await capture('lunchbox-crafting-stops');
      await tapVisible(find.text('Final step'));
      expect(find.text('Soft Bread'), findsNothing);
      expect(find.text('Eilton Sandwich'), findsOneWidget);
      expect([
        for (final f in routeFigures) tester.widget<Text>(f).data!,
      ], gains);
      expect(
        find.byKey(const ValueKey('max-buy-Balacs Lunchbox/Eilton Sandwich')),
        findsOneWidget,
      );
      await capture('lunchbox-final-step');
      // The Browse header scrolls away with the lazy results.
      final feed = find
          .descendant(
            of: find.byKey(const ValueKey('calm-market-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(feed).position.jumpTo(0);
      await settle();
      await tester.ensureVisible(find.byTooltip('Clear search'));
      await settle();
      await tester.tap(find.byTooltip('Clear search'));
      await settle();
      expect(tester.widget<TextField>(browseField).controller!.text, isEmpty);
      expect(find.byTooltip('Close details'), findsNothing);
      await tester.enterText(browseField, 'zzzzzz');
      await settle();
      expect(find.text('No matching items.'), findsOneWidget);
      await tester.enterText(browseField, 'beer');
      await settle();
      await tester.tap(find.widgetWithText(ListTile, 'Beer'));
      await settle();
      final cooking = inventoryApp.modes.values.firstWhere(
        (m) => m.recipes.containsKey('Beer') && m.recipes['Beer']!.isCraftable,
      );
      final recipe = cooking.recipes['Beer']!.resolveVariant(
        cooking.selectedRecipeVariantId('Beer'),
      );
      final yieldCount = inventoryApp.assembly.engine.outputPerCraft(
        recipe: recipe,
        state: inventoryApp.assembly.plannerState(cooking.state.value),
      );
      final net = marketNetProceeds(100, inventoryApp.marketTax.value);
      final materials = {
        for (final i in recipe.ingredients) i.name: i.quantity,
      };
      final displayed = find
          .descendant(of: card, matching: find.byType(OpportunitySilverAmount))
          .first;
      double value() =>
          tester.widget<OpportunitySilverAmount>(displayed).value!.toDouble();
      void setWheat(double amount) =>
          inventoryApp.active.applyReviewedInventoryScreenshotToLocation(
            locationName: 'Test kitchen',
            quantities: {...materials, 'Wheat': amount},
          );
      final original = value();
      setWheat(3);
      await settle();
      for (final ingredient in materials.entries) {
        expect(
          inventoryApp.active.state.value.inventory[ingredient.key],
          ingredient.key == 'Wheat' ? 3 : ingredient.value,
          reason: ingredient.key,
        );
      }
      expect(
        fresh
            .cachedItem(
              SharedMarketKey(region: region, itemId: transport.wheatId!),
            )
            ?.basePrice,
        11,
        reason: 'test wheat quote',
      );
      expect(value(), original);
      await tester.tap(inventoryButton);
      await settle();
      expect(find.text('For 1 craft'), findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.text('After purchases / item'),
        ),
        findsOneWidget,
      );
      expect(find.text('Buy 2'), findsOneWidget);
      expect(value(), closeTo(net - 2 * 11 / yieldCount, .00001));
      await capture('market-inventory');
      setWheat(12);
      await settle();
      expect(value(), closeTo(net, .00001));
      expect(find.text('Buy 0'), findsNWidgets(materials.length));
      await tester.tap(inventoryButton);
      await settle();
      expect(value(), original);
      expect(find.text('Buy 0'), findsNothing);
      expect(inventoryApp.active.state.value.inventory['Wheat'], 12);
      inventoryApp.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Test kitchen',
        quantities: {
          ...materials,
          'Wheat': 1220,
          for (final e in pickMarket.entries)
            if (e.value.owned > 0) e.key: e.value.owned.toDouble(),
        },
      );
      final pickKeys = <SharedMarketKey>{};
      for (final e in pickMarket.entries) {
        final id = catalog.bundledMarketId(e.key)!;
        transport.lunchboxPrices[id] = e.value.price;
        transport.ingredientStock[id] = e.value.stock;
        transport.pickBooks[id] =
            '${e.value.price}-${e.value.stock}-${e.value.bids}';
        pickKeys.add(SharedMarketKey(region: region, itemId: id));
      }
      await tester.runAsync(
        () => fresh.fetch(
          quoteKeys: pickKeys,
          bookKeys: pickKeys,
          forceRefresh: true,
        ),
      );
      final heldBook = Completer<void>();
      transport.holdOneBook = heldBook;
      addTearDown(() {
        if (!heldBook.isCompleted) heldBook.complete();
      });
      final coldScan = Stopwatch()..start();
      await tapVisible(find.widgetWithText(TextButton, 'Market picks'));
      await settle();
      // Keep the last finished board in place throughout a manual refresh.
      final previousCards = tester
          .widgetList<Material>(find.byType(Material))
          .map((w) => w.key)
          .whereType<PageStorageKey<String>>()
          .where((key) => key.value.startsWith('pick-'))
          .toList();
      // This test exercises the explicit full live scan with a delayed listing.
      await tester.tap(find.byKey(const ValueKey('market-picks-refresh')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await capture('market-refresh-menu');
      await tester.tap(find.text('Check live market'));
      await tester.pump();
      final loadingPlan = find.byKey(const ValueKey('market-picks-loading'));
      expect(find.text('Graphs'), findsNothing);
      final flourPick = find.byKey(
        const PageStorageKey('pick-craft-Wheat Flour'),
      );
      final sellSection = find.text('Sell as is');
      // An unfinished plan must not replace the completed one while a listing is held.
      for (var i = 0; i < 350 && !transport.bookHeld; i++) {
        // Let the live lookup reach the delayed listing.
        await tester.pump(const Duration(milliseconds: 4));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      expect(transport.bookHeld, isTrue);
      if (previousCards.isEmpty) {
        expect(loadingPlan, findsOneWidget);
        expect(flourPick, findsNothing);
        await capture('market-picks-loading');
      } else {
        expect(loadingPlan, findsNothing);
        expect(
          tester
              .widgetList<Material>(find.byType(Material))
              .map((w) => w.key)
              .whereType<PageStorageKey<String>>()
              .where((key) => key.value.startsWith('pick-')),
          previousCards,
        );
      }
      final refreshSlot = find.byKey(const ValueKey('market-picks-refresh'));
      final checkingRect = tester.getRect(refreshSlot);
      expect(
        find.byTooltip(RegExp(r'^(Checking picks|Waiting for market)')),
        findsOneWidget,
      );
      heldBook.complete();
      for (
        var i = 0;
        i < 650 &&
            (flourPick.evaluate().isEmpty ||
                sellSection.evaluate().isEmpty ||
                find
                    .byTooltip(RegExp(r'^(Checking picks|Waiting for market)'))
                    .evaluate()
                    .isNotEmpty);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 80));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
      }
      debugPrint(
        'Market Picks, fresh fixture: ${coldScan.elapsedMilliseconds} ms',
      );
      expect(flourPick, findsOneWidget);
      expect(sellSection, findsOneWidget);
      expect(tester.getRect(refreshSlot), checkingRect);
      expect(
        tester
            .widget<Tooltip>(
              find
                  .descendant(of: refreshSlot, matching: find.byType(Tooltip))
                  .first,
            )
            .message,
        contains('Last checked'),
      );
      expect(find.text('Show more'), findsNothing);
      final detailPanel = find.byKey(const ValueKey('market-pick-details'));
      expect(detailPanel, findsNothing);
      expect(tester.getSize(flourPick).width, inInclusiveRange(290, 414));
      expect(
        find.descendant(
          of: flourPick,
          matching: find.text('over selling your materials'),
        ),
        findsOneWidget,
      );
      expect(find.text('Picks'), findsNothing);
      expect(find.textContaining('All inventory ·'), findsNothing);
      expect(find.textContaining('GitHub prices ·'), findsNothing);
      expect(flourPick, findsOneWidget);
      await capture('market-picks-board');
      await tapVisible(
        find.descendant(
          of: flourPick,
          matching: find.byIcon(Icons.expand_more),
        ),
      );
      expect(find.text('Sale after tax'), findsOneWidget);
      expect(find.text('Extra silver'), findsOneWidget);
      expect(find.text('1.220 crafts · ≈3.050 to sell'), findsOneWidget);
      expect(
        tester.getTopLeft(detailPanel).dx,
        greaterThan(tester.getTopRight(flourPick).dx),
      );
      final tagRows = find.descendant(
        of: detailPanel,
        matching: find.byType(MarketCountBadges),
      );
      expect(
        tester
            .widgetList<MarketCountBadges>(tagRows)
            .any((b) => b.stock == 0 && b.preorders == 870),
        isTrue,
      );
      final ownedTags = find.descendant(
        of: detailPanel,
        matching: find.byType(InventoryCountBadge),
      );
      expect(
        tester
            .widgetList<InventoryCountBadge>(ownedTags)
            .any((b) => b.owned == 1220),
        isTrue,
      );
      await capture('market-picks-detail');
      expect(find.byIcon(Icons.help_outline), findsNothing);
      // A completed session survives time passing, unrelated notifications
      // and returning from another Market section until the user refreshes.
      final readsAfterOpening = archive.keys.length;
      final requestsAfterOpening = fresh.diagnostics.startedRequests;
      double flourGain() => tester
          .widget<OpportunitySilverAmount>(
            find
                .descendant(
                  of: flourPick,
                  matching: find.byType(OpportunitySilverAmount),
                )
                .first,
          )
          .value!
          .toDouble();
      final originalGain = flourGain();
      inventoryApp.updateDocument(
        (state) => state.copyWith(marketTax: MarketTax(valuePack: false)),
      );
      await tester.pump(const Duration(minutes: 3));
      await settle();
      expect(find.byTooltip(RegExp(r'^Refresh picks')), findsOneWidget);
      expect(archive.keys.length, readsAfterOpening);
      expect(flourGain(), lessThan(originalGain));
      expect(fresh.diagnostics.startedRequests, requestsAfterOpening);
      inventoryApp.updateDocument(
        (state) => state.copyWith(marketTax: MarketTax(valuePack: true)),
      );
      await tapVisible(find.widgetWithText(TextButton, 'Craft or sell'));
      await tapVisible(find.widgetWithText(TextButton, 'Market picks'));
      expect(detailPanel, findsOneWidget);
      expect(find.byTooltip(RegExp(r'^Refresh picks')), findsOneWidget);
      expect(archive.keys.length, readsAfterOpening);
      expect(flourGain(), closeTo(originalGain, 0.001));
      final refreshPicks = find.byTooltip(RegExp(r'^Refresh picks'));
      final refreshTooltip = find
          .descendant(
            of: find.byKey(const ValueKey('market-picks-refresh')),
            matching: find.byType(Tooltip),
          )
          .first;
      final priorReceipt = tester.widget<Tooltip>(refreshTooltip).message;
      await tester.tap(refreshPicks);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recalculate picks'));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('market-picks-loading')),
          matching: find.byKey(
            const ValueKey('assets/scenes/market-smoke-rest.webp'),
          ),
        ),
        findsOneWidget,
      );
      await settle();
      expect(flourGain(), closeTo(originalGain, 0.001));
      expect(tester.widget<Tooltip>(refreshTooltip).message, priorReceipt);
      expect(archive.keys.length, readsAfterOpening);
      expect(fresh.diagnostics.startedRequests, requestsAfterOpening);
      final warehouse = Map<String, double>.of(
        inventoryApp.active.state.value.inventory,
      );
      inventoryApp.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Test kitchen',
        quantities: {...warehouse, 'Wheat': 5},
      );
      await settle();
      expect(flourGain(), lessThan(originalGain));
      expect(fresh.diagnostics.startedRequests, requestsAfterOpening);
      inventoryApp.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Test kitchen',
        quantities: warehouse,
      );
      await settle();
      expect(flourGain(), closeTo(originalGain, 0.001));
      final beforeRefresh = tester.getRect(flourPick);
      final warmScan = Stopwatch()..start();
      await tester.tap(find.byTooltip(RegExp(r'^Refresh picks')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.text(
          'Available ${formatMarketReadingTime(sharedFile.publishedAt)}',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Checked '), findsNothing);
      await capture('market-refresh-menu');
      await tester.tap(find.text('Check live market'));
      await tester.pump();
      expect(
        find.byTooltip(RegExp(r'^(Checking picks|Waiting for market)')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('market-picks-busy')), findsOneWidget);
      for (
        var i = 0;
        i < 900 &&
            find
                .byTooltip(RegExp(r'^(Checking picks|Waiting for market)'))
                .evaluate()
                .isNotEmpty;
        i++
      ) {
        expect(tester.getRect(flourPick), beforeRefresh);
        expect(detailPanel, findsOneWidget);
        expect(sellSection, findsOneWidget);
        if (i == 1) {
          await tapVisible(find.widgetWithText(TextButton, 'Browse'));
          await tapVisible(find.widgetWithText(TextButton, 'Market picks'));
          expect(detailPanel, findsOneWidget);
        }
        await tester.pump(const Duration(milliseconds: 80));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
      }
      debugPrint(
        'Market Picks, cached fixture: ${warmScan.elapsedMilliseconds} ms',
      );
      expect(find.byTooltip(RegExp(r'^Refresh picks')), findsOneWidget);
      expect(detailPanel, findsOneWidget);
      final picksScroll = find
          .descendant(
            of: find.byKey(const PageStorageKey('market-picks-grid')),
            matching: find.byType(Scrollable),
          )
          .first;
      final pickPosition = tester.state<ScrollableState>(picksScroll).position;
      pickPosition.jumpTo(0);
      await tester.pump();
      await tapVisible(find.text('Worth crafting'));
      expect(flourPick, findsNothing);
      expect(detailPanel, findsNothing);
      await tapVisible(find.text('Worth crafting'));
      expect(flourPick, findsOneWidget);
      tester.view.physicalSize = const Size(950, 850);
      await settle();
      expect(
        tester.getTopLeft(detailPanel).dy,
        greaterThan(tester.getBottomLeft(flourPick).dy),
      );
      await capture('market-picks-compact');
      expect(
        tester.getTopLeft(detailPanel).dx,
        closeTo(tester.getTopLeft(flourPick).dx, 1),
      );
      expect(
        tester.getSize(detailPanel).width,
        closeTo(tester.getSize(flourPick).width, 1),
      );
      tester.view.physicalSize = const Size(740, 580);
      await settle();
      pickPosition.jumpTo(0);
      await tester.pump();
      await tester.scrollUntilVisible(flourPick, 240, scrollable: picksScroll);
      expect(tester.getSize(flourPick).width, lessThanOrEqualTo(414));
      await tapVisible(find.byTooltip('Close details'));
      expect(detailPanel, findsNothing);
      await tester.scrollUntilVisible(
        find.text('How picks work'),
        350,
        scrollable: picksScroll,
      );
      await tapVisible(find.text('How picks work'));
      expect(find.textContaining('Picks share your inventory'), findsOneWidget);
      await tapVisible(find.text('How picks work'));
      await tester.scrollUntilVisible(
        sellSection,
        -350,
        scrollable: picksScroll,
      );
      await tapVisible(sellSection);
      expect(
        find.byKey(const PageStorageKey('pick-sell-Perfume of Courage')),
        findsNothing,
      );
      await tapVisible(sellSection);
      tester.view.physicalSize = const Size(1572, 988);
      await settle();
      final stockKeys = <SharedMarketKey>[];
      transport.pickBooks.clear();
      final shrimpId = catalog.bundledMarketId('Shrimp')!;
      sharedFile.fixture = DailyMarketSnapshot(
        {
          shrimpId: OpportunityMarketItem(
            itemId: shrimpId,
            stock: 0,
            basePrice: 30000,
            quoteFetchedAt: marketTime,
            bookFetchedAt: marketTime,
            asks: const [],
            bids: const [OpportunityMarketLevel(price: 32500, quantity: 1)],
          ),
        },
        {},
        blob: 'test',
        fromCache: false,
      );
      for (final entry in {
        'King of Jungle Hamburg': 20,
        'Lion Meat': 52000,
        'Teff Bread': 36948,
        'Pickled Vegetables': 32000,
        'Nutmeg': 50000,
        'Wheat': 0,
        'Barley': 42000,
        'Strawberry': 2,
        'Dried Mudskipper': 0,
        'Dried Tuna': 6500,
      }.entries) {
        final id = catalog.bundledMarketId(entry.key)!;
        transport.lunchboxPrices[id] = entry.key == 'King of Jungle Hamburg'
            ? 10000
            : 200;
        transport.ingredientStock[id] = entry.value;
        stockKeys.add(
          SharedMarketKey(
            region: inventoryApp.active.state.value.market.region.toLowerCase(),
            itemId: id,
          ),
        );
      }
      await tester.runAsync(
        () => fresh.fetch(
          bookKeys: stockKeys,
          quoteKeys: stockKeys,
          forceRefresh: true,
        ),
      );
      inventoryApp.active.applyReviewedInventoryScreenshotToLocation(
        locationName: 'Treasure fixture',
        quantities: {
          'Wheat Flour': 12,
          'Apple': 8,
          'Leavening Agent': 20,
          'Lion Meat': 8,
          'Mineral Water': 6000,
          'Hot Pepper': 10,
          'Sugar': 1000,
        },
      );
      await tapVisible(find.widgetWithText(TextButton, 'Treasure crafts'));
      final cookingPane = find.byKey(const ValueKey('skill-scroll-Cooking'));
      final alchemy = find.byKey(const ValueKey('skill-scroll-Alchemy'));
      expect(find.text('Preview layout'), findsNothing);
      for (final label in [
        'Cooking',
        'Alchemy',
        'Use inventory',
        'Use marketplace',
      ]) {
        final target = tester.getSize(find.byTooltip(label));
        expect(target.width, greaterThanOrEqualTo(48));
        expect(target.height, greaterThanOrEqualTo(48));
      }
      expect(cookingPane, findsOneWidget);
      expect(alchemy, findsOneWidget);
      final craftAmounts = find.byWidgetPredicate(
        (w) =>
            w is OpportunitySilverAmount &&
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('treasure-unit-cost-'),
      );
      final costHint = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.tooltip?.startsWith('Cost per craft') == true,
      );
      for (final pane in [cookingPane, alchemy]) {
        final amounts = find.descendant(of: pane, matching: craftAmounts);
        expect(
          find.descendant(of: pane, matching: costHint),
          findsNWidgets(amounts.evaluate().length),
        );
      }
      expect(find.text('Cost / craft'), findsNothing);
      await capture('treasure-tiles');
      final sortControl = find.byKey(const ValueKey('treasure-sort'));
      for (final label in [
        'Cheapest craft',
        'Most preorders',
        'Most in stock',
        'Most craftable',
      ]) {
        await tapVisible(sortControl);
        await tapVisible(find.text(label).last);
        expect(
          find.descendant(of: sortControl, matching: find.text(label)),
          findsWidgets,
        );
        for (final pane in [cookingPane, alchemy]) {
          final tiles = find.descendant(
            of: pane,
            matching: find.byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key as ValueKey<String>).value.startsWith('skill-recipe-'),
            ),
          );
          final metrics = <num?>[];
          for (final element in tiles.evaluate()) {
            final tile = find.byKey(element.widget.key!);
            final tags = find.descendant(
              of: tile,
              matching: find.byType(MarketCountBadges),
            );
            final badges = tags.evaluate().isEmpty
                ? null
                : tester.widget<MarketCountBadges>(tags);
            final amount = find.descendant(of: tile, matching: craftAmounts);
            switch (label) {
              case 'Cheapest craft':
                metrics.add(
                  amount.evaluate().isEmpty
                      ? null
                      : tester.widget<OpportunitySilverAmount>(amount).value,
                );
              case 'Most preorders':
                metrics.add(badges?.preorders);
              case 'Most in stock':
                metrics.add(badges?.stock);
            }
          }
          for (var i = 1; i < metrics.length; i++) {
            final left = metrics[i - 1], right = metrics[i];
            if (right == null) continue;
            expect(
              left,
              isNotNull,
              reason: '$label should place unknown values last',
            );
            expect(
              left!,
              label == 'Cheapest craft'
                  ? lessThanOrEqualTo(right)
                  : greaterThanOrEqualTo(right),
            );
          }
        }
      }
      Finder recipeTitle(String name) => find.descendant(
        of: find.byKey(ValueKey('skill-recipe-$name')),
        matching: find.text(name),
      );
      final hamburg = recipeTitle('King of Jungle Hamburg');
      final lion = find.byKey(const ValueKey('treasure-ingredient-Lion Meat'));
      final ingredients = find.byKey(
        const ValueKey('treasure-ingredients-toggle'),
      );
      await tapVisible(hamburg);
      expect(lion, findsOneWidget);
      await tapVisible(ingredients);
      expect(lion, findsNothing);
      await capture('treasure-folded');
      await tapVisible(ingredients);
      Finder inLion(Finder match) => find.descendant(of: lion, matching: match);
      final marketTag = tester.widget<MarketCountBadges>(
        inLion(find.byType(MarketCountBadges)),
      );
      expect(marketTag.stock, 52000);
      expect(marketTag.preorders, 125);
      expect(
        tester
            .widget<InventoryCountBadge>(
              inLion(find.byType(InventoryCountBadge)),
            )
            .owned,
        8,
      );
      expect(inLion(find.text('Buy 36.940')), findsNothing);
      expect(find.text('For 9.237 crafts'), findsNothing);
      final quantity = tester.widget<Text>(
        inLion(find.textContaining('Lion Meat')),
      );
      final multiplier =
          (quantity.textSpan! as TextSpan).children!.last as TextSpan;
      expect(multiplier.style!.fontWeight, FontWeight.w700);
      final calc = find.byKey(const ValueKey('treasure-calculator'));
      Finder inCalc(Finder match) => find.descendant(of: calc, matching: match);
      final countField = find.byKey(const ValueKey('calculator-crafts'));
      final totalKey = find.byKey(const ValueKey('calculator-total'));
      Future<void> openCalculator(Finder target) async {
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await settle();
        await tester.tap(target, buttons: kSecondaryMouseButton);
        await settle();
        await tapVisible(find.text('Recipe calculator'));
        expect(calc, findsOneWidget);
      }

      final hamburgYield = inventoryApp.assembly.engine.outputPerCraft(
        recipe: cooking.recipes['King of Jungle Hamburg']!.resolveVariant(
          cooking.selectedRecipeVariantId('King of Jungle Hamburg'),
        ),
        state: inventoryApp.assembly.plannerState(cooking.state.value),
      );
      double hamburgProceeds(double gross) =>
          marketNetProceeds(gross, inventoryApp.marketTax.value);
      final tileMargin = find.byKey(
        const ValueKey('treasure-margin-tile-King of Jungle Hamburg'),
      );
      final dialogMargin = find.byKey(const ValueKey('calculator-sale-margin'));
      expect(
        tester.widget<OpportunitySilverAmount>(tileMargin).value,
        closeTo(
          hamburgProceeds(hamburgYield * 10000) -
              1800 -
              hamburgProceeds(4 * 200),
          .001,
        ),
      );
      await openCalculator(hamburg);
      expect(tester.widget<TextField>(countField).controller!.text, isEmpty);
      expect(
        tester.widget<TextField>(countField).decoration!.hintText,
        'Max 9.237',
      );
      await tapVisible(inCalc(find.text('Max')));
      expect(tester.widget<TextField>(countField).controller!.text, '9.237');
      expect(inCalc(find.text('Buy 36.940')), findsOneWidget);
      await tester.enterText(countField, '3');
      await settle();
      expect(inCalc(find.text('Buy 4')), findsOneWidget);
      expect(
        tester.widget<OpportunitySilverAmount>(totalKey).value,
        3 * 1800 + 4 * 200,
      );
      expect(
        tester.widget<OpportunitySilverAmount>(dialogMargin).value,
        closeTo(
          hamburgProceeds(3 * hamburgYield * 10000) -
              (3 * 1800 + 4 * 200) -
              hamburgProceeds(8 * 200),
          .001,
        ),
      );
      await tapVisible(inCalc(find.byTooltip('Use inventory')));
      expect(
        tester.widget<OpportunitySilverAmount>(dialogMargin).value,
        closeTo(hamburgProceeds(3 * hamburgYield * 10000) - 3 * 2600, .001),
      );
      expect(
        tester.widget<OpportunitySilverAmount>(totalKey).value,
        3 * (1800 + 4 * 200),
      );
      await capture('treasure-calculator');
      await tapVisible(inCalc(find.byTooltip('Use inventory')));
      await tapVisible(inCalc(find.byTooltip('Use marketplace')));
      expect(tester.widget<OpportunitySilverAmount>(totalKey).value, isNull);
      expect(
        inCalc(find.text('Inventory is short for this batch.')),
        findsOneWidget,
      );
      await tester.enterText(countField, '0');
      await settle();
      expect(inCalc(find.text('Enter a whole craft count')), findsOneWidget);
      await tester.enterText(countField, '3');
      await tapVisible(inCalc(find.byTooltip('Use marketplace')));
      await tapVisible(inCalc(find.text('Market history')));
      await settle();
      expect(inCalc(find.text('30 days')), findsOneWidget);
      final calcGraphs = tester
          .widgetList<CustomPaint>(inCalc(find.byType(CustomPaint)))
          .map((w) => w.painter)
          .whereType<MarketGraphPainter>();
      expect(calcGraphs.map((p) => p.mode), ['sales']);
      expect((calcGraphs.single.data['sales'] as List).length, 30);
      expect(
        (calcGraphs.single.data['sales'] as List).whereType<num>(),
        isNotEmpty,
      );
      await tapVisible(inCalc(find.text('Price')));
      await settle();
      final bothGraphs = tester
          .widgetList<CustomPaint>(inCalc(find.byType(CustomPaint)))
          .map((w) => w.painter)
          .whereType<MarketGraphPainter>();
      expect(
        bothGraphs.map((p) => p.mode),
        unorderedEquals(['sales', 'price']),
      );
      final periodSelect = find.byKey(
        const ValueKey('treasure-history-period'),
      );
      await tapVisible(inCalc(periodSelect));
      await tapVisible(find.text('90 days').last);
      expect(
        bothGraphs.map((p) => p.mode),
        unorderedEquals(['sales', 'price']),
      );
      final longGraphs = tester
          .widgetList<CustomPaint>(inCalc(find.byType(CustomPaint)))
          .map((w) => w.painter)
          .whereType<MarketGraphPainter>();
      expect(longGraphs.length, 2);
      expect(
        longGraphs.every(
          (p) =>
              (p.data[p.mode] as List).length == (p.mode == 'sales' ? 90 : 91),
        ),
        isTrue,
      );
      await capture('treasure-calculator-history');
      await tapVisible(inCalc(find.byTooltip('Close calculator')));
      expect(calc, findsNothing);
      await capture('treasure-ingredients');
      tester.view.physicalSize = const Size(1050, 900);
      await settle();
      expect(inLion(find.text('Buy 36.940')), findsNothing);
      await tapVisible(find.byTooltip('Use inventory'));
      expect(inLion(find.text('Buy 36.948')), findsNothing);
      expect(find.byType(InventoryCountBadge), findsNothing);
      expect(
        tester
            .widget<MarketCountBadges>(inLion(find.byType(MarketCountBadges)))
            .stock,
        52000,
      );
      await capture('treasure-inventory-off');
      await tapVisible(find.byTooltip('Use inventory'));
      expect(inLion(find.byType(InventoryCountBadge)), findsOneWidget);
      expect(inLion(find.text('Buy 36.940')), findsNothing);
      tester.view.physicalSize = const Size(1572, 988);
      await settle();
      await tapVisible(hamburg);
      await tapVisible(find.byTooltip('Cooking'));
      expect(cookingPane, findsNothing);
      expect(alchemy, findsOneWidget);
      await tapVisible(find.byTooltip('Cooking'));
      await tapVisible(find.byTooltip('Alchemy'));
      expect(alchemy, findsNothing);
      expect(cookingPane, findsOneWidget);
      final recipeSearch = find.descendant(
        of: find.byKey(const ValueKey('treasure-search')),
        matching: find.byType(TextField),
      );
      Future<void> searchTreasure(String query) async {
        await tester.enterText(recipeSearch, query);
        await settle();
      }

      Finder filterOption(String name) => find.byWidgetPredicate(
        (w) => w is CheckboxMenuButton && w.key == ValueKey('treasure-$name'),
      );
      final availableOnly = filterOption('available');
      final filters = find.byKey(const ValueKey('treasure-filters'));
      Future<void> closeFilters() async {
        await tester.tapAt(tester.getTopLeft(filters) - const Offset(4, 4));
        await settle();
        expect(availableOnly, findsNothing);
      }

      Future<void> toggleFilter(Finder filter) async {
        await tapVisible(filters);
        await tapVisible(filter);
        await closeFilters();
      }

      await tapVisible(filters);
      await capture('treasure-filters');
      await closeFilters();
      expect(
        tester.getRect(filters).left,
        greaterThan(tester.getRect(sortControl).right),
      );
      Finder shortageOn(Finder parent) => find.descendant(
        of: parent,
        matching: find.byIcon(Icons.remove_circle_outline),
      );
      await searchTreasure('Steamed Prawn');
      final prawnKey = find.byKey(
        const ValueKey('treasure-unit-cost-Steamed Prawn'),
      );
      final prawnEstimate = tester.widget<OpportunitySilverAmount>(prawnKey);
      expect(prawnEstimate.estimated, isTrue);
      expect(prawnEstimate.value, greaterThanOrEqualTo(4 * 32500));
      final prawnTile = find.byKey(
        const ValueKey('skill-recipe-Steamed Prawn'),
      );
      expect(shortageOn(prawnTile), findsOneWidget);
      await tapVisible(recipeTitle('Steamed Prawn'));
      expect(
        shortageOn(find.byKey(const ValueKey('treasure-ingredient-Shrimp'))),
        findsOneWidget,
      );
      await capture('treasure-shortage-artwork');
      await tapVisible(recipeTitle('Steamed Prawn'));
      await searchTreasure('King of Jungle Hamburg');
      final lionId = catalog.bundledMarketId('Lion Meat')!;
      Future<void> setLionStock(int count) async {
        marketTime = marketTime.add(const Duration(minutes: 1));
        transport.ingredientStock[lionId] = count;
        final keys = {SharedMarketKey(region: region, itemId: lionId)};
        await tester.runAsync(
          () =>
              fresh.fetch(quoteKeys: keys, bookKeys: keys, forceRefresh: true),
        );
        await settle();
      }

      await setLionStock(0);
      final hamburgCost = find.byKey(
        const ValueKey('treasure-unit-cost-King of Jungle Hamburg'),
      );
      // Three other ingredients total 1,800 silver; four meat are required.
      await tapVisible(find.byTooltip('Use inventory'));
      Future<void> lionBook(String levels, int stock) async {
        transport.pickBooks[lionId] = levels;
        await setLionStock(stock);
      }

      await lionBook('150-0-6|450-0-1|900-0-0', 0);
      var cost = tester.widget<OpportunitySilverAmount>(hamburgCost);
      expect(cost.value, 1800 + 4 * 450);
      expect(cost.estimated, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('skill-recipe-King of Jungle Hamburg')),
          matching: find.text('Preorder'),
        ),
        findsNothing,
      );
      final hamburgTile = find.byKey(
        const ValueKey('skill-recipe-King of Jungle Hamburg'),
      );
      expect(shortageOn(hamburgTile), findsOneWidget);
      await toggleFilter(availableOnly);
      expect(hamburg, findsNothing);
      await toggleFilter(availableOnly);
      await lionBook('250-1-0|350-1-0|450-0-1', 2);
      cost = tester.widget<OpportunitySilverAmount>(hamburgCost);
      expect(cost.value, 1800 + 250 + 350 + 2 * 450);
      expect(cost.estimated, isTrue);
      await openCalculator(hamburg);
      await tester.enterText(countField, '2');
      await settle();
      final lionCost = find.byKey(const ValueKey('calculator-cost-Lion Meat'));
      expect(
        tester.widget<OpportunitySilverAmount>(lionCost).value,
        250 + 350 + 6 * 450,
      );
      expect(
        tester.widget<OpportunitySilverAmount>(totalKey).value,
        2 * 1800 + 250 + 350 + 6 * 450,
      );
      expect(
        inCalc(find.widgetWithText(BuyCountBadge, 'Buy 2')),
        findsOneWidget,
      );
      expect(
        inCalc(find.widgetWithText(PreorderCountBadge, 'Preorder 6')),
        findsOneWidget,
      );
      await tapVisible(inCalc(find.byTooltip('Close calculator')));
      await lionBook('250000-4-0', 4);
      final profitOnly = filterOption('profit');
      expect(
        tester.widget<OpportunitySilverAmount>(tileMargin).value,
        closeTo(hamburgProceeds(hamburgYield * 10000) - 1001800, .001),
      );
      expect(
        find.descendant(of: hamburgTile, matching: find.text('Est. loss')),
        findsOneWidget,
      );
      await toggleFilter(profitOnly);
      expect(hamburg, findsNothing);
      await toggleFilter(profitOnly);
      expect(hamburg, findsOneWidget);
      await lionBook('900-0-0', 0);
      expect(hamburgCost, findsNothing);
      await openCalculator(hamburg);
      expect(tester.widget<OpportunitySilverAmount>(totalKey).value, isNull);
      expect(
        tester.widget<OpportunitySilverAmount>(dialogMargin).value,
        isNull,
      );
      await tapVisible(inCalc(find.byTooltip('Close calculator')));
      expect(shortageOn(hamburgTile), findsOneWidget);
      transport.pickBooks.remove(lionId);
      await tapVisible(find.byTooltip('Use inventory'));
      expect(shortageOn(hamburgTile), findsNothing);
      await toggleFilter(availableOnly);
      expect(
        hamburg,
        findsOneWidget,
      ); // Owned meat, other ingredients on the market.
      await tapVisible(find.byTooltip('Use inventory'));
      expect(hamburg, findsNothing);
      await tapVisible(find.byTooltip('Use marketplace'));
      expect(hamburg, findsOneWidget);
      await tapVisible(filters);
      expect(
        tester.widget<CheckboxMenuButton>(availableOnly).onChanged,
        isNull,
      );
      await closeFilters();
      expect(shortageOn(hamburgTile), findsNothing);
      await tapVisible(find.byTooltip('Use inventory'));
      expect(hamburg, findsNothing);
      await tapVisible(filters);
      expect(tester.widget<CheckboxMenuButton>(availableOnly).value, isTrue);
      await closeFilters();
      await tapVisible(find.byTooltip('Use marketplace'));
      expect(hamburg, findsOneWidget);
      await toggleFilter(availableOnly);
      await setLionStock(52000);
      await searchTreasure('Beer');
      final beer = find.byKey(const ValueKey('skill-recipe-Beer'));
      Finder unitCost(String name) =>
          find.byKey(ValueKey('treasure-unit-cost-$name'));
      num? costOf(Finder label) =>
          tester.widget<OpportunitySilverAmount>(label).value;
      final beerPrice = unitCost('Beer');
      expect(find.descendant(of: beer, matching: beerPrice), findsOneWidget);
      final priceRow = find
          .ancestor(of: beerPrice, matching: find.byType(Wrap))
          .first;
      expect(
        find.descendant(of: priceRow, matching: find.byType(MarketCountBadges)),
        findsOneWidget,
      );
      expect(costOf(beerPrice), 1000);
      await tapVisible(beerPrice);
      expect(
        find.descendant(of: beerPrice, matching: find.text('1.000')),
        findsOneWidget,
      );
      expect(find.text('Ingredients'), findsNothing);
      await tapVisible(recipeTitle('Beer'));
      final recipeRail = find.byKey(const ValueKey('treasure-detail-rail'));
      expect(tester.getSize(recipeRail).width, lessThanOrEqualTo(490));
      expect(
        find.byKey(const ValueKey('treasure-ingredient-Barley')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('treasure-ingredient-Wheat')),
        findsNothing,
      );
      final batchCost = find.byKey(const ValueKey('treasure-cost-batch'));
      expect(
        find.descendant(of: recipeRail, matching: costHint),
        findsOneWidget,
      );
      expect(find.text('For 8.400 crafts'), findsNothing);
      expect(costOf(beerPrice), 1000);
      await tapVisible(find.byTooltip('Use inventory'));
      expect(find.text('For 8.400 crafts'), findsNothing);
      // Five Barley at 200, plus water (6 × 30), leaven (2 × 20) and sugar (1 × 20).
      expect(costOf(beerPrice), 1240);
      expect(batchCost, findsNothing);
      for (final name in ['Mineral Water', 'Leavening Agent', 'Sugar']) {
        final row = find.byKey(ValueKey('treasure-ingredient-$name'));
        expect(
          find.descendant(of: row, matching: find.byType(NpcSourceMarker)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.textContaining(RegExp(r'^(Need|Missing|Buy) ')),
          ),
          findsNothing,
        );
      }
      await capture('treasure-vendor-beer');
      await tapVisible(find.byTooltip('Use inventory'));
      await tapVisible(find.byTooltip('Clear search'));
      expect(tester.widget<TextField>(recipeSearch).controller!.text, isEmpty);
      expect(recipeRail, findsOneWidget);
      await capture('treasure-beer');
      await tapVisible(find.text('Market history'));
      final picker = find.descendant(
        of: recipeRail,
        matching: find.byType(DropdownButton<String>),
      );
      await tapVisible(picker);
      await tapVisible(find.text('Barley').last);
      for (final mode in ['price', 'stock', 'sales']) {
        final toggle = find.byKey(ValueKey('treasure-graph-$mode'));
        if (tester.widget<Semantics>(toggle).properties.toggled != true) {
          await tapVisible(toggle);
        }
        expect(tester.widget<Semantics>(toggle).properties.toggled, isTrue);
      }
      Iterable<MarketGraphPainter> graphs() => tester
          .widgetList<CustomPaint>(
            find.descendant(of: recipeRail, matching: find.byType(CustomPaint)),
          )
          .map((w) => w.painter)
          .whereType<MarketGraphPainter>();
      expect(graphs().map((g) => g.mode), ['price', 'stock', 'sales']);
      await tapVisible(ingredients);
      expect(
        find.byKey(const ValueKey('treasure-ingredient-Barley')),
        findsNothing,
      );
      expect(graphs().length, 3);
      for (final days in [90, 30, 7]) {
        final selector = find.descendant(
          of: recipeRail,
          matching: periodSelect,
        );
        if (tester.widget<AppSelect<int>>(selector).value != days) {
          await tapVisible(selector);
          await tapVisible(find.text('$days days').last);
        }
        expect(tester.widget<DropdownButton<String>>(picker).value, 'Barley');
        expect(graphs().length, 3);
        expect(
          graphs().every(
            (p) =>
                (p.data[p.mode] as List).length ==
                days + (p.mode == 'sales' ? 0 : 1),
          ),
          isTrue,
        );
      }
      await tester.ensureVisible(periodSelect);
      await settle();
      await capture('treasure-history-period');
      for (final g in graphs()) {
        expect(
          (g.data[g.mode] as List).whereType<num>().length,
          greaterThanOrEqualTo(7),
          reason: g.mode,
        );
      }
      expect(
        archive.keys.any((k) => k.itemId == catalog.bundledMarketId('Barley')),
        isTrue,
      );
      await tapVisible(find.byKey(const ValueKey('treasure-graph-stock')));
      expect(graphs().map((g) => g.mode), ['price', 'sales']);
      expect(
        tester
            .widget<Semantics>(
              find.byKey(const ValueKey('treasure-graph-stock')),
            )
            .properties
            .toggled,
        isFalse,
      );
      await searchTreasure('Fruit Juice');
      final juice = find.byKey(const ValueKey('skill-recipe-Fruit Juice'));
      expect(
        find.descendant(of: juice, matching: find.text('∞')),
        findsOneWidget,
      );
      await tapVisible(recipeTitle('Fruit Juice'));
      expect(find.text('For 1 craft'), findsNothing);
      expect(costOf(unitCost('Fruit Juice')), isNotNull);
      expect(batchCost, findsNothing);
      await tapVisible(find.byTooltip('Use inventory'));
      // Buy the two cheaper listed strawberries, then two more from the vendor.
      expect(
        costOf(unitCost('Fruit Juice')),
        2 * 200 + 2 * 700 + 3 * 20 + 5 * 30 + 20,
      );
      await tapVisible(find.byTooltip('Use inventory'));
      await tapVisible(find.byTooltip('Use marketplace'));
      expect(
        find.descendant(of: juice, matching: find.text('∞')),
        findsNothing,
      );
      expect(unitCost('Fruit Juice'), findsNothing);
      expect(shortageOn(juice), findsOneWidget);
      await tapVisible(find.byTooltip('Use marketplace'));
      await searchTreasure('good feed');
      await tapVisible(recipeTitle('Good Feed'));
      expect(
        find.byKey(const ValueKey('treasure-ingredient-Dried Tuna')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('treasure-ingredient-Dried Mudskipper')),
        findsNothing,
      );
      await searchTreasure('absent recipe');
      expect(find.text('No matching recipes'), findsOneWidget);
      expect(recipeRail, findsNothing);
      await searchTreasure('');
      await tapVisible(find.byTooltip('Alchemy'));
      await tapVisible(find.byTooltip('Use marketplace'));
      final liquor = find.byKey(
        const ValueKey('skill-recipe-Essence of Liquor'),
      );
      expect(
        find.descendant(of: liquor, matching: find.text('8')),
        findsOneWidget,
      );
      await tapVisible(recipeTitle('Essence of Liquor'));
      expect(costOf(unitCost('Essence of Liquor')), 0);
      expect(find.text('Cooking Utensil'), findsOneWidget);
      expect(find.text('For 8 crafts'), findsNothing);
      await tapVisible(find.byTooltip('Use inventory'));
      expect(find.byType(InventoryCountBadge), findsNothing);
      expect(costHint, findsNothing);
      expect(
        find.descendant(of: liquor, matching: find.text('Crafts')),
        findsNothing,
      );
      await tapVisible(find.text('Bowl recipe'));
      expect(find.text('Simple Cooking'), findsOneWidget);
      expect(find.text('Crystal of Flavor'), findsOneWidget);
      await tapVisible(find.text('Organic Feed'));
      final popup = find.byType(Dialog);
      expect(popup, findsOneWidget);
      expect(find.text('×5.000'), findsOneWidget);
      expect(find.text('Quest rewards'), findsOneWidget);
      expect(find.text('Obi Bellen’s Feed Bowl'), findsOneWidget);
      expect(find.text('Breath of Eternity'), findsOneWidget);
      expect(find.text('Chance from eligible Alchemy recipes'), findsOneWidget);
      expect(find.text('Chance from eligible Cooking recipes'), findsOneWidget);
      await capture('treasure-guide');
      tester.view.physicalSize = const Size(740, 580);
      await settle();
      await tester.ensureVisible(find.text('Combine both rewards'));
      await settle();
      expect(tester.takeException(), isNull);
      await capture('treasure-guide-compact');
      await tapVisible(find.byTooltip('Close bowl recipe'));
      expect(popup, findsNothing);
      tester.view.physicalSize = const Size(1572, 988);
      await settle();
      expect(find.byKey(const ValueKey('treasure-search')), findsOneWidget);
      await tapVisible(find.byTooltip('Use marketplace'));
      await searchTreasure('Beer');
      // Beer has confirmed bids. Other grades of grain have unknown supply.
      final beerId = catalog.bundledMarketId('Beer')!;
      final grainId = catalog.bundledMarketId('Wheat')!;
      sharedFile.fixture = DailyMarketSnapshot(
        {
          beerId: OpportunityMarketItem(
            itemId: beerId,
            stock: 0,
            basePrice: 2000,
            quoteFetchedAt: marketTime,
            bookFetchedAt: marketTime,
            asks: const [],
            bids: const [OpportunityMarketLevel(price: 2000, quantity: 3)],
          ),
          grainId: OpportunityMarketItem(
            itemId: grainId,
            basePrice: 200,
            stock: 0,
            quoteFetchedAt: marketTime,
          ),
        },
        {},
        blob: 'unchecked-substitutes',
        fromCache: false,
      );
      await tapVisible(find.byTooltip(RegExp(r'^Refresh market prices')));
      await tapVisible(find.text('Refresh from GitHub'));
      expect(find.descendant(of: beer, matching: find.text('—')), findsWidgets);
      expect(shortageOn(beer), findsNothing);
      await tapVisible(recipeTitle('Beer'));
      final grainRow = find.byKey(const ValueKey('treasure-ingredient-Wheat'));
      expect(grainRow, findsOneWidget);
      expect(shortageOn(grainRow), findsNothing);
      expect(
        find.descendant(of: grainRow, matching: find.byType(MissingCountBadge)),
        findsNothing,
      );
      final ordersOnly = filterOption('orders');
      await toggleFilter(ordersOnly);
      expect(beer, findsOneWidget);
      await toggleFilter(availableOnly);
      expect(beer, findsNothing);
      await toggleFilter(availableOnly);
      expect(beer, findsOneWidget);
      await searchTreasure('Honey Wine');
      expect(recipeTitle('Honey Wine'), findsNothing);
      await toggleFilter(ordersOnly);
      expect(recipeTitle('Honey Wine'), findsOneWidget);
      await tapVisible(find.widgetWithText(TextButton, 'Craft or sell'));
      expect(find.text('How picks work'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await fresh.close();
      var done = false;
      final finish = market
          .close()
          .then((_) => inventoryHarness.dispose())
          .then((_) => harness.dispose())
          .whenComplete(() => done = true);
      for (var i = 0; i < 400 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(done, isTrue);
      await finish;
    },
  );
}

/// First Browse visit: one food quote, other items unavailable, no prior days.
final class _BrowseTransport implements OpportunityMarketTransport {
  _BrowseTransport(this.foodId);
  final String foodId;
  String? wheatId;
  bool missingDaily = false;
  final lunchboxPrices = <String, int>{};
  final ingredientStock = <String, int>{};
  final historyReads = <String, int>{};
  final pickBooks = <String, String>{};
  Completer<void>? holdOneBook;
  bool bookHeld = false;
  @override
  Future<OpportunityHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    Future<void>? abortTrigger,
  }) async {
    final query = jsonDecode(body) as Map;
    if (uri.path.endsWith('GetBiddingInfoList') &&
        holdOneBook != null &&
        !bookHeld &&
        !pickBooks.containsKey(query['mainKey'].toString())) {
      bookHeld = true;
      await holdOneBook!.future;
    }
    final ids = (query['searchResult'] as String?)?.split(',');
    final history = uri.path.endsWith('GetMarketPriceInfo');
    if (history) {
      expect(query['subKey'], 0);
      historyReads.update(
        query['mainKey'].toString(),
        (v) => v + 1,
        ifAbsent: () => 1,
      );
    }
    final value = history
        ? List.generate(90, (i) => missingDaily ? 0 : 1000 + i).join('-')
        : uri.path.endsWith('GetBiddingInfoList')
        ? pickBooks[query['mainKey'].toString()] ??
              (ingredientStock.containsKey(query['mainKey'].toString())
                  ? '200-${ingredientStock[query['mainKey'].toString()]}-125'
                  : query['mainKey'].toString() == '9009'
                  ? ''
                  : '${lunchboxPrices[query['mainKey'].toString()] ?? 100}-1-0')
        : [
            for (final id in ids ?? const <String>[])
              if (lunchboxPrices.containsKey(id))
                '$id-${ingredientStock[id] ?? 35}-${lunchboxPrices[id]}-2000',
            if (ids?.contains(foodId) == true) '$foodId-50-100-12345',
            if (wheatId != null &&
                !ingredientStock.containsKey(wheatId) &&
                ids?.contains(wheatId) == true)
              '$wheatId-200-11-2000',
          ].join('|');
    return OpportunityHttpResponse(
      statusCode: 200,
      bytes: Uint8List.fromList(
        utf8.encode(jsonEncode({'resultCode': 0, 'resultMsg': value})),
      ),
    );
  }

  @override
  void close() {}
}

class _PublishedPriceFixture extends DailyMarketFeed {
  final publishedAt = DateTime.utc(2026, 11, 30, 16, 19, 32);
  DailyMarketSnapshot? fixture;
  @override
  Future<DailyMarketSnapshot?> read(
    String region,
    DateTime now, {
    bool force = false,
  }) async => fixture;
  @override
  Future<MarketSnapshotTime?> snapshotTime(
    String region, {
    DailyMarketSnapshot? inUse,
  }) async => (at: publishedAt, status: MarketFileStatus.available);
}

class _FixtureArchive extends MarketActivityArchive {
  final keys = <SharedMarketKey>[];
  final dailySales = <String, int>{};
  @override
  Future<Map<SharedMarketKey, List<MarketActivitySample>>> fetch(
    Set<SharedMarketKey> batch,
    MarketCancellationToken token, {
    MarketActivityConnection? connection,
  }) async {
    keys.addAll(batch);
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    return {
      for (final key in batch)
        key: [
          for (var i = 90; i >= 0; i--)
            (
              at: today.subtract(Duration(days: i)),
              stock: i % 9,
              price: 1401 - i,
              total: 100 + (100 - i) * (dailySales[key.itemId] ?? 3),
            ),
        ],
    };
  }
}
