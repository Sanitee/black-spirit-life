import 'dart:async';

import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/formatting/compact_silver.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

class _DeliveryFeed extends DailyMarketFeed {
  final replies = <String, Future<DailyMarketSnapshot?>>{};
  final forced = <String>[];

  @override
  Future<DailyMarketSnapshot?> read(
    String region,
    DateTime now, {
    bool force = false,
  }) {
    if (force) forced.add(region);
    return replies[region] ?? Future.value();
  }
}

void main() {
  if (!const bool.fromEnvironment('BSL_LOCAL_BETA')) return;
  setUpAll(loadNativePreviewFonts);
  testWidgets(
    'Imperial retains partial stacks and regional prices with inventory fallback',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final harness = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = harness.bundle.controller;
      app.active.setMarketRegion('eu');
      app.setResourceMapNodeNetworkPreferences(
        app.resourceMapNodeNetworkPreferences.value.copyWith(
          contributionPointBudget: 550,
        ),
      );
      app.updateDocument(
        (d) => d.copyWith(
          cooking: d.cooking.copyWith(cookingMastery: 1894),
          alchemy: d.alchemy.copyWith(alchemyMastery: 1914),
        ),
        immediate: true,
      );
      app.active.setInventoryStorageQuantity(
        locationId: 'unassigned',
        itemName: 'Resurrection Elixir',
        text: '4950',
      );
      final now = DateTime.utc(2026, 12, 29, 19, 1);
      final repo = SharedMarketRepository(utcNow: () => now);
      final feed = _DeliveryFeed();
      addTearDown(() async {
        await t.pumpWidget(const SizedBox.shrink());
        feed.close();
        await t.runAsync(() async {
          await repo.close();
          await harness.dispose();
        });
      });
      final catalog = CatalogRepository.cached(harness.bundle.catalog);
      final meat = catalog.bundledMarketId('Grilled Bird Meat')!;
      final elixir = catalog.bundledMarketId('Resurrection Elixir')!;
      DailyMarketSnapshot quote({Duration? elixirAge, int priceIncrease = 0}) {
        return DailyMarketSnapshot(
          {
            meat: OpportunityMarketItem(
              itemId: meat,
              bookFetchedAt: now,
              bids: [],
              // EU levels in source order shuffled to exercise the reader.
              asks: [
                for (final (price, quantity) in [
                  (3450, 19278),
                  (3400, 3093),
                  (3390, 4690),
                  (3440, 10000),
                ])
                  OpportunityMarketLevel(
                    price: price + priceIncrease,
                    quantity: quantity,
                  ),
              ],
            ),
            if (elixirAge != null)
              elixir: OpportunityMarketItem(
                itemId: elixir,
                bookFetchedAt: now.subtract(elixirAge),
                asks: [],
                bids: [],
              ),
          },
          {},
          blob: 'book-$elixirAge',
          fromCache: true,
        );
      }

      Finder keyed(String key) => find.byKey(ValueKey(key));
      Future<void> waitFor(Finder f) async {
        for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 40));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        expect(t.takeException(), isNull);
        expect(f, findsWidgets);
      }

      Future<void> tap(Finder f) async {
        await t.ensureVisible(f.first);
        await t.tap(f.first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 450));
      }

      feed.replies['eu'] = Future.value(quote());
      Future<void> render(bool active) => t.pumpWidget(
        ThemeSpecScope(
          spec: theme,
          child: MaterialApp(
            theme: theme.materialTheme(),
            home: Scaffold(
              body: MarketWorkspace(
                app: app,
                catalog: catalog,
                market: repo,
                dailyFeed: feed,
                active: active,
              ),
            ),
          ),
        ),
      );
      await render(true);
      await waitFor(keyed('page-imperial'));
      await tap(keyed('page-imperial'));
      await waitFor(keyed('compare-$meat'));
      expect(find.textContaining('Saved EU prices'), findsOneWidget);
      // At 275 boxes the same listing curve loses 335,630. The best
      // profitable quantity is 86 boxes of 90 meals, including packing.
      expect(
        find.descendant(
          of: keyed('compare-$meat'),
          matching: find.text(formatCompactSilver(164804)),
        ),
        findsOneWidget,
      );
      expect(find.text('86 seals'), findsOneWidget);
      await tap(keyed('compare-$meat'));
      await tap(find.text('Use this dish'));
      await waitFor(keyed('plan-$meat'));
      expect(find.text('Your pick'), findsOneWidget);
      expect(find.textContaining('7.740'), findsWidgets);
      await render(false);
      await render(true);
      await waitFor(keyed('plan-$meat'));
      expect(find.text('Your pick'), findsOneWidget);
      feed.replies['eu'] = Future.value(quote(priceIncrease: 100));
      await tap(find.byTooltip('Refresh prices'));
      await waitFor(keyed('compare-$meat'));
      expect(find.text('Your pick'), findsNothing);
      expect(keyed('plan-$meat'), findsNothing);
      await tap(find.text('Alchemy'));
      await tap(find.text('In inventory'));
      // Owned dishes remain eligible even without a current item quote.
      await waitFor(keyed('plan-$elixir'));
      expect(find.text('Prices unavailable'), findsNothing);
      expect(find.text('275 seals'), findsOneWidget);
      await tap(keyed('compare-$elixir'));
      expect(find.text('Prices unavailable'), findsOneWidget);
      expect(find.text('No pre-orders'), findsNothing);
      await tap(find.text('All options'));
      feed.replies['eu'] = Future.value(
        quote(elixirAge: dailySnapshotAge + const Duration(seconds: 1)),
      );
      await tap(find.byTooltip('Refresh prices'));
      await waitFor(keyed('plan-$elixir'));
      expect(find.text('Prices unavailable'), findsNothing);
      expect(feed.forced.last, 'eu');
      await tap(keyed('compare-$elixir'));
      expect(find.text('Prices unavailable'), findsOneWidget);
      expect(find.text('No pre-orders'), findsNothing);
      await tap(find.text('All options'));
      final pending = Completer<DailyMarketSnapshot?>();
      feed.replies['eu'] = pending.future;
      await tap(find.byTooltip('Refresh prices'));
      await waitFor(find.text('Reading EU prices…'));
      feed.replies['na'] = Future.value(quote(elixirAge: Duration.zero));
      app.active.setMarketRegion('na');
      await waitFor(keyed('compare-$elixir'));
      pending.complete(null);
      await t.pump();
      expect(find.textContaining('Saved NA prices'), findsOneWidget);
      expect(find.text('Prices unavailable'), findsNothing);
      expect(find.text('275 seals'), findsOneWidget);
      await tap(keyed('compare-$elixir'));
      expect(find.text('No pre-orders'), findsOneWidget);
      expect(find.text('Prices unavailable'), findsNothing);
      feed.replies['eu'] = Future.value(null);
      app.active.setMarketRegion('eu');
      await waitFor(find.text('EU prices unavailable'));
      expect(find.text('Resurrection Elixir'), findsNothing);
    },
  );
}
