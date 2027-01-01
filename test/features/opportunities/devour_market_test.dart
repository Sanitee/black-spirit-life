import 'dart:async';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/devour/devour_plan.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/devour_market.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/choice_market_transport.dart';
import '../planner/planner_review_projection_test.dart' as projection;

void main() {
  late CatalogSnapshot catalog;
  late PlannerApplicationController app;
  late SharedMarketRepository broker;
  late ChoiceMarketTransport transport;
  late DevourMarket market;
  late DateTime clock;

  setUpAll(() {
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
  });

  setUp(() {
    clock = DateTime.utc(2026, 12, 21, 14);
    app = projection.controller(catalog, CraftMode.cooking, 'Beer', 100);
    addTearDown(app.dispose);
    app.active.setMarketRegion('eu');
    transport = ChoiceMarketTransport();
    broker = SharedMarketRepository(
      transport: transport,
      requestSpacing: Duration.zero,
      utcNow: () => clock,
    );
    addTearDown(broker.close);
    market = DevourMarket(broker, app);
    addTearDown(market.dispose);
  });

  test(
    'all eight items reuse the matching game art and read Inventory once',
    () async {
      for (final (index, entry) in devourItemNames.entries.indexed) {
        final path = devourArtwork(entry.key);
        if (path == null) {
          expect(
            catalog.processing.iconDataUris[entry.value],
            startsWith('data:image/'),
          );
        } else {
          expect(File(path).lengthSync(), greaterThan(0));
        }
        app.active.commitInventory(entry.value.toLowerCase(), '${index + 1}');
      }
      app.active.commitInventory('[Event] Origin of Dark Hunger', '9999');
      final before = app.documentSnapshot;
      await market.load(100, 350);
      expect(
        market.owned.values,
        orderedEquals(List.generate(8, (i) => i + 1)),
      );
      expect(app.documentSnapshot, same(before));
      expect(
        transport.requests.expand((r) => r.ids),
        isNot(contains('760738')),
      );
    },
  );

  test(
    'no background scan, no invalid requests, and obsolete debounce is skipped',
    () async {
      expect(transport.requests, isEmpty);
      await market.load(99, 150);
      await market.load(111, 110);
      await market.load(300, 351);
      final waiting = market.load(
        100,
        300,
        debounce: const Duration(seconds: 1),
      );
      expect(transport.requests, isEmpty);
      await market.load(300, 350);
      await waiting;
      expect(
        transport.requests.map((r) => r.ids.single),
        unorderedEquals(['767346', '767347']),
      );
      expect(
        transport.requests.every((r) => r.book && r.region == 'eu'),
        isTrue,
      );
      expect(market.incomplete, isFalse);
    },
  );

  test(
    'reads sell levels, separates waiting buyers from listings and refreshes on demand',
    () async {
      transport.bookLevels
        ..['65319'] = '100-0-9|180-2-0|150-3-0'
        ..['767102'] = '100-0-10';
      await market.load(100, 220);
      expect(market.emptyIds, {'767102'});
      final item = market.items['65319']!;
      expect(item.asks!.map((a) => (a.price, a.quantity)), [
        (150, 3),
        (180, 2),
      ]);
      expect(item.stockFor(market.now, market.maxAge), 5);
      expect(item.preorderCount, 9);
      expect(market.missingIds, isEmpty);
      expect(transport.requests, hasLength(5));
      transport.bookLevels['65319'] = '210-1-0';
      final cached = market.load(
        110,
        220,
        debounce: const Duration(seconds: 5),
      );
      expect(market.loading, isFalse);
      await cached;
      expect(transport.requests, hasLength(5));
      await market.load(110, 220, forceRefresh: true);
      expect(transport.requests, hasLength(10));
      expect(market.items['65319']!.asks!.single.price, 210);
    },
  );

  test(
    'fresh quotes cannot turn missing or stale sell levels into usable stock',
    () async {
      transport.bookLevels['767102'] = 'invalid';
      await market.load(100, 260);
      expect(market.incomplete, isTrue);
      expect(market.missingIds, {'767102'});
      expect(market.items, hasLength(4));
      clock = clock.add(market.maxAge + const Duration(seconds: 5));
      await broker.fetch(
        quoteKeys: [SharedMarketKey(region: 'eu', itemId: '65319')],
      );
      transport.bookLevels['65319'] = 'invalid';
      await market.load(100, 260, forceRefresh: true);
      expect(market.incomplete, isTrue);
      expect(market.staleIds, {'65319'});
      expect(market.missingIds, {'767102'});
      expect(market.emptyIds, isEmpty);
      expect(market.failedIds, {'767102', '65319'});
      expect(market.items, hasLength(3));
      transport.bookLevels.clear();
      await market.load(100, 260, forceRefresh: true);
      expect(market.incomplete, isFalse);
      transport.bookLevels['65319'] = 'invalid';
      await market.load(100, 260, forceRefresh: true);
      expect(market.failedIds, {'65319'});
      expect(market.incomplete, isFalse);
      expect(market.items, hasLength(5));
    },
  );

  test(
    'overlapping edits retain running checks and never borrow another region',
    () async {
      final hold = transport.hold = Completer<void>();
      final first = market.load(100, 220);
      expect(market.load(110, 245), same(first));
      expect(market.load(110, 245, forceRefresh: true), same(first));
      final crossing = market.load(110, 320);
      expect(market.loading, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(transport.requests, hasLength(7));
      hold.complete();
      await crossing;
      expect(market.loading, isFalse);
      expect(market.items, hasLength(7));
      transport.bookLevels['767102'] = '890-8-0';
      app.active.setMarketRegion('na');
      expect(market.region, 'na');
      expect(market.items, isEmpty);
      await market.load(110, 320);
      expect(market.items['767102']!.asks!.single.price, 890);
      expect(transport.requests.where((r) => r.region == 'na'), hasLength(7));
    },
  );

  test('changing region cancels old interest even during a request', () async {
    final old = transport.hold = Completer<void>();
    final pending = market.load(300, 330);
    await Future<void>.delayed(Duration.zero);
    expect(transport.requests, hasLength(2));
    transport.hold = null;
    transport.bookLevels['767346'] = '57-1-0';
    app.active.setMarketRegion('na');
    await market.load(300, 330);
    await pending;
    old.complete();
    expect(transport.aborted, isTrue);
    expect(market.region, 'na');
    expect(market.items['767346']!.asks!.single.price, 57);
    expect(market.failedIds, isEmpty);
    expect(transport.requests, hasLength(4));
  });

  test(
    'closing one panel retains the other subscriber’s depth check',
    () async {
      final hold = transport.hold = Completer<void>();
      final panel = DevourMarket(broker, app);
      final first = panel.load(300, 350);
      final other = market.load(300, 330);
      await Future<void>.delayed(Duration.zero);
      panel.dispose();
      await first;
      hold.complete();
      await other;
      expect(transport.aborted, isFalse);
      expect(transport.requests, hasLength(2));
      expect(market.items, hasLength(2));
    },
  );
}
