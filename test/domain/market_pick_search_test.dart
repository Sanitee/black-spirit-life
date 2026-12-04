import 'package:bdo_craft_planner_flutter/domain/market/market_cancellation.dart';
import 'package:bdo_craft_planner_flutter/domain/market/market_inventory_picks.dart';
import 'package:bdo_craft_planner_flutter/domain/market/market_pick_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Shared resources A and B, net gain per craft, and the product's sale limit.
  const products = [
    (6, 3, 60063, 4),
    (6, 5, 119368, 5),
    (6, 1, 120482, 4),
    (3, 7, 94438, 4),
    (6, 6, 59968, 1),
    (2, 2, 31050, 5),
    (5, 3, 123244, 1),
    (2, 3, 52869, 3),
    (7, 5, 96113, 3),
    (5, 5, 29050, 2),
    (5, 5, 119121, 1),
    (5, 3, 33014, 1),
  ];
  final InventoryPickInputs input = (
    owned: {'A': 46, 'B': 49},
    recipes: {
      for (final (i, p) in products.indexed)
        'Product $i': [
          PickFormula(1, [
            {'A': p.$1.toDouble()},
            {'B': p.$2.toDouble()},
          ]),
        ],
    },
    sales: {
      'A': 1,
      'B': 1,
      for (final (i, p) in products.indexed)
        'Product $i': (p.$1 + p.$2 + p.$3).toDouble(),
    },
    demand: {
      for (final (i, p) in products.indexed)
        'Product $i': PickDemand(p.$4.toDouble(), 0, p.$4),
    },
    offers: {},
    vendors: {},
  );
  double gain(List<InventoryPick> picks) =>
      picks.fold(0.0, (v, p) => v + p.silver);

  test(
    'a contested inventory delivers its first plan, then a better feasible plan',
    () async {
      final quick = calculateInventoryPicks(input, refine: false);
      final first = <List<InventoryPick>>[];
      final result = await refineInventoryPicks(
        input,
        MarketCancellationController().token,
        onFirstPlan: first.add,
      );
      expect(gain(first.single), gain(quick));
      expect(gain(result), greaterThanOrEqualTo(gain(quick)));
      // Independent enumeration of the two remaining stocks with bounded batches.
      expect(gain(result), 1140170);
      for (final plan in [first.single, result]) {
        for (final entry in input.owned.entries) {
          expect(
            plan.fold(0.0, (n, p) => n + (p.used[entry.key] ?? 0)),
            lessThanOrEqualTo(entry.value),
          );
        }
        for (final p in plan) {
          expect(p.units, lessThanOrEqualTo(input.demand[p.name]!.limit));
        }
      }
    },
  );

  test(
    'replacing a market check cancels refinement after its first plan',
    () async {
      final scan = MarketCancellationController();
      final work = refineInventoryPicks(
        input,
        scan.token,
        onFirstPlan: (_) => scan.cancel(),
      );
      await expectLater(work, throwsA(isA<MarketFetchCancelledException>()));
    },
  );

  test('a settled sale-only portfolio is delivered once', () async {
    final first = <List<InventoryPick>>[];
    final InventoryPickInputs sale = (
      owned: {'Trace': 4},
      recipes: {},
      sales: {'Trace': 9},
      demand: {'Trace': PickDemand(4, 0, 4)},
      offers: {},
      vendors: {},
    );
    final result = await refineInventoryPicks(
      sale,
      MarketCancellationController().token,
      onFirstPlan: first.add,
    );
    expect(first, isEmpty);
    expect(result.single.silver, 36);
  });
}
