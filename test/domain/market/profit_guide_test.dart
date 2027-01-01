import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/domain/market/market_batch.dart';
import 'package:bdo_craft_planner_flutter/domain/market/profit_guide.dart';
import 'package:bdo_craft_planner_flutter/domain/market/verified_profit_guide.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/mastery_yields.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

ProfitGuideRecipe recipe(List<Map<String, int>> inputs, [double yield = 1]) =>
    ProfitGuideRecipe(slots: inputs, yieldRate: yield, method: 'Heating');

const cotton = "Enlightened One's Cotton Fabric";
const iron = 'Iron Ingot';

List<ProfitGuidePlan> run(
  Map<String, ProfitGuideRecipe> catalog,
  Map books, {
  Map<String, String> ids = const {},
  Map<String, int> vendors = const {},
  Set<String> gatherable = const {},
  Set<String> excluded = const {},
  bool gathering = false,
  int rate = 85475,
  int depth = 2,
  Set<String>? targets,
  int gatherLimit = profitGuideGatherLimit,
}) => findProfitGuides(
  ProfitGuideInput(
    catalog: catalog,
    ids: ids,
    vendors: vendors,
    books: books,
    rate: rate,
    depth: depth,
    gatherable: gatherable,
    excluded: excluded,
    source: gathering ? ProfitGuideSource.any : ProfitGuideSource.buy,
    targets: targets,
    gatherLimit: gatherLimit,
  ),
);

void audit(ProfitGuidePlan p) {
  final q = <String, int>{};
  for (final b in p.buys) {
    q[b.name] = (q[b.name] ?? 0) + b.quantity;
  }
  for (final g in p.gathers) {
    q[g.name] = (q[g.name] ?? 0) + g.quantity;
  }
  for (final s in p.steps) {
    if (s.batches.isNotEmpty) {
      expect(s.batches.length, greaterThan(1));
      expect(s.batches.fold<int>(0, (n, b) => n + b.crafts), s.crafts);
      final merged = <String, int>{};
      for (final batch in s.batches) {
        for (final entry in batch.inputs.entries) {
          expect(entry.value % batch.crafts, 0);
          merged.update(
            entry.key,
            (old) => old + entry.value,
            ifAbsent: () => entry.value,
          );
        }
      }
      expect(merged, s.inputs);
    }
    for (final i in s.inputs.entries) {
      final stock = q[i.key] ?? 0;
      expect(stock, greaterThanOrEqualTo(i.value), reason: i.key);
      q[i.key] = stock - i.value;
    }
    q[s.name] = (q[s.name] ?? 0) + s.produced;
  }
  q[p.name] = q[p.name]! - p.sold;
  q.removeWhere((k, v) => v == 0);
  expect(q, p.surplus);
  expect(p.cost, p.steps.fold<int>(0, (n, s) => n + s.cost));
  expect(p.cost, p.buys.fold<int>(0, (n, b) => n + b.cost));
  expect(p.profit, greaterThan(0));
  final json = jsonEncode(p.toJson());
  expect(jsonEncode(ProfitGuidePlan.fromJson(jsonDecode(json))), json);
}

