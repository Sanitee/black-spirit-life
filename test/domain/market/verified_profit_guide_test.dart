import 'dart:math';

import 'package:bdo_craft_planner_flutter/domain/market/profit_guide.dart';
import 'package:bdo_craft_planner_flutter/domain/market/verified_profit_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Gather finds the mixed route even when buying earns more', () {
    ProfitGuideInput book(
      ProfitGuideSource source, {
      int bid = 60,
      bool skip = false,
    }) => ProfitGuideInput(
      source: source,
      rate: 100000,
      ids: const {},
      gatherable: const {'Leaf'},
      excluded: {if (skip) 'Leaf'},
      vendors: const {'Water': 5, 'Spice': 10},
      catalog: const {
        'Meal': ProfitGuideRecipe(
          slots: [
            {'Leaf': 1, 'Spice': 1},
            {'Water': 1},
          ],
          yieldRate: 1,
          method: 'Cooking',
        ),
      },
      books: {
        'Meal': [
          [],
          [
            [100, 1],
          ],
        ],
        'Leaf': [
          [],
          [
            [bid, 1],
          ],
        ],
      },
    );
    final buy = verifiedProfitGuides(book(ProfitGuideSource.buy)).single;
    expect(buy.gathers, isEmpty);
    expect(buy.gainOverOrders, 85);
    final any = verifiedProfitGuides(book(ProfitGuideSource.any)).single;
    expect(any.toJson(), buy.toJson());
    final gather = book(ProfitGuideSource.gather);
    final mixed = verifiedProfitGuides(gather).single;
    expect(mixed.gathers.single.name, 'Leaf');
    expect(mixed.buys.single.name, 'Water');
    expect(mixed.gainOverOrders, 35);
    expect(ProfitGuideVerifier(gather).accepts(buy), isFalse);
    expect(
      ProfitGuideVerifier(book(ProfitGuideSource.buy)).accepts(mixed),
      isFalse,
    );
    expect(
      verifiedProfitGuides(
        book(ProfitGuideSource.any, bid: 5),
      ).single.gainOverOrders,
      90,
    );
    expect(
      verifiedProfitGuides(book(ProfitGuideSource.gather, skip: true)),
      isEmpty,
    );
    expect(
      verifiedProfitGuides(book(ProfitGuideSource.gather, bid: 105)),
      isEmpty,
    );
  });

  test('Gather excludes direct sales and held-only crafts', () {
    const data = ProfitGuideInput(
      source: ProfitGuideSource.gather,
      startItem: 'Leaf',
      amount: 1,
      rate: 100000,
      ids: {},
      gatherable: {'Leaf'},
      vendors: {},
      catalog: {
        'Tea': ProfitGuideRecipe(
          slots: [
            {'Leaf': 1},
          ],
          yieldRate: 1,
          method: 'Cooking',
        ),
      },
      books: {
        'Tea': [
          [],
          [
            [100, 1],
          ],
        ],
        'Leaf': [
          [],
          [
            [10, 1],
          ],
        ],
      },
    );
    expect(findProfitGuides(data), isEmpty);
  });

  test(
    'independent ledger rejects a cheaper-than-listed bill, invalid ingredient, inflated yield or sale',
    () {
      const data = ProfitGuideInput(
        catalog: {
          'Plate': ProfitGuideRecipe(
            slots: [
              {'Ore': 2},
            ],
            yieldRate: 1.5,
            method: 'Heating',
          ),
        },
        ids: {'Plate': '1', 'Ore': '2'},
        vendors: {},
        rate: 84500,
        books: {
          '1': [
            [],
            [
              [150, 3],
            ],
          ],
          '2': [
            [
              [10, 2],
              [20, 2],
            ],
            [],
          ],
        },
      );
      final plan = verifiedProfitGuides(data).single;
      final check = ProfitGuideVerifier(data);
      expect(plan.cost, 60);
      expect(check.accepts(ProfitGuidePlan.fromJson(plan.toJson())), isTrue);
      Map<String, dynamic> first(Map<String, dynamic> m, String field) =>
          (m[field] as List).first as Map<String, dynamic>;
      for (final mutate in <void Function(Map<String, dynamic>)>[
        (m) => first(m, 'buys')['cost'] = 40,
        (m) => first(m, 'buys')['quantity'] = 5,
        (m) => first(m, 'buys')['maxAsk'] = 10,
        (m) => first(m, 'steps')['produced'] = 4,
        (m) => first(m, 'steps')['inputs'] = {'Ore': 3},
        (m) => first(m, 'steps')['method'] = 'Grinding',
        (m) => m['net'] = 400,
        (m) => m['sold'] = 4,
        (m) => m['minBid'] = 100,
        (m) => m['surplus'] = {'Plate': 1},
      ]) {
        final edited = plan.toJson();
        mutate(edited);
        expect(check.accepts(ProfitGuidePlan.fromJson(edited)), isFalse);
      }
    },
  );

  test(
    'small orders match exhaustive buy, process and substitute combinations with shared raw stock',
    () {
      final random = Random(4719);
      int roll(int n) => 1 + random.nextInt(n);
      for (int trial = 0; trial < 1500; trial++) {
        final a = roll(2), b = roll(3), c = roll(3), d = roll(2);
        final ore = roll(18), bars = roll(6), alt = roll(6), buyers = roll(8);
        final p = roll(14), r = roll(45), s = roll(56), sale = roll(140);
        final tax = [65000, 84500, 85475][trial % 3];
        final data = ProfitGuideInput(
          catalog: {
            'P': ProfitGuideRecipe(
              method: 'Craft',
              yieldRate: 1,
              slots: [
                {'Bar': b, 'Alt': c},
                {'Ore': d},
              ],
            ),
            'Bar': ProfitGuideRecipe(
              method: 'Heat',
              yieldRate: 2.5,
              slots: [
                {'Ore': a},
              ],
            ),
          },
          ids: const {'Ore': '3', 'ore': '3'},
          vendors: const {},
          rate: tax,
          books: {
            '3': [
              [
                [p, ore],
              ],
              [],
            ],
            'Bar': [
              [
                [r, bars],
              ],
              [],
            ],
            'Alt': [
              [
                [s, alt],
              ],
              [],
            ],
            'P': [
              [],
              [
                [sale, buyers],
              ],
            ],
          },
        );
        // Plain enumeration. No solver, yield or pricing helpers.
        int best = 0;
        for (int n = 1; n <= buyers; n++) {
          for (int madeWithBars = 0; madeWithBars <= n; madeWithBars++) {
            final alternate = (n - madeWithBars) * c;
            if (alternate > alt) continue;
            for (int heat = 0; heat * a + n * d <= ore; heat++) {
              final missing = max(0, madeWithBars * b - heat * 5 ~/ 2);
              if (missing > bars) continue;
              best = max(
                best,
                n * sale * tax ~/ 100000 -
                    alternate * s -
                    missing * r -
                    (n * d + heat * a) * p,
              );
            }
          }
        }
        final quote = verifiedProfitGuides(data).firstOrNull;
        expect(
          quote?.profit ?? 0,
          best,
          reason: 'case $trial: ${data.books}, $a $b $c $d, ${quote?.toJson()}',
        );
      }
    },
  );
}
