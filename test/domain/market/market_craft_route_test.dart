import 'package:bdo_craft_planner_flutter/domain/market/market_craft_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final recipes = <String, Map<String, double>>{
    'Loaf': {'Dough': 1, 'Water': 1},
    'Dough': {'Flour': 2, 'Water': 1},
    'Flour': {'Grain': 3},
  };
  final prices = <String, double>{
    'Grain': 10,
    'Water': 3,
    'Flour': 16,
    'Dough': 20,
    'Loaf': 100,
  };
  final stock = <String, double>{'Grain': 2, 'Water': 1, 'Dough': 3};
  CraftStopComparison? calculate({
    String root = 'Loaf',
    Map<String, Map<String, double>>? chain,
    Map<String, double>? inventory,
    Map<String, double>? market,
    Set<String> unsellable = const {},
    bool scratch = true,
    Map<String, double> yields = const {'Flour': 3},
  }) => MarketCraftRoute(root, (n) => (chain ?? recipes)[n]).compare(
    fromScratch: scratch,
    yieldFor: (n) => yields[n] ?? 1,
    owned: (n) => (inventory ?? stock)[n] ?? 0,
    buy: (n) => (market ?? prices)[n],
    netSale: (n) =>
        (market ?? prices)[n] == null ? null : (market ?? prices)[n]! * .8,
    marketable: (n) => !unsellable.contains(n),
  );
  test(
    'keep leftovers, reserve shared owned units once and recover from a loss',
    () {
      final result = calculate()!;
      expect(result.sellIngredients, closeTo(18.4, 1e-8));
      expect(result.stops.map((s) => s.name), ['Flour', 'Dough', 'Loaf']);
      expect(result.stops[0].gain, closeTo(12.4, 1e-8));
      expect(result.stops[1].change, closeTo(-12, 1e-8));
      expect(result.stops.last.change, closeTo(61, 1e-8));
      expect(result.stops.last.gain, closeTo(61.4, 1e-8));
      expect(result.best, 'Loaf');
    },
  );
  test('final step uses just direct ingredients and caps what can be sold', () {
    final result = calculate(scratch: false)!;
    expect(result.sellIngredients, closeTo(18.4, 1e-8));
    expect(result.stops.single.gain, closeTo(61.6, 1e-8));
    expect(calculate(scratch: false, inventory: {})!.stops.single.gain, 57);
    expect(calculate(scratch: false, market: {...prices, 'Loaf': 1})!.best, '');
  });
  test('maximum price leaves a profit after tax when buying four units', () {
    final chain = {
      'Loaf': {'Essence': 4.0},
    };
    final route = calculate(
      chain: chain,
      inventory: {},
      market: {'Loaf': 100, 'Essence': 15},
    )!;
    expect(route.stops.single.gain, 20);
    expect(route.maxBuyPrices, {'Essence': 19});
    expect(
      calculate(
        chain: chain,
        inventory: {},
        market: {'Loaf': 100},
      )!.maxBuyPrices,
      {'Essence': 19},
    );
    expect(
      calculate(chain: chain, inventory: {'Essence': 4})!.maxBuyPrices,
      isEmpty,
    );
    expect(
      calculate(
        chain: chain,
        inventory: {},
        market: {'Essence': 20},
      )!.maxBuyPrices,
      isEmpty,
    );
    expect(
      calculate(
        chain: chain,
        inventory: {},
        unsellable: {'Loaf'},
      )!.maxBuyPrices,
      isEmpty,
    );
  });
  test(
    'a unit limit accounts for other shopping, owned sale value and leftovers',
    () {
      // At finish +61.4 with one purchased Water at 3 and one Grain at 10.
      expect(calculate()!.maxBuyPrices, {'Grain': 70, 'Water': 63});
      expect(calculate(scratch: false, inventory: {})!.maxBuyPrices, {
        'Dough': 76,
        'Water': 59,
      });
      final partial = calculate(
        scratch: false,
        inventory: {},
        market: {'Loaf': 100, 'Water': 3},
      )!;
      expect(partial.maxBuyPrices, {'Dough': 76});
      expect(
        calculate(
          scratch: false,
          inventory: {},
          market: {'Loaf': 1, 'Water': 3, 'Dough': 20},
        )!.maxBuyPrices,
        {'Dough': 0, 'Water': 0},
      );
      expect(calculate(inventory: {})!.maxBuyPrices['Water'], 30);
    },
  );
  test('an unknown price cannot win, but can cancel out of a later total', () {
    final partial = Map.of(prices)..remove('Flour');
    final result = calculate(market: partial, yields: {'Flour': 2})!;
    expect(result.best, isNull);
    expect(result.stops.first.gain, isNull);
    expect(result.stops[1].change, isNull);
    expect(result.stops.last.gain, isNotNull);
    expect(
      calculate(market: Map.of(prices)..remove('Grain'))!.stops.last.gain,
      isNull,
    );
  });
  test('combine demand before rounding shared intermediate batches', () {
    final result = calculate(
      chain: {
        'Loaf': {'A': 1, 'B': 1},
        'A': {'Flour': 1},
        'B': {'Flour': 1},
        'Flour': {'Grain': 3},
      },
      inventory: {},
      market: {...prices, 'A': 15, 'B': 25},
      yields: {'Flour': 2},
    )!;
    expect(result.stops.map((s) => s.name), ['Flour', 'A', 'B', 'Loaf']);
    expect(result.stops.last.gain, 50); // 80 for the loaf less 30 for grain.
    expect(result.purchases, {'Grain': 3});
    expect(
      result.supplyGaps(stockFor: (_) => 2, isNpc: (_) => false).single.missing,
      1,
    );
  });
  test(
    'stock checks pool demand after ownership, skip NPCs and distinguish unknown from empty',
    () {
      final scratch = calculate(inventory: {'Water': 1, 'Grain': 2})!;
      expect(scratch.purchases, {'Grain': 1, 'Water': 1});
      final gaps = scratch.supplyGaps(
        stockFor: (n) => n == 'Grain' ? null : 0,
        isNpc: (_) => false,
      );
      expect(gaps.map((g) => g.name), ['Water', 'Grain']);
      expect(gaps.map((g) => g.missing), [1, null]);
      expect(
        scratch.supplyGaps(
          stockFor: (n) => n == 'Grain' ? 1 : null,
          isNpc: (n) => n == 'Water',
        ),
        isEmpty,
      );
      final direct = calculate(
        scratch: false,
        inventory: {'Dough': 1, 'Water': 1},
      )!;
      expect(direct.purchases, isEmpty);
      expect(
        direct.supplyGaps(
          stockFor: (_) => fail('Owned units need no quote'),
          isNpc: (_) => false,
        ),
        isEmpty,
      );
    },
  );
  test(
    'JIN routes keep margins and buy limits while both are short 222 Essence',
    () {
      const chain = {
        'JIN': {'Essence': 350.0, 'Shard': 300.0},
        'Shard': {'Crystal': 1.0},
      };
      for (final scratch in [false, true]) {
        final result = calculate(
          root: 'JIN',
          chain: chain,
          scratch: scratch,
          inventory: {},
          market: {'JIN': 10000, 'Essence': 10, 'Shard': 4, 'Crystal': 3},
        )!;
        final gap = result
            .supplyGaps(
              stockFor: (n) => n == 'Essence' ? 128 : 300,
              isNpc: (_) => false,
            )
            .single;
        expect(
          (gap.name, gap.quantity, gap.stock, gap.missing),
          ('Essence', 350, 128, 222),
        );
        expect(result.purchases[scratch ? 'Crystal' : 'Shard'], 300);
        expect(result.stops.last.gain, scratch ? 3600 : 3300);
        expect(result.maxBuyPrices['Essence'], scratch ? 20 : 19);
        final unresolved = result.supplyGaps(
          stockFor: (n) => n == 'Crystal' ? null : 350,
          isNpc: (_) => false,
        );
        expect(unresolved.map((e) => e.name), scratch ? ['Crystal'] : isEmpty);
      }
    },
  );
  test('a vendor price buys supplies but does not become a buyback price', () {
    final result = calculate(scratch: false, unsellable: {'Water'})!;
    expect(result.sellIngredients, 16);
    expect(result.stops.single.gain, 64);
  });
  test(
    'cyclic dependencies stop scratch planning while a direct recipe works',
    () {
      final chain = {
        'Loaf': {'Dough': 1.0},
        'Dough': {'Loaf': 1.0},
      };
      expect(calculate(chain: chain), isNull);
      expect(calculate(chain: chain, scratch: false)!.stops.single.gain, 64);
    },
  );
}
