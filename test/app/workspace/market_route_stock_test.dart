import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunity_silver_amount.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart'
    show studioTrial;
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
  final capture = Platform.environment['BSL_COMPARE_CAPTURE'];
  if (Platform.isWindows) setUpAll(loadNativePreviewFonts);
  testWidgets(
    'JIN estimates retain buy limits and treat 371 orders as demand, never supply',
    (t) async {
      const target = "JIN Dawn Crystal - Black Spirit's Rage";
      const essence = "Essence of Dawn - Black Spirit's Rage";
      final theme = WaterThemes.koiRain;
      configureApplicationTestSurface(t, const Size(1570, 980));
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      final catalog = CatalogRepository.cached(h.bundle.catalog);
      app.updateDocument(
        (d) => d.copyWith(
          marketTax: d.marketTax.copyWith(
            valuePack: false,
            merchantRing: false,
            familyFameBonus: 0,
          ),
        ),
        immediate: true,
      );
      final market = (await t.runAsync(() async {
        final day = DateTime.utc(2026, 12, 20, 18);
        final cache = OpportunityMarketCacheStore(
          directory: h.temporaryDirectory,
        );
        final quotes = <String, OpportunityMarketItem>{};
        // Synthetic prices isolate stock checks from real market fluctuations.
        for (final (name, price, stock) in const [
          (target, 10000000000, 3),
          (essence, 2000000, 128),
          ('Magical Shard', 2300000, 310),
          ('Sealed Black Magic Crystal', 1700000, 330),
        ]) {
          final id = catalog.bundledMarketId(name)!;
          quotes[id] = OpportunityMarketItem(
            itemId: id,
            basePrice: price,
            stock: stock,
            quoteFetchedAt: day,
            bookFetchedAt: day,
            asks: [OpportunityMarketLevel(price: price, quantity: stock)],
            bids: [
              OpportunityMarketLevel(
                price: price - 100,
                quantity: name == essence ? 371 : 2,
              ),
            ],
          );
        }
        await cache.save({'eu': quotes, 'na': quotes});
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
      final boundary = GlobalKey();
      Finder key(String id) => find.byKey(ValueKey(id));
      Future<void> settle() async {
        for (var i = 0; i < 9; i++) {
          await t.pump(const Duration(milliseconds: 90));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(t.takeException(), isNull);
      }

      Future<void> tap(Finder item) async {
        await t.ensureVisible(item);
        await settle();
        await t.tap(item);
        await settle();
      }

      Future<void> snap(String name) async {
        if (capture == null) return;
        final layer = t.renderObject<RenderRepaintBoundary>(
          find.byKey(boundary),
        );
        await t.runAsync(() async {
          final image = await layer.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$capture/jin-$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      void checkRoute(bool scratch) {
        final stop = key('route-total-$target-$scratch');
        expect(
          t.widget<OpportunitySilverAmount>(stop).value,
          scratch ? 5290000000 : 5110000000,
        );
        expect(key('max-buy-$target/$essence'), findsOneWidget);
        final gap = key('route-supply-$essence');
        expect(gap, studioTrial ? findsOneWidget : findsNothing);
        expect(
          find.text('Best stop'),
          studioTrial ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Not enough stock'),
          studioTrial ? findsNWidgets(2) : findsNothing,
        );
        if (studioTrial) {
          expect(
            find.descendant(of: gap, matching: find.text('Missing 222')),
            findsOneWidget,
          );
          final badge = t.widget<MarketCountBadges>(
            find.descendant(of: gap, matching: find.byType(MarketCountBadges)),
          );
          expect(badge.stock, 128);
        }
      }

      try {
        await t.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.materialTheme(),
              builder: (_, child) =>
                  RepaintBoundary(key: boundary, child: child!),
              home: Scaffold(
                body: MarketWorkspace(
                  app: app,
                  catalog: catalog,
                  market: market,
                  active: true,
                  destination: MarketDestination('browse', item: target),
                ),
              ),
            ),
          ),
        );
        await settle();
        await settle();
        checkRoute(true);
        await snap('scratch');
        await tap(find.text('Final step'));
        checkRoute(false);
        await snap('final');
        t.view.physicalSize = const Size(1200, 780);
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await settle();
        await t.ensureVisible(find.text('Profit at finish'));
        await settle();
        checkRoute(false);
        await snap('large-text');
        expect(app.active.commitInventory(essence, '222'), isTrue);
        await settle();
        final feed = find
            .descendant(
              of: key('calm-market-scroll'),
              matching: find.byType(Scrollable),
            )
            .first;
        t.state<ScrollableState>(feed).position.jumpTo(0);
        await settle();
        await tap(key('market-use-inventory'));
        expect(key('route-total-$target-false'), findsOneWidget);
        expect(key('route-supply-$essence'), findsNothing);
        expect(find.text('Not enough stock'), findsNothing);
        expect(find.text('Best stop'), findsOneWidget);
        expect(key('max-buy-$target/$essence'), findsOneWidget);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
  );
}
