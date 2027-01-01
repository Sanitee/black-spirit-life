import 'dart:math';

import 'package:bdo_craft_planner_flutter/domain/market/market_batch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('partial lots carry across prices, never across grades', () {
    final plan = MarketBatchPlan.build([
      [
        const BatchIngredient('high', 2, [(5, 3), (12, 2)]),
        const BatchIngredient('normal', 3, [(4, 5)]),
      ],
      [
        const BatchIngredient('water', 1, [(1, 200)]),
      ],
    ], 100)!;
    expect(plan.limit, 3);
    expect([for (var n = 0; n <= 3; n++) plan.cost(n)], [0, 11, 24, 42]);
    expect(plan.batches(3).map((b) => b.ingredients.first.name), [
      'high',
      'normal',
      'high',
    ]);
    expect(plan.bestCount(1, 100000, [(14, 100)]), 2);
  });
  test('stock and order limits apply across changing recipes', () {
    final plan = MarketBatchPlan.build([
      [
        const BatchIngredient('A', 1, [(2, 3)]),
        const BatchIngredient('B', 1, [(3, 10)]),
      ],
      [
        const BatchIngredient('C', 2, [(1, 12)]),
        const BatchIngredient('D', 2, [(2, 8)]),
      ],
    ], 8)!;
    expect(plan.limit, 8);
    expect(plan.cost(8), 41);
    expect(plan.batches(7).map((b) => b.count), [3, 3, 1]);
    expect(plan.bestCount(1, 100000, [(10, 5), (1, 3)]), 5);
    expect(plan.batches(3).single.ingredients.first.name, 'A');
  });
  test(
    'declines empty slots, shared supplies, zero demand and partial crafts',
    () {
      const a = BatchIngredient('A', 1, [(1, 1)]);
      expect(MarketBatchPlan.build([], 1), isNull);
      expect(
        MarketBatchPlan.build([
          [a],
          [a],
        ], 1),
        isNull,
      );
      expect(
        MarketBatchPlan.build([
          [a],
        ], 0),
        isNull,
      );
      expect(
        MarketBatchPlan.build([
          [
            const BatchIngredient('A', 2, [(1, 1)]),
          ],
        ], 1),
        isNull,
      );
    },
  );
  test(
    'held stock stays in order and consecutive identical formulas coalesce',
    () {
      final p = MarketBatchPlan.build([
        [
          const BatchIngredient('A', 1, [(5, 2), (2, 2)]),
          const BatchIngredient('B', 1, [(4, 1)]),
        ],
      ], 5)!;
      expect(p.batches(5).map((b) => b.count), [1, 4]);
      expect(p.cost(2), 9);
      expect(p.cost(5), 18);
    },
  );
  test('fractional yield has a profitable interior optimum', () {
    final p = MarketBatchPlan.build([
      [
        const BatchIngredient('A', 1, [(284630, 130)]),
      ],
    ], 130)!;
    expect(p.bestCount(3.33, 85475, [(100000, 433)]), 100);
  });
  test('large orders preserve exact net proceeds', () {
    const gross = 890000000000003;
    expect(
      marketNetSilver(gross, 85475),
      (BigInt.from(gross) * BigInt.from(85475) ~/ BigInt.from(100000)).toInt(),
    );
    final p = MarketBatchPlan.build([
      [
        const BatchIngredient('A', 1, [(10, 1000000000)]),
      ],
    ], 1000000000)!;
    expect(p.bestCount(1, 85475, [(1000, 1000000000)]), 1000000000);
  });
  test(
    'matches exhaustive quantity and grade comparisons across order books',
    () {
      final r = Random(469);
      for (int i = 0; i < 1200; i++) {
        final yieldRate = [1.0, 2.0, 3.33, 1.05, 1.59, 2.85][r.nextInt(6)];
        final rate = 65000 + r.nextInt(35001);
        final costsA = [for (int j = 0; j < 20; j++) 1 + r.nextInt(50)]..sort();
        final costsB = [for (int j = 0; j < 20; j++) 1 + r.nextInt(50)]..sort();
        final prices = [for (int j = 0; j < 32; j++) 1 + r.nextInt(80)]
          ..sort((a, b) => b.compareTo(a));
        final p = MarketBatchPlan.build([
          [
            BatchIngredient('A', 2, [for (final v in costsA) (v, 1)]),
            BatchIngredient('B', 3, [for (final v in costsB) (v, 1)]),
          ],
        ], (prices.length / yieldRate).floor())!;
        int sum(List<int> list, int n) =>
            list.take(n).fold<int>(0, (a, b) => a + b);
        int profit(int n) =>
            sum(prices, (n * yieldRate).floor()) * rate ~/ 100000 - p.cost(n);
        final actual = p.bestCount(yieldRate, rate, [
          for (final v in prices) (v, 1),
        ]);
        for (int n = 1; n <= p.limit; n++) {
          final expected = [
            for (int a = 0; a <= n; a++)
              if (a * 2 <= 20 && (n - a) * 3 <= 20)
                sum(costsA, a * 2) + sum(costsB, (n - a) * 3),
          ].reduce(min);
          expect(p.cost(n), expected);
          expect(profit(actual), greaterThanOrEqualTo(profit(n)));
        }
      }
    },
  );
}
