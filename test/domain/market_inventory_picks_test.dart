import 'package:bdo_craft_planner_flutter/domain/market/market_inventory_picks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('switches grain when the next listed units cost more', () {
    final planner = InventoryPickPlanner(
      recipes: {
        'Dish': [
          const PickFormula(1, [
            {'Oil': 1},
            {'Wheat': 1, 'Corn': 1},
          ]),
        ],
      },
      vendor: (_) => null,
      netSale: (name) => {'Oil': 1.0, 'Dish': 16.0}[name],
      offers: (name) => switch (name) {
        'Wheat' => [(price: 1.0, stock: 2), (price: 20.0, stock: 8)],
        'Corn' => [(price: 3.0, stock: 10)],
        _ => [],
      },
    );
    final pick = planner
        .allocate({'Oil': 10}, {'Dish': const PickDemand(10, 0, 10)})
        .single;
    expect(pick.crafts, 10);
    expect(pick.used, {'Oil': 10});
    expect(pick.marketBuy, {'Wheat': 2, 'Corn': 8});
    expect(pick.silver, 124);
  });

  test('prices the complete quantity of each substitute per craft', () {
    final planner = InventoryPickPlanner(
      recipes: {
        'Dish': [
          const PickFormula(1, [
            {'Oil': 1},
            {'Wheat': 3, 'Special Corn': 1},
          ]),
        ],
      },
      vendor: (_) => null,
      netSale: (name) => {'Oil': 1.0, 'Dish': 16.0}[name],
      offers: (name) => switch (name) {
        'Wheat' => [(price: 1.0, stock: 4), (price: 10.0, stock: 12)],
        'Special Corn' => [(price: 9.0, stock: 4)],
        _ => [],
      },
    );
    final pick = planner.allocate(
      {'Oil': 3},
      {'Dish': const PickDemand(3, 0, 3)},
    ).single;
    expect(pick.marketBuy, {'Wheat': 3, 'Special Corn': 2});
    expect(pick.silver, 24);
  });

  test('reserves cheap wheat for a recipe that cannot use corn', () {
    final planner = InventoryPickPlanner(
      recipes: {
        'Meal': [
          const PickFormula(1, [
            {'Oil': 1},
            {'Wheat': 1, 'Corn': 2},
          ]),
        ],
        'Oil product': [
          const PickFormula(1, [
            {'Oil': 1},
            {'Wheat': 2},
          ]),
        ],
      },
      vendor: (_) => null,
      netSale: (name) => {
        'Oil': 1.0,
        'Wheat': 4.0,
        'Corn': 5.0,
        'Meal': 16.0,
        'Oil product': 15.0,
      }[name],
      offers: (name) => switch (name) {
        'Wheat' => [(price: 1.0, stock: 3), (price: 20.0, stock: 24)],
        'Corn' => [(price: 3.0, stock: 8), (price: 10.0, stock: 14)],
        _ => [],
      },
    );
    final plan = planner.allocate(
      {'Oil': 6, 'Corn': 4},
      {
        'Meal': const PickDemand(2, 0, 2),
        'Oil product': const PickDemand(4, 0, 4),
      },
    );
    final crafts = {for (final p in plan.where((p) => p.crafts > 0)) p.name: p};
    expect(crafts['Meal']!.marketBuy, {'Wheat': 1, 'Corn': 2});
    expect(crafts['Oil product']!.marketBuy, {'Wheat': 2});
    expect(crafts.values.fold(0.0, (s, p) => s + p.silver), 35);
  });

  test(
    'shares Trace across five recipes and purchases only the profitable reagent tiers',
    () {
      // All feasible integer batch sizes and all make/buy splits give a maximum
      // of 255 above selling the holdings in this five-recipe market.
      const parts = [
        (1, 0, 1, 4, 23),
        (2, 0, 1, 5, 26),
        (1, 0, 1, 2, 23),
        (0, 1, 0, 2, 47),
        (0, 2, 0, 5, 10),
      ];
      final owned = {'Trace': 21.0, 'Oil': 11.0};
      final planner = InventoryPickPlanner(
        recipes: {
          'Reagent': [
            const PickFormula(1, [
              {'Trace': 3},
            ]),
          ],
          for (final (i, p) in parts.indexed)
            'Product $i': [
              PickFormula(1, [
                if (p.$1 > 0) {'Oil': p.$1.toDouble()},
                if (p.$2 > 0) {'Trace': p.$2.toDouble()},
                if (p.$3 > 0) {'Reagent': p.$3.toDouble()},
              ]),
            ],
        },
        vendor: (name) => name == 'Reagent' ? 7 : null,
        netSale: (name) => {
          'Trace': 2.0,
          'Oil': 1.0,
          for (final (i, p) in parts.indexed) 'Product $i': p.$5.toDouble(),
        }[name],
        offers: (name) => name == 'Reagent'
            ? [(price: 5.0, stock: 3), (price: 10.0, stock: 3)]
            : [],
      );
      final result = planner.allocate(owned, {
        'Trace': const PickDemand(100, 0, 100),
        'Oil': const PickDemand(100, 0, 100),
        for (final (i, p) in parts.indexed)
          'Product $i': PickDemand(p.$4.toDouble(), 0, p.$4),
      });
      final crafts = result.where((p) => p.crafts > 0);
      expect(crafts.fold(0.0, (s, p) => s + p.silver), 255);
      for (final holding in pickHoldings(owned, result)) {
        expect(holding.craft + holding.sell, lessThanOrEqualTo(holding.owned));
      }
    },
  );
  test('substitute order follows the holdings of each allocation', () {
    final planner = InventoryPickPlanner(
      recipes: {
        'Dish': [
          PickFormula(1, [
            {'Grain A': 1, 'Grain B': 1},
            {'Water': 1},
          ]),
        ],
      },
      vendor: (name) => name == 'Water' ? 1 : null,
      netSale: (name) => {'Dish': 100.0, 'Grain B': 15.0, 'Water': 1.0}[name],
      offers: (name) => name == 'Grain A' ? [(price: 5.0, stock: 100)] : [],
    );
    final demand = {'Dish': const PickDemand(100, 0, 100)};
    final first = planner.allocate({'Water': 2}, demand).single;
    expect(first.marketBuy, {'Grain A': 2});
    expect(first.silver, 188);
    final second = planner.allocate({'Grain B': 2}, demand).single;
    expect(second.used, {'Grain B': 2});
    expect(second.marketBuy, isEmpty);
    expect(second.silver, 168);
  });
  test(
    'accounts for every holding including split stacks and unused items',
    () {
      final holdings = {
        'Wheat': 20.0,
        'Bread': 2.0,
        'Stone': 3.0,
        'Half': 0.5,
        'Empty': 0.0,
      };
      final picks = [
        InventoryPick(
          'Bread',
          18,
          6,
          {'Wheat': 4},
          {'Sugar': 10},
          10,
          marketBuy: {'Water': 4},
        ),
        InventoryPick('Flour', 3, 1, {'Wheat': 5}, {}, 12),
        InventoryPick('Wheat', 6, 0, {}, {}, 9),
        InventoryPick('Bread', 1, 0, {}, {}, 4),
      ];
      expect(pickHoldings(holdings, picks), [
        (name: 'Bread', owned: 2.0, craft: 0.0, sell: 1, left: 1.0),
        (name: 'Half', owned: 0.5, craft: 0.0, sell: 0, left: 0.5),
        (name: 'Stone', owned: 3.0, craft: 0.0, sell: 0, left: 3.0),
        (name: 'Wheat', owned: 20.0, craft: 9.0, sell: 6, left: 5.0),
      ]);
    },
  );
  test(
    'supply ceiling includes substitutions, nested recipes and unknown stock',
    () {
      const grind = PickFormula(2, [
        {'Grain': 5, 'Corn': 5},
      ]);
      const make = PickFormula(1, [
        {'Flour': 4},
        {'Water': 1},
      ]);
      final stock = <String, double>{
        'Grain': 5,
        'Corn': 5,
        'Water': double.infinity,
      };
      double capacity() => PickSupplyCeiling({
        'Flour': [grind],
      }, (name) => stock[name] ?? 0).runs(make);
      expect(capacity(), 1);
      stock['Grain'] = 0;
      expect(capacity(), lessThan(1));
      stock['Grain'] = double.infinity;
      expect(capacity(), double.infinity);
    },
  );

  test(
    'recipe bounds respect whole alternatives, nested yields and missing supplies',
    () {
      const mill = PickFormula(2.5, [
        {'Wheat': 5, 'Corn': 5},
      ]);
      const bread = PickFormula(1, [
        {'Flour': 5},
        {'Salt': 1},
      ]);
      final recipes = {
        'Flour': [mill],
        'Bread': [bread],
      };
      final stock = {'Wheat': 4.0, 'Corn': 4.0, 'Salt': 1.0};
      PickSupplyCeiling supply() =>
          PickSupplyCeiling(recipes, (n) => stock[n] ?? 0);
      expect(supply().runs(mill), 0);
      stock['Corn'] = 5;
      expect(supply().units('Flour'), 2);
      stock['Wheat'] = 5;
      expect(supply().units('Flour'), 5);
      expect(supply().runs(bread), 1);
      stock['Salt'] = 0;
      final coverage = PickInventoryCoverage(
        {'Wheat': 5},
        recipes,
        supply: supply(),
      );
      expect(coverage.runs(bread), 0);
    },
  );

  test(
    'a losing intermediate can make a profitable finish with a cheaper substitute',
    () {
      const intermediate = PickFormula(2, [
        {'Grain': 5, 'Corn': 3},
      ]);
      const finish = PickFormula(1, [
        {'Flour': 2},
        {'Salt': 1},
      ]);
      final floor = PickCostFloor(
        {
          'Meal': [finish],
          'Flour': [intermediate],
        },
        (name) =>
            {'Grain': 50.0, 'Corn': 2.0, 'Salt': 1.0}[name] ?? double.infinity,
      );
      expect(floor.perUnit(intermediate), 3);
      expect(floor.exceeds(intermediate, 2), isTrue);
      expect(floor.perUnit(finish), 7);
      expect(floor.exceeds(finish, 8), isFalse);
    },
  );

  const room = PickDemand(100, 0, 100);
  PickFormula recipe(Map<String, double> items, {double output = 1}) =>
      PickFormula(output, [
        for (final e in items.entries) {e.key: e.value},
      ]);
  List<InventoryPick> plan({
    required Map<String, List<PickFormula>> recipes,
    required Map<String, double> owned,
    required Map<String, double> sales,
    Map<String, double> vendors = const {},
    Map<String, List<PickOffer>> offers = const {},
    Map<String, PickDemand>? demand,
  }) => calculateInventoryPicks((
    recipes: recipes,
    owned: owned,
    sales: sales,
    offers: offers,
    vendors: vendors,
    demand:
        demand ??
        {
          for (final k in {...recipes.keys, ...owned.keys}) k: room,
        },
  ));

  test(
    'a preorder check can be skipped only when all reachable output fits',
    () {
      final flour = recipe({'Grain': 2}, output: 2.5);
      final bread = PickFormula(2, [
        {'Flour': 2, 'Grain': 3},
      ]);
      final coverage = PickInventoryCoverage(
        {'Grain': 5, 'Bread': 3},
        {
          'Bread': [bread],
          'Flour': [flour],
          'Loop': [
            recipe({'Loop': 1}),
          ],
        },
      );
      expect(coverage.demandCoversSupply('Grain', 5), isTrue);
      expect(coverage.demandCoversSupply('Grain', 4), isFalse);
      expect(coverage.demandCoversSupply('Flour', 6), isFalse);
      expect(coverage.demandCoversSupply('Flour', 8), isTrue);
      expect(coverage.demandCoversSupply('Bread', 10), isFalse);
      expect(coverage.demandCoversSupply('Bread', 20), isTrue);
      expect(coverage.demandCoversSupply('Loop', 1000000), isFalse);
    },
  );

  test(
    'sale budget respects competition, recorded zero days, and executable preorders',
    () {
      expect(
        PickDemand.read([10, 10, 10, 10, null, null, null], 7, 0)!.limit,
        3,
      );
      expect(PickDemand.read([10, 10, 10, 10], 30, 0)!.limit, 0);
      expect(PickDemand.read([10, 10, 10, 10], 30, 3)!.limit, 3);
      expect(PickDemand.read([20, 0, 0, 0], 3, 0)!.limit, 2);
      expect(PickDemand.read([0, 0, 0, 0], 0, 200)!.limit, 0);
      expect(PickDemand.read([300, 0, null], 0, 0), isNull);
      expect(PickDemand.dailyAverage([300, 0, null]), isNull);
      expect(PickDemand.read([1, 0, 0, 0], 0, 200)!.limit, 0);
      expect(PickDemand.read([4, 0, 0, 0], 0, 200)!.limit, 200);
      expect(PickDemand.read([300, 0, 0, 0], null, 0), isNull);
    },
  );

  test(
    'only surplus can be sold after two craft chains reserve the same holding',
    () {
      const trace = 'Trace of Nature', draught = 'Harmony Draught - Edania';
      List<InventoryPick> calculate(double owned) => plan(
        recipes: {
          draught: [
            recipe({'Intermediate': 2}),
          ],
          'Other craft': [
            recipe({trace: 1}),
          ],
          'Intermediate': [
            recipe({trace: 3, 'Catalyst': 1}),
          ],
        },
        owned: {trace: owned, 'Unused': 4},
        offers: {
          'Catalyst': [(price: 2, stock: 100)],
        },
        sales: {trace: 5, draught: 100, 'Other craft': 30, 'Unused': 3},
        demand: {
          trace: room,
          draught: const PickDemand(2, 0, 2),
          'Other craft': const PickDemand(3, 0, 3),
          'Unused': room,
        },
      );
      final picks = calculate(142);
      final edania = picks.singleWhere((p) => p.name == draught);
      expect(edania.used, {trace: 12});
      expect(edania.marketBuy, {'Catalyst': 4});
      final sale = picks.singleWhere((p) => p.name == trace);
      expect(sale.keptForCrafts, 15);
      expect(sale.units, 100); // Sale demand is lower than the 127 left over.
      expect(sale.silver, 500);
      expect(picks.singleWhere((p) => p.name == 'Unused').keptForCrafts, 0);
      expect(calculate(18).singleWhere((p) => p.name == trace).units, 3);
      expect(calculate(15).where((p) => p.name == trace), isEmpty);
    },
  );

  test('finished stock fills demand until further preorders can be filled', () {
    final sales = [10, 10, 10, 10];
    final first = PickDemand.read(sales, 7, 0)!;
    expect(first.roomToCraft(2.5), 1);
    expect(first.roomToCraft(3), 0);
    expect(first.roomToCraft(8), 0);
    expect(PickDemand.read(sales, 7, 12)!.roomToCraft(8), 4);
  });

  test('compare buying missing stock with after-tax sale of owned inputs', () {
    final recipes = {
      'Meal': [
        recipe({'Grain': 5, 'Salt': 1}),
      ],
    };
    List<InventoryPick> run(double output, int stock) => plan(
      recipes: recipes,
      owned: {'Grain': 3},
      sales: {'Meal': output, 'Grain': 7},
      vendors: {'Salt': 2},
      offers: {
        'Grain': [(price: 10, stock: stock)],
      },
    );
    final p = run(60, 5).single;
    expect(p.used, {'Grain': 3});
    expect(p.marketBuy, {'Grain': 2});
    expect(p.buy, {'Salt': 1});
    expect(p.cost, 22);
    expect(p.materialValue, 21);
    expect(p.silver, 17);
    expect(run(40, 5).single.name, 'Grain');
    expect(run(60, 1).single.name, 'Grain');
    expect(run(60, 0).single.silver, 21);
  });
  test(
    'nested shortages still allow a partially bought intermediate and its surplus',
    () {
      final picks = plan(
        recipes: {
          'Meal': [
            recipe({'Box': 1, 'Wrap': 1, 'Herb': 1}),
          ],
          'Box': [
            recipe({'Sheet': 1}),
          ],
          'Wrap': [
            recipe({'Sheet': 2}),
          ],
          'Sheet': [
            recipe({'Fibre': 1}, output: 3),
          ],
        },
        owned: {'Herb': 9},
        sales: {'Meal': 100, 'Herb': 1},
        offers: {
          'Fibre': [(price: 4, stock: 2)],
          'Sheet': [(price: 8, stock: 3)],
        },
      );
      final meal = picks.firstWhere((p) => p.name == 'Meal');
      expect(meal.crafts, 3);
      expect(meal.marketBuy, {'Fibre': 2, 'Sheet': 3});
      expect(meal.silver, 265);
    },
  );

  test('shares purchase levels and inventory across recommendations', () {
    final recipes = {
      'A': [
        recipe({'X': 1, 'Glue': 1}),
      ],
      'B': [
        recipe({'Y': 1, 'Glue': 1}),
      ],
    };
    final picks = plan(
      recipes: recipes,
      owned: {'X': 2, 'Y': 2},
      sales: {'A': 50, 'B': 40, 'X': 1, 'Y': 1},
      offers: {
        'Glue': [(price: 20, stock: 2), (price: 10, stock: 1)],
      },
    );
    final a = picks.firstWhere((p) => p.name == 'A'),
        b = picks.firstWhere((p) => p.name == 'B');
    expect(a.cost, 30);
    expect(b.cost, 20);
    expect(a.units, 2);
    expect(b.units, 1);
    expect(picks.last.name, 'Y');
    expect(picks.last.units, 1);
  });
  test(
    'spends ten Trace on two better batches despite equal ranking orders',
    () {
      final picks = plan(
        owned: {'Trace': 10},
        sales: {'Trace': 100, 'A': 9600, 'B': 7500, 'C': 7500},
        recipes: {
          'A': [
            recipe({'Trace': 6}),
          ],
          'B': [
            recipe({'Trace': 5}),
          ],
          'C': [
            recipe({'Trace': 5}),
          ],
        },
        demand: {
          for (final name in ['A', 'B', 'C']) name: const PickDemand(1, 0, 1),
          'Trace': room,
        },
      );
      expect(picks.map((p) => p.name), ['B', 'C']);
      expect(picks.fold(0.0, (v, p) => v + p.silver), 14000);
    },
  );

  test('a cheaper vendor purchase can preserve a saleable holding', () {
    final picks = plan(
      owned: {'Ore': 1, 'Salt': 1},
      vendors: {'Salt': 2},
      sales: {'Ore': 10, 'Salt': 20, 'Ingot': 60},
      recipes: {
        'Ingot': [
          recipe({'Ore': 1, 'Salt': 1}),
        ],
      },
    );
    final craft = picks.first;
    expect(craft.used, {'Ore': 1});
    expect(craft.buy, {'Salt': 1});
    expect(craft.silver, 48);
    expect(picks.last.name, 'Salt');
    expect(picks.last.units, 1);
  });

  test(
    'compares alternate purchases with reserving raw inputs for a second craft',
    () {
      final picks = plan(
        owned: {'Trace': 1, 'Oil': 1},
        sales: {'Trace': 1, 'Oil': 1, 'Perfume': 100, 'Elixir': 60},
        offers: {
          'Reagent': [(price: 15, stock: 1)],
        },
        recipes: {
          'Reagent': [
            recipe({'Trace': 1}),
          ],
          'Perfume': [
            recipe({'Reagent': 1, 'Oil': 1}),
          ],
          'Elixir': [
            recipe({'Trace': 1}),
          ],
        },
        demand: {
          for (final name in ['Perfume', 'Elixir'])
            name: const PickDemand(1, 0, 1),
        },
      );
      expect(picks.first.marketBuy, {'Reagent': 1});
      expect(picks.last.used, {'Trace': 1});
      expect(picks.fold(0.0, (v, p) => v + p.silver), 143);
    },
  );

  test(
    'small mixed inventories match exhaustive batch and shared listing arithmetic',
    () {
      // Enumerate all triples independently of the production route generator.
      // Every craft has one or two owned inputs and a purchased catalyst.
      for (var seed = 0; seed < 256; seed++) {
        final stockX = 1 + seed % 9, stockY = 1 + (seed ~/ 3) % 8;
        final specs = [
          (x: 1 + seed % 3, y: 0, sale: 12 + seed % 21, cap: 1 + seed % 4),
          (
            x: 0,
            y: 1 + (seed ~/ 4) % 3,
            sale: 14 + seed % 13,
            cap: 1 + (seed ~/ 5) % 4,
          ),
          (
            x: 1,
            y: 1 + (seed ~/ 7) % 2,
            sale: 22 + seed % 17,
            cap: 1 + (seed ~/ 6) % 4,
          ),
        ];
        final names = ['A', 'B', 'C'];
        final cheap = seed % 4, dear = 1 + seed % 6;
        final inputs = {'X': stockX.toDouble(), 'Y': stockY.toDouble()};
        final picks = plan(
          owned: inputs,
          sales: {
            'X': 3,
            'Y': 4,
            for (var i = 0; i < 3; i++) names[i]: specs[i].sale.toDouble(),
          },
          offers: {
            'Catalyst': [(price: 5, stock: cheap), (price: 13, stock: dear)],
          },
          demand: {
            'X': room,
            'Y': room,
            for (var i = 0; i < 3; i++)
              names[i]: PickDemand(10, 0, specs[i].cap),
          },
          recipes: {
            for (var i = 0; i < 3; i++)
              names[i]: [
                recipe({
                  if (specs[i].x > 0) 'X': specs[i].x.toDouble(),
                  if (specs[i].y > 0) 'Y': specs[i].y.toDouble(),
                  'Catalyst': 1,
                }),
              ],
          },
        );
        int optimum = 0;
        for (var a = 0; a <= specs[0].cap; a++) {
          for (var b = 0; b <= specs[1].cap; b++) {
            for (var c = 0; c <= specs[2].cap; c++) {
              final qty = a + b + c,
                  x = a * specs[0].x + c,
                  y = b * specs[1].y + c * specs[2].y;
              if (x > stockX || y > stockY || qty > cheap + dear) continue;
              final spend =
                  qty.clamp(0, cheap) * 5 + (qty - cheap).clamp(0, dear) * 13;
              final gain =
                  a * specs[0].sale +
                  b * specs[1].sale +
                  c * specs[2].sale -
                  x * 3 -
                  y * 4 -
                  spend;
              if (gain > optimum) optimum = gain;
            }
          }
        }
        final crafts = picks.where((p) => p.crafts > 0);
        expect(
          crafts.fold(0.0, (v, p) => v + p.silver),
          optimum,
          reason: 'inventory $seed',
        );
        for (final row in pickHoldings(inputs, picks)) {
          expect(
            row.craft + row.sell + row.left,
            row.owned,
            reason: 'inventory $seed',
          );
        }
      }
    },
  );

  test(
    'two winning crafts switch to the shop after the cheap listing sells out',
    () {
      final picks = plan(
        owned: {'Trace': 10},
        vendors: {'Glue': 12},
        sales: {'Trace': 1, 'A': 108, 'B': 80, 'C': 80},
        offers: {
          'Glue': [(price: 5, stock: 1), (price: 18, stock: 1)],
        },
        demand: {
          for (final name in ['A', 'B', 'C']) name: const PickDemand(1, 0, 1),
        },
        recipes: {
          for (final name in ['A', 'B', 'C'])
            name: [
              recipe({'Trace': name == 'A' ? 6 : 5, 'Glue': 1}),
            ],
        },
      );
      expect(picks.map((p) => p.name).toSet(), {'B', 'C'});
      expect(picks.fold(0.0, (n, p) => n + (p.marketBuy['Glue'] ?? 0)), 1);
      expect(picks.fold(0.0, (n, p) => n + (p.buy['Glue'] ?? 0)), 1);
      expect(picks.fold(0.0, (n, p) => n + p.cost), 17);
      expect(picks.fold(0.0, (n, p) => n + p.silver), 133);
    },
  );

  test(
    'reserves part of the Trace and buys just one intermediate for the other batch',
    () {
      final picks = plan(
        owned: {'Trace': 6, 'Oil': 5},
        sales: {'Trace': 2, 'Oil': 1, 'Perfume': 25, 'Elixir': 13},
        offers: {
          'Reagent': [(price: 11, stock: 1), (price: 24, stock: 2)],
        },
        demand: {
          'Perfume': const PickDemand(3, 0, 3),
          'Elixir': const PickDemand(5, 0, 5),
        },
        recipes: {
          'Reagent': [
            recipe({'Trace': 1}),
          ],
          'Perfume': [
            recipe({'Oil': 1, 'Reagent': 1}),
          ],
          'Elixir': [
            recipe({'Trace': 1}),
          ],
        },
      );
      final perfume = picks.firstWhere((p) => p.name == 'Perfume');
      final elixir = picks.firstWhere((p) => p.name == 'Elixir');
      expect(perfume.units, 3);
      expect(perfume.marketBuy, {'Reagent': 1});
      expect(perfume.intermediates['Reagent']?.units, 2);
      expect(elixir.used, {'Trace': 4});
      expect(perfume.silver + elixir.silver, 101);
    },
  );

  test('makes the cheap reagent and buys the rest at the better tier', () {
    final picks = plan(
      owned: {'Oil': 1},
      sales: {'Oil': 2, 'Perfume': 100},
      recipes: {
        'Reagent': [
          recipe({'Herb': 1}),
        ],
        'Perfume': [
          recipe({'Reagent': 3, 'Oil': 1}),
        ],
      },
      offers: {
        'Herb': [(price: 2, stock: 1), (price: 30, stock: 8)],
        'Reagent': [(price: 10, stock: 3)],
      },
    );
    final p = picks.single;
    expect(p.marketBuy, {'Herb': 1, 'Reagent': 2});
    expect(p.cost, 22);
    expect(p.silver, 76);
    expect(p.intermediates['Reagent'], (units: 1, value: 2.0));
    expect(p.saving, (name: 'Reagent', silver: 8.0));
  });

  test(
    'large shared stacks match every possible batch split with demand caps',
    () {
      for (var seed = 0; seed < 48; seed++) {
        final stock = 750 + seed * 3;
        final weights = [5 + seed % 5, 11 + seed % 4, 7 + seed % 6];
        final gains = [72 + seed % 13, 141 + seed % 19, 99 + seed % 11];
        final caps = [76 + seed % 11, 34 + seed % 13, 56 + seed % 31];
        final items = ['A', 'B', 'C'];
        final picks = plan(
          owned: {'Trace': stock.toDouble()},
          vendors: {'Water': 2},
          sales: {
            'Trace': 3,
            for (var i = 0; i < 3; i++)
              items[i]: (gains[i] + 3 * weights[i] + 2).toDouble(),
          },
          demand: {
            'Trace': room,
            for (var i = 0; i < 3; i++) items[i]: PickDemand(100, 0, caps[i]),
          },
          recipes: {
            for (var i = 0; i < 3; i++)
              items[i]: [
                recipe({'Trace': weights[i].toDouble(), 'Water': 1}),
              ],
          },
        );
        var best = 0;
        for (var a = 0; a <= caps[0]; a++) {
          for (var b = 0; b <= caps[1]; b++) {
            final left = stock - a * weights[0] - b * weights[1];
            if (left < 0) continue;
            final c = (left ~/ weights[2]).clamp(0, caps[2]);
            final gain = a * gains[0] + b * gains[1] + c * gains[2];
            if (gain > best) best = gain;
          }
        }
        final crafts = picks.where((p) => p.crafts > 0);
        expect(
          crafts.fold(0.0, (s, p) => s + p.silver),
          best,
          reason: 'large inventory $seed',
        );
        expect(crafts.every((p) => p.buy['Water'] == p.crafts), isTrue);
        for (final row in pickHoldings({'Trace': stock.toDouble()}, picks)) {
          expect(row.craft + row.sell + row.left, row.owned);
        }
      }
    },
  );

  test('two crafts can beat one competing craft for the same stock', () {
    final picks = plan(
      recipes: {
        'Together': [
          recipe({'X': 1, 'Y': 1}),
        ],
        'First': [
          recipe({'X': 1}),
        ],
        'Second': [
          recipe({'Y': 1}),
        ],
      },
      owned: {'X': 1, 'Y': 1},
      sales: {'X': 5, 'Y': 5, 'Together': 100, 'First': 65, 'Second': 65},
    );
    expect(picks.map((p) => p.name), ['First', 'Second']);
    expect(picks.fold<double>(0, (v, p) => v + p.silver), 120);
  });
  test(
    'compares buying a finished intermediate against expensive raw listings',
    () {
      final p = plan(
        recipes: {
          'Plank': [
            recipe({'Wood': 5}),
          ],
          'Desk': [
            recipe({'Plank': 2, 'Cloth': 1}),
          ],
        },
        owned: {'Cloth': 1},
        sales: {'Cloth': 4, 'Desk': 80},
        offers: {
          'Plank': [(price: 10, stock: 2)],
          'Wood': [(price: 1, stock: 1), (price: 100, stock: 12)],
        },
      ).first;
      expect(p.marketBuy, {'Plank': 2});
      expect(p.silver, 56);
    },
  );
  test('market price tiers can make a smaller batch more profitable', () {
    final p = plan(
      recipes: {
        'Chair': [
          recipe({'Wood': 1, 'Screw': 1}),
        ],
      },
      owned: {'Wood': 90},
      sales: {'Chair': 40, 'Wood': 10},
      offers: {
        'Screw': [(price: 5, stock: 13), (price: 60, stock: 200)],
      },
    ).first;
    expect(p.units, 13);
    expect(p.silver, 325);
  });
  test(
    'small batches agree with an independent count of every possible batch',
    () {
      for (var owned = 1; owned <= 8; owned++) {
        for (var cheap = 0; cheap <= 5; cheap++) {
          for (final afterTax in [20.0, 40.0, 75.0]) {
            final p = plan(
              recipes: {
                'Meal': [
                  recipe({'Food': 1, 'Oil': 2}),
                ],
              },
              owned: {'Food': owned.toDouble()},
              sales: {'Food': 8, 'Meal': afterTax},
              offers: {
                'Oil': [(price: 3, stock: cheap), (price: 21, stock: 7)],
              },
            );
            var best = 0.0;
            for (var n = 1; n <= owned && 2 * n <= cheap + 7; n++) {
              final low = (2 * n).clamp(0, cheap);
              final gain = n * (afterTax - 8) - low * 3 - (2 * n - low) * 21;
              if (gain > best) best = gain;
            }
            expect(
              p
                  .where((r) => r.crafts > 0)
                  .fold<double>(0, (s, r) => s + r.silver),
              best,
              reason:
                  'Inventory $owned, cheap listings $cheap, after tax $afterTax',
            );
          }
        }
      }
    },
  );
  test(
    'considers intermediate purchases, stocks, and alternate recipes with different outputs',
    () {
      final recipes = {
        'Plank': [
          recipe({'Wood': 2}),
        ],
        'Table': [
          recipe({'Plank': 2, 'Cloth': 1}),
          recipe({'Sheet': 1, 'Cloth': 1}, output: 2),
        ],
      };
      final p = plan(
        recipes: recipes,
        owned: {'Cloth': 1},
        sales: {'Cloth': 2, 'Table': 80},
        offers: {
          'Plank': [(price: 15, stock: 2)],
          'Wood': [(price: 4, stock: 2)],
          'Sheet': [(price: 3, stock: 1)],
        },
      ).first;
      expect(p.name, 'Table');
      expect(p.units, 2);
      expect(p.silver, 155);
      final mixed = plan(
        recipes: {
          'Table': [recipes['Table']!.first],
          'Plank': recipes['Plank']!,
        },
        owned: {'Cloth': 1},
        sales: {'Cloth': 2, 'Table': 80},
        offers: {
          'Plank': [(price: 15, stock: 2)],
          'Wood': [(price: 4, stock: 2)],
        },
      ).first;
      expect(mixed.marketBuy, {'Wood': 2, 'Plank': 1});
      expect(mixed.silver, 55);
    },
  );
  test(
    'combines legal substitutes across runs, keeps correlated formulas intact',
    () {
      final p = plan(
        recipes: {
          'Beer': [
            const PickFormula(1, [
              {'Wheat': 5, 'Special Corn': 1},
              {'Water': 1},
            ]),
          ],
        },
        owned: {'Wheat': 5, 'Special Corn': 2},
        sales: {'Beer': 100, 'Wheat': 3, 'Special Corn': 10},
        vendors: {'Water': 2},
      ).first;
      expect(p.units, 3);
      expect(p.used, {'Wheat': 5, 'Special Corn': 2});
      expect(p.silver, 259);
      final noCross = plan(
        recipes: {
          'A': [
            recipe({'X': 1, 'Y': 1}),
            recipe({'W': 1, 'Z': 1}),
          ],
        },
        owned: {'X': 4, 'Z': 4},
        sales: {'A': 100, 'X': 1, 'Z': 1},
      );
      expect(noCross.where((p) => p.crafts > 0), isEmpty);
    },
  );
  test(
    'sell existing output first, prevent duplicate material and demand allocation',
    () {
      final recipes = {
        'Chair': [
          recipe({'Wood': 4}),
        ],
        'Stool': [
          recipe({'Wood': 1}),
        ],
      };
      final picks = plan(
        recipes: recipes,
        owned: {'Wood': 8, 'Chair': 20},
        sales: {'Wood': 5, 'Chair': 50, 'Stool': 7},
        demand: {'Chair': const PickDemand(10, 0, 10), 'Stool': room},
      );
      expect(picks.map((p) => (p.name, p.units, p.crafts)), [
        ('Stool', 8, 8),
        ('Chair', 10, 0),
      ]);
    },
  );
  test(
    'unknown costs, unprofitable routes, cycles and pure shopping give no craft pick',
    () {
      final recipes = {
        'A': [
          recipe({'Loop': 1, 'Wood': 1}),
        ],
        'Loop': [
          recipe({'A': 2}),
        ],
      };
      for (final balance in [
        <String, double>{},
        {'Wood': 4.0},
      ]) {
        expect(
          plan(
            recipes: recipes,
            owned: balance,
            sales: {'A': 80, 'Wood': 1},
          ).where((p) => p.crafts > 0),
          isEmpty,
        );
      }
      expect(
        plan(
          recipes: {
            'A': [
              recipe({'X': 1}),
            ],
          },
          owned: {'X': 5},
          sales: {'A': 100},
        ),
        isEmpty,
      );
    },
  );
}
