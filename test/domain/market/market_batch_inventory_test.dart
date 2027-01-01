import 'dart:math';

import 'package:bdo_craft_planner_flutter/domain/market/market_batch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a legacy spelling keeps the saved amount without repeating stock', () {
    const names = {
      'High-Quality Sweet Potato': '7009',
      'High-quality Sweet Potato': '7009',
      'unknown': '0',
    };
    final aliases = batchInventoryAliases(names, {
      'High-Quality Sweet Potato': 0,
      'High-quality Sweet Potato': 107,
      'unknown': 1,
    });
    expect(aliases, {'7009': 'High-quality Sweet Potato'});
    expect(
      batchInventoryAliases(names, {
        'High-Quality Sweet Potato': 100,
        'High-quality Sweet Potato': 107,
      }),
      aliases,
    );
  });
  test('shared alternatives preserve the cheaper fallback', () {
    const a = BatchIngredient('A', 1, [(1, 1)]);
    const b = BatchIngredient('B', 1, [(4, 1)]);
    const c = BatchIngredient('C', 1, [(100, 1)]);
    final p = MarketBatchPlan.build([
      [a, b],
      [a, c],
    ], 3)!;
    expect(p.limit, 1);
    expect(p.cost(1), 5);
    expect(p.batches(1).single.units, {'A': 1, 'B': 1});
  });
  test('cash uses the first asks, held replacement uses the next levels', () {
    final stock = BatchStock(
      asks: [
        [10, 3],
        [20, 3],
      ],
      bids: [],
      owned: 2,
      buy: true,
    );
    final item = BatchIngredient('A', 1, [
      for (final l in stock.levels) (l.first, l.last),
    ]);
    final p = MarketBatchPlan.build([
      [item],
    ], 10)!;
    expect(p.limit, 6); // No quote for additional held units.
    final cash = p.cost(5 - stock.owned);
    expect(cash, 30);
    expect(p.cost(5) - cash, 40);
    expect(p.cost(5), 70);
  });
  test('bids value held units only, never add purchasable supplies', () {
    final stock = BatchStock(
      asks: [
        [10, 3],
      ],
      bids: [
        [9, 1],
        [7, 10],
      ],
      owned: 2,
      buy: true,
    );
    expect(stock.listings, 3);
    expect(stock.replaceable, 3);
    expect(stock.capacity, 5);
    expect(stock.levels, [
      [10, 3],
      [9, 1],
      [7, 1],
    ]);
    final noBuy = BatchStock(
      asks: [
        [10, 1],
      ],
      bids: [
        [8, 2],
      ],
      owned: 6,
      buy: false,
    );
    expect(noBuy.capacity, 3);
    expect(noBuy.levels, [
      [10, 1],
      [8, 2],
    ]);
    final physical = BatchStock(
      asks: [
        [10, 4],
      ],
      bids: [
        [8, 2],
      ],
      owned: 2,
      buy: false,
    );
    expect(physical.capacity, 2);
    final market = BatchStock(
      asks: [],
      bids: [
        [8, 3],
      ],
      owned: 0,
      buy: true,
    );
    expect(market.capacity, 0);
  });
  test('NPC limits the price without displacing cheaper asks', () {
    final stock = BatchStock(
      asks: [
        [10, 3],
        [21, 4],
      ],
      bids: [
        [8, 2],
      ],
      owned: 4,
      buy: true,
      vendor: 18,
    );
    expect(stock.listings, 3);
    expect(stock.levels.first, [10, 3]);
    expect(stock.levels.last.first, 18);
    expect(stock.levels.length, 2);
  });
  test('same stack used in a fixed and a flexible slot is never reused', () {
    const a = BatchIngredient('A', 1, [(1, 2), (4, 2)]);
    const b = BatchIngredient('B', 1, [(9, 4)]);
    final p = MarketBatchPlan.build([
      [a, b],
      [a],
    ], 10)!;
    expect(p.limit, 4);
    expect(p.cost(1), 2);
    expect(p.cost(2), 10);
    expect(p.cost(3), 28);
    expect(p.cost(4), 46);
    expect(p.batches(3).map((b) => b.units), [
      {'A': 2},
      {'B': 1, 'A': 1},
    ]);
    expect(p.prefixCost(3, 1), 2);
    expect(p.prefixCost(4, 3), 33);
    expect(p.bestCount(1, 100000, [(11, 5)]), 2);
  });
  test(
    'a mandatory slot can reserve the only unit before the cheaper swap',
    () {
      const a = BatchIngredient('A', 1, [(1, 1)]);
      const b = BatchIngredient('B', 1, [(6, 1)]);
      final p = MarketBatchPlan.build([
        [a, b],
        [a],
      ], 1)!;
      expect(p.cost(1), 7);
      expect(p.batches(1).single.units, {'A': 1, 'B': 1});
    },
  );
  test('one SKU in two mandatory rows pays full depth once', () {
    const a = BatchIngredient('A', 1, [(3, 4), (9, 2)]);
    const b = BatchIngredient('A', 2, [(3, 4), (9, 2)]);
    final p = MarketBatchPlan.build([
      [a],
      [b],
    ], 5)!;
    expect(p.limit, 2);
    expect(p.cost(1), 9);
    expect(p.cost(2), 30);
    expect(p.batches(2).single.units, {'A': 3});
  });
  test('falling held bids reselect the grade for the actual quantity', () {
    const regular = BatchIngredient('Whale Meat Salad', 3, [
      (1050000, 2913),
      (975000, 58),
      (910000, 50),
    ]);
    const fresh = BatchIngredient('Fresh Whale Meat Salad', 1, [
      (3140000, 1007),
    ]);
    final p = MarketBatchPlan.build([
      [regular, fresh],
    ], 1007)!;
    expect(p.cost(1), 3140000);
    expect(p.cost(1007), 3160700000);
    expect(p.batches(1).single.ingredients.single.name, fresh.name);
    expect(p.batches(1007).single.ingredients.single.name, regular.name);
    expect(p.prefixCost(1007, 1), 3150000);
    final q = MarketBatchPlan.build([
      [
        const BatchIngredient('A', 1, [(10, 1), (1, 1)]),
        const BatchIngredient('B', 1, [(8, 2)]),
      ],
    ], 2)!;
    expect(q.cost(1), 8);
    expect(q.cost(2), 11);
    expect(q.bestCount(1, 85475, [(9, 2)]), 2);
  });
  test('random mandatory and shared stacks match exhaustive allocation', () {
    final random = Random(1701);
    for (int i = 0; i < 200; i++) {
      final a = List.generate(
        2 + random.nextInt(20),
        (_) => 1 + random.nextInt(15),
      )..sort();
      final b = List.generate(
        1 + random.nextInt(20),
        (_) => 1 + random.nextInt(15),
      )..sort();
      final required = 1 + random.nextInt(3), extra = 1 + random.nextInt(3);
      final p = MarketBatchPlan.build([
        [
          BatchIngredient('A', extra, [for (final v in a) (v, 1)]),
          BatchIngredient('B', 1, [for (final v in b) (v, 1)]),
        ],
        [
          BatchIngredient('A', required, [for (final v in a) (v, 1)]),
        ],
      ], 20);
      int max = 0;
      for (int n = 1; n <= 20; n++) {
        final values = [
          for (int k = 0; k <= n; k++)
            if (required * n + k * extra <= a.length && n - k <= b.length)
              a
                      .take(required * n + k * extra)
                      .fold<int>(0, (sum, v) => sum + v) +
                  b.take(n - k).fold<int>(0, (sum, v) => sum + v),
        ];
        if (values.isEmpty) break;
        expect(p!.cost(n), values.reduce(min));
        expect(p.prefixCost(n, n), p.cost(n));
        max = n;
      }
      expect(p?.limit ?? 0, max);
    }
  });
}
