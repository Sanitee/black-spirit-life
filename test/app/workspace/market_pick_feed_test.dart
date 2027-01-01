import 'dart:async';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

class _Feed extends DailyMarketFeed {
  final reads = <String>[];
  final replies = <String, Future<DailyMarketSnapshot?>>{};
  @override
  Future<DailyMarketSnapshot?> read(
    String region,
    DateTime now, {
    bool force = false,
  }) {
    reads.add(region);
    return replies[region] ?? Future.value();
  }
}

void main() {
  setUpAll(loadNativePreviewFonts);
  testWidgets(
    'Picks keeps one regional book, ignores stale replies and preserves search',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final harness = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = harness.bundle.controller;
      app.active.setMarketRegion('eu');
      final catalog = CatalogRepository.cached(harness.bundle.catalog);
      final now = DateTime.utc(2026, 12, 28, 12);
      final repo = SharedMarketRepository(utcNow: () => now);
      final feed = _Feed();
      addTearDown(() async {
        await t.pumpWidget(const SizedBox.shrink());
        feed.close();
        await t.runAsync(() async {
          await repo.close();
          await harness.dispose();
        });
      });
      DailyMarketSnapshot quote(int count, {bool includeInput = true}) {
        final output = catalog.bundledMarketId('Ash Plank')!;
        final input = catalog.bundledMarketId('Ash Timber')!;
        final at = now.subtract(const Duration(minutes: 5));
        return DailyMarketSnapshot(
          {
            output: OpportunityMarketItem(
              itemId: output,
              asks: [],
              bids: [OpportunityMarketLevel(price: 990000, quantity: count)],
              bookFetchedAt: at,
            ),
            if (includeInput)
              input: OpportunityMarketItem(
                itemId: input,
                asks: [
                  OpportunityMarketLevel(price: 999999, quantity: 800),
                  OpportunityMarketLevel(price: 120, quantity: 10000),
                ],
                bids: [],
                bookFetchedAt: at,
              ),
          },
          {},
          blob: '$count',
          fromCache: false,
        );
      }

      Future<void> settle() async {
        for (var i = 0; i < 14; i++) {
          await t.pump(const Duration(milliseconds: 60));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(t.takeException(), isNull);
      }

      Future<void> render(bool active) async {
        await t.pumpWidget(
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
        await settle();
      }

      final initial = Completer<DailyMarketSnapshot?>();
      feed.replies['eu'] = initial.future;
      feed.replies['na'] = Future.value(quote(62));
      await render(true);
      expect(find.text('Reading EU prices…'), findsOneWidget);
      app.active.setMarketRegion('na');
      await settle();
      initial.complete(quote(150));
      await settle();
      final badges = find.byKey(const ValueKey('pick-book-Ash Plank'));
      expect(find.textContaining('GitHub NA prices'), findsOneWidget);
      expect(t.widget<MarketCountBadges>(badges.first).preorders, 62);
      final search = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Find a recipe',
      );
      await t.enterText(search, 'Ash Plank');
      await render(false);
      feed.replies['na'] = Future.value(quote(77));
      await render(true);
      expect(t.widget<TextField>(search).controller!.text, 'Ash Plank');
      expect(t.widget<MarketCountBadges>(badges.first).preorders, 77);
      feed.replies['eu'] = Future.value(quote(85, includeInput: false));
      app.active.setMarketRegion('eu');
      await settle();
      expect(find.textContaining('GitHub EU prices'), findsOneWidget);
      expect(badges, findsNothing);
      feed.replies.clear();
      app.active.setMarketRegion('na');
      await settle();
      expect(find.text('NA prices unavailable'), findsOneWidget);
      expect(find.textContaining('Saved EU prices'), findsNothing);
      app.active.setMarketRegion('eu');
      await settle();
      expect(find.textContaining('Saved EU prices'), findsOneWidget);
    },
    skip:
        !const bool.fromEnvironment('BSL_MARKET_TRIAL') ||
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW'),
  );
}
