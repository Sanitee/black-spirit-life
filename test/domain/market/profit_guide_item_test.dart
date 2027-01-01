import 'dart:convert';
import 'dart:math';

import 'package:bdo_craft_planner_flutter/domain/market/profit_guide.dart';
import 'package:bdo_craft_planner_flutter/domain/market/verified_profit_guide.dart';
import 'package:flutter_test/flutter_test.dart';

ProfitGuideRecipe _craft(List<Map<String, int>> slots, [double yield = 1]) =>
    ProfitGuideRecipe(method: 'Heating', slots: slots, yieldRate: yield);

ProfitGuideInput _input(
  int amount,
  Map<String, ProfitGuideRecipe> catalog,
  Map books, {
  Map<String, String> ids = const {},
  Map<String, int> vendors = const {},
  Set<String>? targets,
  Set<String> gatherable = const {},
  int rate = 100000,
}) => ProfitGuideInput(
  startItem: 'A',
  amount: amount,
  catalog: catalog,
  ids: ids,
  vendors: vendors,
  books: books,
  rate: rate,
  targets: targets,
  source: gatherable.isNotEmpty ? ProfitGuideSource.any : ProfitGuideSource.buy,
  gatherable: gatherable,
);

List<ProfitGuidePlan> _plans(ProfitGuideInput input) {
  final routes = verifiedProfitGuides(input);
  for (final p in routes) {
    final copy = ProfitGuidePlan.fromJson(jsonDecode(jsonEncode(p.toJson())));
    expect(copy.toJson(), p.toJson());
    expect(ProfitGuideVerifier(input).accepts(copy), isTrue);
    final h = copy.holding!;
    expect(
      h.amount,
      h.used +
          h.sold +
          (copy.direct ? copy.sold : 0) +
          (copy.surplus['A'] ?? 0),
    );
    expect(copy.profit, copy.net + h.net - copy.cost - h.baseline);
  }
  return routes;
}

