import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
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
    'Assistant restores a route, compares a held item and rejects bad amounts',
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
              basePrice: 1000000,
              asks: [OpportunityMarketLevel(price: 1010000, quantity: 4)],
              bids: [
                if (count > 0)
                  OpportunityMarketLevel(price: 990000, quantity: count),
              ],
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

      Future<void> render(bool active, {MarketDestination? destination}) async {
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
                  destination: destination,
                ),
              ),
            ),
          ),
        );
        await settle();
      }

      feed.replies['eu'] = Future.value(quote(62));
      await render(true);
      Finder by(String key) => find.byKey(ValueKey(key));
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f.first);
        await t.tap(f.first);
        await settle();
      }

      Future<void> ready() async {
        for (
          var i = 0;
          i < 12 && by('assistant-done').evaluate().isEmpty;
          i++
        ) {
          await settle();
        }
        expect(by('assistant-done'), findsOneWidget);
      }

      await tap(by('page-assistant'));
      expect(by('assistant-buy'), findsOneWidget);
      expect(by('assistant-gather'), findsOneWidget);
      await tap(by('assistant-any'));
      await ready();
      await tap(find.text('Gather'));
      await ready();
      expect(find.text('Gathering required'), findsNWidgets(2));
      expect(find.text('Rare drop'), findsNothing);
      await tap(by('assistant-skip-Ash Timber'));
      expect(find.text('Skip gathering'), findsOneWidget);
      expect(find.text('Ash Timber · All recipes'), findsOneWidget);
      await t.tapAt(const Offset(20, 20));
      await settle();
      expect(find.text('Skipped 1'), findsNothing);
      await tap(by('assistant-skip-Ash Timber'));
      await tap(find.text('Skip gathering'));
      for (
        var i = 0;
        i < 12 && find.text('Checking pre-orders…').evaluate().isNotEmpty;
        i++
      ) {
        await settle();
      }
      expect(find.text('No profitable gathering routes'), findsOneWidget);
      await tap(find.text('Buy ingredients'));
      await ready();
      Finder marker(String label) => find.descendant(
        of: by('guide-choice-Ash Plank'),
        matching: find.text(label),
      );
      expect(marker('Buy ingredients'), findsOneWidget);
      expect(marker('Gathering required'), findsNothing);
      final reads = feed.reads.length;
      await tap(by('assistant-ignore'));
      expect(find.text('Ignore recipe'), findsOneWidget);
      await t.tapAt(const Offset(20, 20));
      await settle();
      expect(by('guide-choice-Ash Plank'), findsOneWidget);
      await tap(by('assistant-ignore'));
      await tap(find.text('Ignore recipe'));
      expect(find.text('All picks ignored'), findsOneWidget);
      expect(find.text('Skipped 1'), findsOneWidget);
      await tap(find.text('Undo'));
      expect(by('guide-choice-Ash Plank'), findsOneWidget);
      await tap(by('assistant-ignore'));
      await tap(find.text('Ignore recipe'));
      await tap(find.text('Ignored 1'));
      await tap(find.text('Include Ash Plank'));
      expect(feed.reads.length, reads);
      expect(
        find.byKey(const ValueKey('guide-choice-Ash Plank')),
        findsOneWidget,
      );
      expect(find.text('Step 1 of 3'), findsOneWidget);
      final unit = by('assistant-sale-unit');
      final slider = by('assistant-sale-slider');
      final edit = by('assistant-edit-price');
      expect(unit, findsNothing);
      expect(slider, findsNothing);
      final threshold = find.text('Lowest profitable price');
      expect(threshold, findsOneWidget);
      expect(find.text('925.000'), findsOneWidget);
      expect(find.text('Pre-order price'), findsOneWidget);
      expect(
        t.getCenter(threshold).dy,
        closeTo(t.getCenter(find.text('Pre-order price')).dy, 2),
      );
      expect(find.text('990.000'), findsWidgets);
      await tap(find.text('Sale details'));
      expect(find.text('Lowest profitable price'), findsOneWidget);
      expect(find.textContaining('Pre-orders cover 0 of '), findsOneWidget);
      expect(unit, findsNothing);
      expect(slider, findsOneWidget);
      String shownPrice() => unit.evaluate().isNotEmpty
          ? t.widget<TextField>(unit).controller!.text
          : t
                .widget<Text>(
                  find.descendant(of: edit, matching: find.byType(Text)),
                )
                .data!;
      expect(shownPrice(), '990.000');
      await tap(find.text('Sale details'));
      expect(slider, findsNothing);
      await tap(threshold);
      expect(slider, findsOneWidget);
      expect(shownPrice(), '925.000');
      await tap(by('assistant-reset-price'));
      expect(shownPrice(), '990.000');
      await tap(slider);
      expect(shownPrice(), isNot('990.000'));
      await tap(by('assistant-reset-price'));
      expect(shownPrice(), '990.000');
      await tap(edit);
      await t.enterText(unit, '0');
      await t.pump();
      expect(find.text('Enter a whole price above 0'), findsOneWidget);
      await t.enterText(unit, '950000');
      await t.pump();
      expect(shownPrice(), '950.000');
      expect(find.text('Net profit at this price'), findsOneWidget);
      await tap(find.text('Lowest listing'));
      expect(shownPrice(), '1.010.000');
      // The profitable floor coincides with the estimated minimum. One
      // button restores that price rather than two identical presets.
      expect(find.text('Estimated minimum'), findsNothing);
      await tap(find.text('Lowest profitable price'));
      expect(shownPrice(), '925.000');
      // Maximizing adds equal margins, including above the two panes.
      final done = by('assistant-done');
      final steps = find.text('Steps');
      final picks = by('guide-choice-Ash Plank');
      final original = t.getRect(done);
      t.view.physicalSize = const Size(2560, 1440);
      await settle();
      expect(t.getSize(steps).width, lessThan(930));
      expect(t.getTopRight(done).dx - t.getTopLeft(slider).dx, lessThan(920));
      final controls = [by('assistant-search'), picks, slider, done, steps];
      final wide = controls.map(t.getRect).toList();
      t.view.physicalSize = const Size(3840, 2160);
      await settle();
      for (final (i, control) in controls.indexed) {
        expect(t.getRect(control), wide[i].shift(const Offset(640, 0)));
      }
      t.view.physicalSize = const Size(1570, 980);
      await settle();
      expect(t.getRect(done), original);
      expect(shownPrice(), '925.000');
      expect(feed.reads.length, reads);
      await tap(by('assistant-done'));
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(by('assistant-ignore'), findsNothing);
      await tap(by('page-browse'));
      await tap(by('page-assistant'));
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(unit, findsNothing);
      await tap(find.text('Sale details'));
      expect(find.textContaining('Pre-orders cover 0 of '), findsOneWidget);
      expect(shownPrice(), '990.000');
      await tap(find.text('Undo'));
      expect(find.text('Step 1 of 3'), findsOneWidget);
      await tap(find.text('Reset'));
      await ready();
      final search = find.descendant(
        of: by('assistant-search'),
        matching: find.byType(TextField),
      );
      await t.enterText(search, 'Ash Timber');
      await settle();
      await tap(find.widgetWithText(ListTile, 'Ash Timber'));
      await t.enterText(by('assistant-amount'), '125');
      await settle();
      await ready();
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.text('25 crafts'), findsOneWidget);
      Finder inCraft(Finder content) =>
          find.descendant(of: by('assistant-craft'), matching: content);
      final timber = inCraft(find.text('Ash Timber ×125'));
      final method = inCraft(find.text('Chopping'));
      final crafts = inCraft(find.text('25 crafts'));
      final made = inCraft(find.textContaining(' made'));
      expect(t.getCenter(method).dx, lessThan(t.getCenter(timber).dx));
      expect(t.getBottomLeft(timber).dy, lessThan(t.getTopLeft(crafts).dy));
      expect(t.getCenter(crafts).dx, lessThan(t.getCenter(made).dx));
      expect(inCraft(find.text('Ash Plank')), findsOneWidget);
      expect(
        t.getCenter(by('assistant-done')).dx,
        greaterThan(t.getCenter(made).dx),
      );
      expect(marker('Buy ingredients'), findsNothing);
      expect(marker('Gathering required'), findsNothing);
      await t.enterText(by('assistant-amount'), '1 23');
      await settle();
      expect(by('assistant-done'), findsNothing);
      await t.enterText(by('assistant-amount'), '10000');
      await settle();
      await ready();
      expect(
        t.widget<TextField>(by('assistant-amount')).controller!.text,
        '10.000',
      );
      await tap(by('assistant-done'));
      await tap(by('assistant-done'));
      expect(find.text('Order complete'), findsOneWidget);
      await tap(find.text('Undo'));
      expect(find.text('Step 2 of 2'), findsOneWidget);
      await tap(find.text('Reset'));
      await ready();
      await tap(find.text('Undo'));
      expect(find.text('Step 2 of 2'), findsOneWidget);
      await render(
        true,
        destination: MarketDestination('assistant', item: 'Ash Plank'),
      );
      await ready();
      expect(t.widget<TextField>(search).controller!.text, 'Ash Plank');
      expect(find.text('Step 1 of 1'), findsOneWidget);
      expect(by('assistant-ignore'), findsNothing);
      expect(marker('Buy ingredients'), findsNothing);
      expect(marker('Gathering required'), findsNothing);
      await t.enterText(by('assistant-amount'), '100');
      await settle();
      await ready();
      expect(find.text('Sell as is ×62'), findsOneWidget);
      expect(find.text('38 left · No more pre-orders'), findsOneWidget);
      expect(threshold, findsNothing);
      expect(find.text('If sold, after tax'), findsOneWidget);
      await tap(find.text('Undo'));
      expect(find.text('Step 2 of 2'), findsOneWidget);
      await tap(find.text('Reset'));
      await ready();
      expect(t.widget<TextField>(search).controller!.text, 'Ash Timber');
      expect(
        t.widget<TextField>(by('assistant-amount')).controller!.text,
        '10.000',
      );
      // Empty bids are a valid book and yield an unranked listing estimate.
      // Absence of the requested item's book must not invent that scenario.
      feed.replies['eu'] = Future.value(quote(0, includeInput: false));
      await render(
        true,
        destination: MarketDestination('assistant', item: 'Ash Plank'),
      );
      await settle();
      expect(find.text('No pre-orders'), findsOneWidget);
      expect(threshold, findsNothing);
      expect(find.text('925.000'), findsOneWidget);
      expect(find.text('If sold, after tax'), findsOneWidget);
      expect(find.text('Net profit'), findsNothing);
      expect(slider, findsNothing);
      expect(by('assistant-done'), findsNothing);
      await tap(find.text('Sale details'));
      expect(slider, findsOneWidget);
      await render(
        true,
        destination: MarketDestination('assistant', item: 'Ash Timber'),
      );
      await settle();
      expect(find.text('Prices unavailable'), findsOneWidget);
      expect(find.text('No pre-orders'), findsNothing);
      expect(find.text('If sold, after tax'), findsNothing);
      feed.replies.clear();
      app.active.setMarketRegion('na');
      await settle();
      expect(by('assistant-done'), findsNothing);
      expect(find.text('NA prices unavailable'), findsOneWidget);
    },
    skip:
        !const bool.fromEnvironment('BSL_MARKET_TRIAL') ||
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW'),
  );
}