void main() {
  test(
    'Fewer steps reuses verified buy candidates and preserves the ranking',
    () {
      ProfitGuideInput input({
        int price = 190,
        int stock = 10,
        bool gather = false,
      }) => ProfitGuideInput(
        catalog: {
          'Finished': recipe([
            {'Part': 1},
          ]),
          'Part': recipe([
            {'Raw': 1},
          ]),
        },
        ids: const {},
        vendors: const {},
        books: {
          'Finished': [
            [],
            [
              [1000, 10],
            ],
          ],
          'Part': [
            [
              [price, stock],
            ],
            [],
          ],
          'Raw': [
            [
              [100, 10],
            ],
            [],
          ],
        },
        source: gather ? ProfitGuideSource.any : ProfitGuideSource.buy,
        gatherable: gather ? const {'Raw'} : const {},
        rate: 100000,
      );
      final data = input();
      final result = verifiedGuideChoices(data).single;
      expect(result.best.toJson(), verifiedProfitGuides(data).single.toJson());
      expect(result.best.totalCrafts, 20);
      expect(result.best.gainOverOrders, 9000);
      final shorter = result.fewer!;
      expect(shorter.totalCrafts, 10);
      expect(shorter.gainOverOrders, 8100);
      expect(shorter.sold, result.best.sold);
      expect(shorter.buys.single.name, 'Part');
      expect(ProfitGuideVerifier(data).accepts(shorter), isTrue);
      expect(verifiedGuideChoices(input(price: 191)).single.fewer, isNull);
      expect(verifiedGuideChoices(input(stock: 9)).single.fewer, isNull);
      expect(verifiedGuideChoices(input(gather: true)).single.fewer, isNull);
    },
  );

  test('Require at least one fewer step and a 20% craft reduction', () {
    ProfitGuidePlan path(List<int> counts) => ProfitGuidePlan(
      name: 'Target',
      sold: 100,
      gross: 10000,
      net: 8500,
      cost: 3000,
      minBid: 100,
      buys: const [],
      gathers: const [],
      surplus: const {},
      steps: [
        for (final n in counts)
          ProfitGuideStep('Target', 'Heating', n, n, 0, const {}),
      ],
    );
    final best = path([10, 10, 80]);
    expect(isSimplerGuide(best, path([80])), isTrue);
    expect(isSimplerGuide(best, path([81])), isFalse);
    expect(isSimplerGuide(best, path([1, 1, 1])), isFalse);
  });
  test('whole-unit estimates agree with buyer capacity at decimal edges', () {
    final y = alchemyExpectedOutput(300, 1, 4);
    expect(marketBatchOutput(600, y), 1581);
    expect(marketBatchCapacity(1580, y), 599);
    expect(marketBatchCapacity(62, 2.5), 25);
    expect(marketBatchCapacity(3, 3.33), 1);
    final plan = MarketBatchPlan.build([
      [
        const BatchIngredient('A', 1, [(1, 600)]),
      ],
    ], 600)!;
    expect(plan.bestCount(y, 85475, [(100, 1580)]), 599);
    for (final q in [1, 3, 2000, 1580, 1581, 100000000, 100000000000]) {
      for (final rate in [
        1.0,
        1.005,
        2.635,
        3.33,
        3.32999824,
        4.55333216,
        1000.0,
      ]) {
        final n = marketBatchCapacity(q, rate);
        expect(marketBatchOutput(n, rate), lessThanOrEqualTo(q));
        expect(marketBatchOutput(n + 1, rate), greaterThan(q));
      }
    }
  });
  test('dated EU reference routes for cotton, iron and mixed prices', () {
    final plans = run(
      {
        cotton: recipe([
          {'Cotton Fabric': 50},
          {'EXP Elixir': 50},
        ]),
        'Cotton Fabric': recipe([
          {'Cotton Yarn': 10},
        ], 2.5),
        'Cotton Yarn': recipe([
          {'Cotton Wool': 5},
        ], 2.5),
        iron: recipe([
          {'Melted Iron Shard': 10},
        ], 2.5),
        'Melted Iron Shard': recipe([
          {'Iron Ore': 5},
        ], 2.5),
      },
      {
        cotton: [
          [],
          [
            [6550000, 30],
            [6600000, 100],
          ],
        ],
        'Cotton Wool': [
          [
            [6200, 25570],
            [6150, 38828],
          ],
          [],
        ],
        'Cotton Fabric': [
          [
            [119000, 7239],
          ],
          [],
        ],
        'Cotton Yarn': [
          [
            [14200, 6],
            [15400, 479],
            [15500, 1132],
            [15900, 765],
            [16000, 12129],
          ],
          [],
        ],
        'EXP Elixir': [
          [
            [12600, 10000],
            [13000, 3],
          ],
          [],
        ],
        iron: [
          [],
          [
            [75000, 4557],
          ],
        ],
        'Iron Ore': [
          [
            [2880, 20000],
          ],
          [],
        ],
      },
    );
    expect(plans.map((p) => p.name), [cotton, iron]);
    final c = plans.first;
    expect(c.steps.map((s) => s.crafts), [10400, 2600, 130]);
    expect(c.steps.map((s) => s.produced), [26000, 6500, 130]);
    expect(c.sold, 130);
    expect(c.minBid, 6550000);
    expect(c.buys.firstWhere((b) => b.name == 'Cotton Wool').maxAsk, 6200);
    expect(c.cost, 402358600);
    expect(c.profit, 329734775);
    final i = plans.last;
    expect(i.steps.map((s) => s.crafts), [4000, 1000]);
    expect(i.buys.single.quantity, 20000);
    expect(i.sold, 2500);
    expect(i.profit, 102665625);
    for (final p in plans) {
      audit(p);
    }
  });
  test(
    'no buyers, unfunded routes, circular aliases and loss are rejected',
    () {
      expect(
        run(
          {
            'A': recipe([
              {'a': 1},
            ]),
            'B': recipe([
              {'X': 1},
            ]),
            'C': recipe([
              {'X': 1},
            ]),
            'D': recipe([
              {'missing': 1},
            ]),
          },
          {
            '1': [
              [
                [1, 10],
              ],
              [
                [10, 2],
              ],
            ],
            'B': [
              [
                [5, 3],
              ],
              [],
            ],
            'C': [
              [],
              [
                [2, 2],
              ],
            ],
            'D': [
              [],
              [
                [200, 2],
              ],
            ],
            'X': [
              [
                [2, 2],
              ],
              [],
            ],
          },
          ids: {'a': '1', 'A': '1'},
        ),
        isEmpty,
      );
    },
  );
  test(
    'aliases spend shared asks once, use NPC for remainder and keep bill exact',
    () {
      final p = run(
        {
          'Y': recipe([
            {'water': 1},
            {'Water': 2},
          ]),
        },
        {
          'Y': [
            [],
            [
              [50, 4],
            ],
          ],
          '7': [
            [
              [10, 40],
              [3, 4],
            ],
            [],
          ],
        },
        vendors: {'Water': 6},
        ids: {'water': '7', 'Water': '7'},
      ).single;
      expect(p.cost, 4 * 3 + 8 * 6);
      expect(p.buys.map((b) => (b.maxAsk, b.quantity, b.npc)), [
        (3, 4, false),
        (6, 8, true),
      ]);
      audit(p);
    },
  );
  test('whole grade alternatives preserve scarce mandatory supply', () {
    final p = run(
      {
        'Y': recipe([
          {'A': 1, 'B': 2},
          {'A': 1},
        ]),
      },
      {
        'Y': [
          [],
          [
            [30, 5],
          ],
        ],
        'A': [
          [
            [1, 2],
          ],
          [],
        ],
        'B': [
          [
            [2, 8],
          ],
          [],
        ],
      },
    ).single;
    expect(p.crafts, 2);
    expect(p.cost, 10);
    audit(p);
  });
  test('mixed grade batches change only at complete craft boundaries', () {
    final p = run(
      {
        'X': recipe([
          {'grain': 2, 'big': 1},
          {'leaf': 3, 'special': 2},
        ]),
      },
      {
        'X': [
          [],
          [
            [150, 5],
          ],
        ],
        'grain': [
          [
            [1, 3],
            [2, 3],
          ],
          [],
        ],
        'big': [
          [
            [5, 2],
          ],
          [],
        ],
        'leaf': [
          [
            [1, 6],
          ],
          [],
        ],
        'special': [
          [
            [5, 6],
          ],
          [],
        ],
      },
    ).single;
    expect(p.steps.single.batches.map((b) => b.crafts), [2, 1, 2]);
    expect(p.steps.single.batches.map((b) => b.inputs), [
      {'grain': 4, 'leaf': 6},
      {'grain': 2, 'special': 2},
      {'big': 2, 'special': 4},
    ]);
    audit(p);
  });
  test('bid capacity bounds sales and surplus is never paid for', () {
    final p = run(
      {
        'X': recipe([
          {'A': 1},
        ], 2.5),
      },
      {
        'A': [
          [
            [1, 10],
          ],
          [],
        ],
        'X': [
          [],
          [
            [100, 3],
          ],
        ],
      },
    ).single;
    expect((p.crafts, p.produced, p.sold, p.gross), (2, 5, 3, 300));
    expect(p.surplus, {'X': 2});
    audit(p);
  });
  test('a common precursor cannot draw its quoted stock twice', () {
    final p = run(
      {
        'A': recipe([
          {'X': 1},
          {'Y': 1},
        ]),
        'X': recipe([
          {'ore': 1},
        ]),
        'Y': recipe([
          {'Ore': 2},
        ]),
      },
      {
        'A': [
          [],
          [
            [100, 1000],
          ],
        ],
        '17': [
          [
            [2, 201],
          ],
          [],
        ],
      },
      ids: {'ore': '17', 'Ore': '17'},
    ).single;
    expect(p.crafts, 67);
    expect(p.buys.single.quantity, 201);
    audit(p);
  });
  test(
    'gathering opt-in caps physical stock and values only executable sales',
    () {
      final cat = {
        'A': recipe([
          {'Leaf': 1},
          {'Water': 1},
        ]),
      };
      final book = {
        'A': [
          [],
          [
            [150, 10],
          ],
        ],
        '5': [
          [
            [50, 4],
          ],
          [
            [30, 2],
            [20, 1],
          ],
        ],
      };
      const ids = {'Leaf': '5', 'Alias': '5'};
      ProfitGuidePlan quote(bool on, Set<String> excluded, int cap) => run(
        cat,
        book,
        ids: ids,
        vendors: {'Water': 10},
        gatherable: {'Alias', 'Water'},
        gathering: on,
        excluded: excluded,
        gatherLimit: cap,
      ).single;
      final cash = quote(false, {}, 3);
      expect(cash.gathers, isEmpty);
      expect(cash.sold, 4);
      final opt = quote(true, {}, 3);
      expect(opt.sold, 7);
      expect(opt.gathers.single.quantity, 3);
      expect(opt.gathers.single.name, 'Alias');
      expect(opt.gatherValue, 68);
      expect(opt.valuedProfit, opt.profit - 68);
      expect(opt.cost, 270);
      final unknown = quote(true, {}, 4);
      expect(unknown.valuedProfit, isNull);
      expect(unknown.gathers.single.partialQuantity, 3);
      expect(unknown.gathers.single.partialSale, 68);
      expect(unknown.gainOverOrders, unknown.profit - 68);
      final disabled = quote(true, {'Leaf'}, 3);
      expect(disabled.toJson(), cash.toJson());
      for (final p in [cash, opt, unknown, disabled]) {
        audit(p);
      }
    },
  );

  test('partial demand can make an NPC substitute beat a gathered item', () {
    for (final count in [1, 2, 500]) {
      final winner = run(
        {
          'P': recipe([
            {'A': 2, 'B': 1},
            {'C': 1},
          ]),
        },
        {
          'P': [
            [],
            [
              [100, count],
            ],
          ],
          'A': [
            [],
            [
              [120, count == 500 ? count : 1],
            ],
          ],
        },
        vendors: {'B': 10},
        gatherable: {'A', 'C'},
        gathering: true,
        rate: 100000,
      ).single;
      expect(winner.gainOverOrders, 90 * count);
      expect(winner.buys.single.name, 'B');
      expect(winner.gathers.single.name, 'C');
    }
  });

  test('selling gathered inputs instead can beat the crafted product', () {
    final catalog = {
      'meal': recipe([
        {'leaf': 2},
      ]),
    };
    final books = {
      'leaf': [
        [],
        [
          [60, 2],
        ],
      ],
      'meal': [
        [],
        [
          [100, 1],
        ],
      ],
    };
    expect(run(catalog, books, gathering: true, gatherable: {'leaf'}), isEmpty);
    books['leaf'] = [
      [
        [40, 2],
      ],
      [
        [60, 2],
      ],
    ];
    final route = run(
      catalog,
      books,
      gathering: true,
      gatherable: {'leaf'},
    ).single;
    expect(route.gathers, isEmpty);
    expect(route.profit, 5);
  });

  final file = Platform.environment['BSL_PROFIT_BOOK'];
  if (file != null) {
    test('independent local snapshot, no fetching or user saves', () {
      final f = jsonDecode(File(file).readAsStringSync()) as Map;
      final entries = (f['catalog'] as Map).cast<String, Map>();
      final prices = (f['books'] as Map).cast<String, List>();
      final catalog = {
        for (final e in entries.entries)
          e.key: ProfitGuideRecipe(
            slots: [
              for (final s in e.value['slots'] as List)
                Map<String, int>.from(s as Map),
            ],
            yieldRate: (e.value['yield'] as num).toDouble(),
            method: e.value['method'] as String? ?? '',
          ),
      };
      final watch = Stopwatch()..start();
      final results = run(
        catalog,
        prices,
        ids: Map<String, String>.from(f['ids'] as Map),
        vendors: Map<String, int>.from(f['vendors'] as Map),
        rate: f['rate'] as int,
      );
      watch.stop();
      for (final plan in results) {
        audit(plan);
      }
      final net = {for (final p in results) p.name: p.profit};
      final oracle = File(
        file.replaceFirst(RegExp(r'\.json$'), '-chains.json'),
      );
      if (oracle.existsSync()) {
        final plans = (jsonDecode(oracle.readAsStringSync()) as List)
            .cast<Map>();
        final optimal = <String, int>{};
        for (final row in plans) {
          final n = row['name'] as String, p = row['profit'] as int;
          if ((optimal[n] ?? 0) < p) optimal[n] = p;
        }
        final differences = {
          for (final n in {...optimal.keys, ...net.keys})
            if (optimal[n] != net[n]) n: (optimal[n], net[n]),
        };
        debugPrint(
          'Reference quote time ${watch.elapsedMilliseconds} ms, ${results.length} plans. Oracle differences: $differences',
        );
        expect(net, optimal);
      }
    });
  }
}