void main() {
  test(
    'held-item search agrees with individual targets across aliases, cycles and depth limits',
    () {
      final catalog = {
        'First': _craft([
          {'Other': 1, 'Seed alias': 1},
        ]),
        'Second': _craft([
          {'First alias': 1, 'Third': 1},
        ]),
        'Third': _craft([
          {'Second': 1},
        ]),
        'Fourth': _craft([
          {'Third': 1},
        ]),
        'Fifth': _craft([
          {'Fourth': 1},
        ]),
        'Sixth': _craft([
          {'Fifth': 1},
        ]),
        'Loop': _craft([
          {'Other': 1, 'Loop': 1},
        ]),
        'Side': _craft([
          {'First': 1, 'Fifth': 1},
        ]),
        'Gathered': _craft([
          {'Seed alias': 1},
          {'Ore': 1},
        ]),
      };
      final ids = {
        'A': '1',
        'Seed alias': '1',
        'First': '2',
        'First alias': '2',
        for (final name in catalog.keys.skip(1)) name: name,
      };
      for (final source in ProfitGuideSource.values) {
        for (final depth in [-1, 0, 1, 2, 3, 4, 6]) {
          List<ProfitGuidePlan> run([Set<String>? targets]) => _plans(
            ProfitGuideInput(
              catalog: catalog,
              ids: ids,
              vendors: const {},
              books: {
                for (final id in ids.values)
                  id: [
                    [],
                    [
                      [id == '1' ? 10 : 900, 12],
                    ],
                  ],
              },
              rate: 85000,
              source: source,
              gatherable: const {'Ore'},
              startItem: 'A',
              amount: 10,
              depth: depth,
              targets: targets,
            ),
          );
          final all = run();
          // A single target takes the original path without the reverse lookup.
          final individual = <String, Object>{
            for (final name in catalog.keys)
              for (final plan in run({name})) plan.name: plan.toJson(),
          };
          expect(
            {for (final p in all) p.name: p.toJson()},
            individual,
            reason: '$source depth=$depth',
          );
          expect(
            individual.containsKey('Fifth'),
            depth >= 4 && source != ProfitGuideSource.gather,
          );
          expect(individual.containsKey('Sixth'), false);
          expect(individual.containsKey('Loop'), false);
          expect(
            individual.containsKey('A'),
            source != ProfitGuideSource.gather,
          );
          expect(
            individual.containsKey('Gathered'),
            source != ProfitGuideSource.buy,
          );
        }
      }
    },
  );

  test(
    'direct sale uses only matching bids and retains the unsold balance',
    () {
      final routes = _plans(
        _input(8, {}, {
          'A': [
            [
              [99, 99],
            ],
            [
              [25, 1],
              [50, 3],
            ],
          ],
        }, rate: 85475),
      );
      final p = routes.single;
      expect(p.steps, isEmpty);
      expect((p.direct, p.crafts, p.produced), (true, 0, 0));
      expect((p.sold, p.minBid, p.gross, p.net), (4, 25, 175, 149));
      expect((p.profit, p.receipts, p.cost), (0, 149, 0));
      expect(p.surplus, {'A': 4});
      expect(
        (p.holding!.used, p.holding!.sold, p.holding!.baseline),
        (0, 0, 149),
      );
    },
  );
  test('crafting values the sellable remainder before comparing with sale', () {
    final routes = _plans(
      _input(
        10,
        {
          'P': _craft([
            {'A': 3},
            {'Salt': 1},
          ]),
        },
        {
          'A': [
            [],
            [
              [100, 2],
              [50, 3],
            ],
          ],
          'P': [
            [],
            [
              [200, 2],
            ],
          ],
        },
        vendors: {'Salt': 8},
        rate: 85475,
      ),
    );
    expect(routes.map((p) => p.name), ['P', 'A']);
    final p = routes.first;
    final h = p.holding!;
    expect((h.used, h.sold, h.gross, h.net, h.minBid), (6, 4, 300, 256, 50));
    expect(
      (p.cost, p.net, h.baseline, p.receipts, p.profit),
      (16, 341, 299, 597, 282),
    );
    expect(p.surplus, isEmpty);
    expect(p.buys.single.npc, isTrue);
  });
  test('partial selling on either side cannot pay for leftover units', () {
    final route = _plans(
      _input(
        29,
        {
          'P': _craft([
            {'A': 10},
          ], 2.5),
        },
        {
          'A': [
            [],
            [
              [3, 4],
            ],
          ],
          'P': [
            [],
            [
              [50, 4],
            ],
          ],
        },
      ),
    ).first;
    expect((route.crafts, route.produced, route.sold), (2, 5, 4));
    expect(route.surplus, {'A': 5, 'P': 1});
    expect(route.profit, 200);
  });
  test(
    'aliases spend the held SKU once across branches and cannot replenish it',
    () {
      final routes = _plans(
        _input(
          11,
          {
            'P': _craft([
              {'X': 1},
              {'Alias': 2},
            ]),
            'X': _craft([
              {'A': 1},
            ]),
            'Other': _craft([
              {'Free': 1},
            ]),
            'Alias': _craft([
              {'Free': 1},
            ]),
          },
          {
            '7': [
              [
                [1, 200],
              ],
              [
                [10, 2],
              ],
            ],
            'P': [
              [],
              [
                [100, 100],
              ],
            ],
            'Other': [
              [],
              [
                [100000, 1000],
              ],
            ],
          },
          ids: {'A': '7', 'Alias': '7'},
          vendors: {'Free': 1, 'Alias': 1},
          gatherable: {'A', 'Alias'},
        ),
      );
      expect(routes.map((p) => p.name), ['P', 'A']);
      final p = routes.first;
      expect(
        (p.crafts, p.holding!.used, p.holding!.sold, p.profit),
        (3, 9, 2, 300),
      );
      expect(p.buys, isEmpty);
      expect(p.gathers, isEmpty);
      expect(p.steps.map((s) => s.name), ['X', 'P']);
    },
  );
  test(
    'no direct demand still allows a profitable conversion, never unrelated items',
    () {
      final catalog = {
        'P': _craft([
          {'A': 1},
        ]),
        'Other': _craft([
          {'B': 1},
        ]),
      };
      final books = {
        'A': [
          [
            [500, 200],
          ],
          [],
        ],
        'P': [
          [],
          [
            [12, 3],
          ],
        ],
        'Other': [
          [],
          [
            [2000, 4],
          ],
        ],
      };
      final p = _plans(_input(2, catalog, books, vendors: {'B': 1})).single;
      expect((p.name, p.profit, p.holding!.baseline), ('P', 24, 0));
      expect(_plans(_input(0, catalog, books, vendors: {'B': 1})), isEmpty);
      expect(_plans(_input(-1, catalog, books, vendors: {'B': 1})), isEmpty);
    },
  );
  test('cash-positive conversions disappear when direct sale does better', () {
    final p = _plans(
      _input(
        2,
        {
          'P': _craft([
            {'A': 1},
          ]),
        },
        {
          'A': [
            [],
            [
              [60, 2],
            ],
          ],
          'P': [
            [],
            [
              [50, 2],
            ],
          ],
        },
      ),
    ).single;
    expect(p.direct, isTrue);
    expect(p.net, 120);
  });
  test(
    'a paid substitute can preserve a better bid on the remaining stock',
    () {
      final p = _plans(
        _input(
          2,
          {
            'P': _craft([
              {'A': 1, 'Other': 1},
            ]),
          },
          {
            'A': [
              [],
              [
                [250, 1],
                [5, 1],
              ],
            ],
            'P': [
              [],
              [
                [100, 2],
              ],
            ],
          },
          vendors: {'Other': 20},
        ),
      ).first;
      expect((p.crafts, p.holding!.used, p.cost, p.profit), (2, 1, 20, 175));
    },
  );
  test('the profitable breakpoint may be inside the starting item bids', () {
    final p = _plans(
      _input(
        300,
        {
          'P': _craft([
            {'A': 1},
          ]),
        },
        {
          'A': [
            [],
            [
              [200, 180],
              [1, 120],
            ],
          ],
          'P': [
            [],
            [
              [100, 300],
            ],
          ],
        },
      ),
    ).first;
    expect((p.crafts, p.holding!.sold, p.profit), (120, 180, 11880));
  });

  test(
    '300 small two-stage orders agree with independent whole-unit enumeration',
    () {
      final rng = Random(60181);
      int up(int n) => 1 + rng.nextInt(n);
      for (int i = 0; i < 300; i++) {
        final rate = [65000, 84500, 85475, 100000][i % 4];
        final amount = up(12), aPer = up(3), xPer = up(3), water = up(4);
        final xYield = [10, 15, 20, 25][rng.nextInt(4)];
        final pYield = [10, 15, 20, 25][rng.nextInt(4)];
        final aBids = List.generate(rng.nextInt(13), (_) => up(30))
          ..sort((a, b) => b.compareTo(a));
        final pBids = List.generate(up(12), (_) => 7 + up(125))
          ..sort((a, b) => b.compareTo(a));
        final xAsks = List.generate(rng.nextInt(13), (_) => up(55))..sort();
        final saltAsks = List.generate(up(12), (_) => up(10))..sort();
        int sum(List<int> levels, int units) =>
            levels.take(units).fold(0, (a, b) => a + b);
        int sale(List<int> levels, int units) =>
            sum(levels, units) * rate ~/ 100000;
        final baseline = sale(aBids, amount);
        int best = 0;
        for (int finalCrafts = 1; finalCrafts <= pBids.length; finalCrafts++) {
          if (finalCrafts > saltAsks.length) break;
          final xNeeded = xPer * finalCrafts;
          for (int made = 1; made * aPer <= amount; made++) {
            final xProduced = made * xYield ~/ 10;
            final xBuy = max(0, xNeeded - xProduced);
            if (xBuy > xAsks.length) continue;
            final cash =
                sum(xAsks, xBuy) + sum(saltAsks, finalCrafts) + water * made;
            final net =
                sale(pBids, finalCrafts * pYield ~/ 10) +
                sale(aBids, amount - aPer * made);
            best = max(best, net - cash - baseline);
          }
        }
        List<List<int>> rows(List<int> prices) => [
          for (final p in prices) [p, 1],
        ];
        final input = _input(
          amount,
          {
            'X': _craft([
              {'Alias': aPer},
              {'water': 1},
            ], xYield / 10),
            'P': _craft([
              {'X': xPer},
              {'salt': 1},
            ], pYield / 10),
            'unrelated': _craft([
              {'water': 1},
            ]),
          },
          {
            '9': [
              [
                [1, 1000],
              ],
              rows(aBids),
            ],
            'X': [rows(xAsks), []],
            'salt': [rows(saltAsks), []],
            'P': [[], rows(pBids)],
            'unrelated': [
              [],
              [
                [100000, 1000],
              ],
            ],
          },
          ids: {'A': '9', 'Alias': '9'},
          rate: rate,
          vendors: {'water': water},
        );
        final plans = _plans(input);
        expect(plans.where((p) => p.name == 'unrelated'), isEmpty);
        final crafted = plans.where((p) => p.name == 'P');
        expect(
          crafted.singleOrNull?.profit ?? 0,
          best,
          reason:
              'Case $i. A $amount, $aBids, X $aPer $xYield $xAsks, salt $saltAsks, water $water, P $xPer $pYield $pBids, rate $rate',
        );
      }
    },
  );
}
