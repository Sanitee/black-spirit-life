import 'dart:math' as math;
import 'dart:typed_data';

part 'market_pick_combinations.dart';

/// Conservative one-day listing budget. Only bids executable at the planned
/// price count. A full day with zero sales is a real observation.
class PickDemand {
  const PickDemand(this.perDay, this.stock, this.limit);
  final double perDay;
  final int stock, limit;
  int roomToCraft(double owned) => math.max(0, limit - owned.floor());
  static PickDemand? read(Iterable<num?> sales, int? stock, int matchingBids) {
    final average = dailyAverage(sales);
    if (stock == null || average == null) return null;
    final room = math.max(average.floor() - stock, matchingBids);
    return PickDemand(average, stock, average >= 1 ? math.max(0, room) : 0);
  }

  static double? dailyAverage(Iterable<num?> sales) {
    var total = 0.0;
    var days = 0;
    for (final n in sales.whereType<num>()) {
      if (n >= 0) {
        total += n;
        days++;
      }
    }
    return days < 4 ? null : total / days;
  }
}

class PickFormula {
  const PickFormula(this.output, this.ingredients);
  final double output;
  // Each row is required. Choices within one row are interchangeable per run.
  final List<Map<String, double>> ingredients;
}

typedef PickOffer = ({double price, int stock});
typedef _PurchaseQuote = ({double cost, double npcUnits});

typedef InventoryPickInputs = ({
  Map<String, List<PickFormula>> recipes,
  Map<String, double> owned,
  Map<String, PickDemand> demand,
  Map<String, double> sales,
  Map<String, double> vendors,
  Map<String, List<PickOffer>> offers,
});

List<InventoryPick> calculateInventoryPicks(
  InventoryPickInputs input, {
  bool refine = true,
  void Function(List<InventoryPick>)? onFirstPlan,
}) => InventoryPickPlanner(
  recipes: input.recipes,
  vendor: (n) => input.vendors[n],
  netSale: (n) => input.sales[n],
  offers: (n) => input.offers[n] ?? const [],
).allocate(input.owned, input.demand, refine: refine, onFirstPlan: onFirstPlan);

typedef PickHolding = ({
  String name,
  double owned,
  double craft,
  int sell,
  double left,
});

/// Account for existing stock only. Purchased ingredients and newly crafted
/// output belong to the recommendation, never to the player's starting stock.
List<PickHolding> pickHoldings(
  Map<String, double> inventory,
  List<InventoryPick> picks,
) {
  final used = <String, double>{};
  final sold = <String, int>{};
  for (final p in picks) {
    if (p.crafts == 0) {
      sold.update(p.name, (n) => n + p.units, ifAbsent: () => p.units);
    } else {
      for (final entry in p.used.entries) {
        used.update(
          entry.key,
          (n) => n + entry.value,
          ifAbsent: () => entry.value,
        );
      }
    }
  }
  final rows = <PickHolding>[
    for (final e in inventory.entries)
      if (e.value > 0 && e.value.isFinite)
        (
          name: e.key,
          owned: e.value,
          craft: used[e.key] ?? 0,
          sell: sold[e.key] ?? 0,
          left: math.max(
            0.0,
            e.value - (used[e.key] ?? 0) - (sold[e.key] ?? 0),
          ),
        ),
  ];
  return rows..sort((a, b) => a.name.compareTo(b.name));
}

typedef PickIntermediate = ({int units, double? value});
typedef PickSaving = ({String name, double silver});

class InventoryPick {
  InventoryPick(
    this.name,
    this.units,
    this.crafts,
    this.used,
    this.buy,
    this.silver, {
    this.marketBuy = const {},
    this.intermediates = const {},
    this.saving,
    this.keptForCrafts = 0,
    this.cost = 0,
    this.materialValue = 0,
  });
  final String name;
  final int units, crafts;
  final Map<String, double> used, buy, marketBuy;
  final double silver, cost, materialValue;
  final Map<String, PickIntermediate> intermediates;
  final PickSaving? saving;
  InventoryPick withPricing(
    double extra, {
    PickSaving? saving,
    Map<String, double>? fromMarket,
    Map<String, double>? fromShop,
  }) => InventoryPick(
    name,
    units,
    crafts,
    used,
    fromShop ?? buy,
    silver - extra,
    marketBuy: fromMarket ?? marketBuy,
    cost: cost + extra,
    materialValue: materialValue,
    intermediates: extra == 0
        ? intermediates
        : {
            for (final e in intermediates.entries)
              e.key: (units: e.value.units, value: null),
          },
    saving: saving,
  );
  // On a sale pick, units of this same holding committed to the chosen crafts.
  final double keptForCrafts;
}

class _Budget {
  _Budget();
  _Budget.copy(_Budget other) {
    used = Map.of(other.used);
    vendor = Map.of(other.vendor);
    market = Map.of(other.market);
    surplus = Map.of(other.surplus);
    reusedSurplus = other.reusedSurplus;
    if (other.made != null) made = Map.of(other.made!);
    cost = other.cost;
    materialValue = other.materialValue;
  }
  Map<String, double> used = {}, vendor = {}, market = {}, surplus = {};
  bool reusedSurplus = false;
  Map<String, PickIntermediate>? made;
  double cost = 0, materialValue = 0;
  double get value => cost + materialValue;
  void produced(String name, int units, double before) {
    if (units <= 0) return;
    final items = made ??= {};
    final prior = items[name];
    items[name] = (
      units: (prior?.units ?? 0) + units,
      value: (prior?.value ?? 0) + value - before,
    );
  }

  void accept(_Budget other) {
    used = other.used;
    vendor = other.vendor;
    market = other.market;
    surplus = other.surplus;
    made = other.made;
    reusedSurplus = other.reusedSurplus;
    cost = other.cost;
    materialValue = other.materialValue;
  }
}

/// Upper bound on crafts that can use some of these holdings. Counting the
/// same stock across alternatives overestimates capacity, which is safe both
/// for pruning impossible batches and deciding which bids need a lookup.
class PickInventoryCoverage {
  PickInventoryCoverage(this.owned, this.recipes, {this.supply});
  final PickSupplyCeiling? supply;
  final Map<String, double> owned;
  final Map<String, List<PickFormula>> recipes;
  final _units = <String, double>{};
  final _runs = <PickFormula, double>{};
  final _visiting = <String>{};

  double _ingredientUnits(String name) {
    if (_units[name] case final known?) return known;
    if (!_visiting.add(name)) return double.infinity;
    var units = owned[name] ?? 0.0;
    for (final formula in recipes[name] ?? const <PickFormula>[]) {
      units += _coveredRuns(formula) * formula.output;
    }
    _visiting.remove(name);
    return _units[name] = units;
  }

  double _coveredRuns(PickFormula formula) {
    final available = supply?.runs(formula) ?? double.infinity;
    if (available < 1 - 1e-8) return 0;
    var total = 0.0;
    for (final row in formula.ingredients) {
      for (final option in row.entries) {
        total += _ingredientUnits(option.key) / option.value;
      }
    }
    return math.min(total, available);
  }

  double runs(PickFormula formula) =>
      _runs.putIfAbsent(formula, () => _coveredRuns(formula));

  bool demandCoversSupply(String name, int room) {
    final held = (owned[name] ?? 0).floor();
    if (room < held) return false;
    for (final formula in recipes[name] ?? const <PickFormula>[]) {
      final upper = runs(formula);
      if (!upper.isFinite) return false;
      if (upper <= 0) continue;
      final crafts = (upper * (1 + 1e-9) + 1e-8).ceil();
      if (held + (crafts * formula.output + 1e-9).floor() > room) return false;
    }
    return true;
  }
}

/// Upper bound before allocating shared supplies. It is safe to skip a recipe
/// only if even unlimited reuse across slots cannot supply one whole craft.
class PickSupplyCeiling {
  PickSupplyCeiling(this.recipes, this.directUnits);

  final Map<String, List<PickFormula>> recipes;
  final double Function(String) directUnits;
  final _units = <String, double>{};
  final _visiting = <String>{};

  double units(String name) {
    if (_units[name] case final known?) return known;
    var total = directUnits(name);
    if (!total.isFinite) return total;
    if (!_visiting.add(name)) return double.infinity;
    for (final f in recipes[name] ?? const <PickFormula>[]) {
      final batches = runs(f);
      if (!batches.isFinite) {
        total = double.infinity;
        break;
      }
      total += ((batches + 1e-8).floor() * f.output + 1e-8).floor();
    }
    _visiting.remove(name);
    return _units[name] = total;
  }

  double runs(PickFormula formula) {
    var limit = double.infinity;
    for (final slot in formula.ingredients) {
      var available = 0.0;
      for (final option in slot.entries) {
        final count = units(option.key) / option.value;
        if (!count.isFinite) {
          available = double.infinity;
          break;
        }
        available += (count + 1e-8).floor();
      }
      limit = math.min(limit, available);
      if (limit < 1 - 1e-8) break;
    }
    return limit;
  }
}

/// A lower bound per unit. Unlimited stock, fractional intermediates and
/// free unresolved supplies can only make a recipe look cheaper. A losing
/// intermediate is still available to a profitable final recipe.
class PickCostFloor {
  PickCostFloor(
    Map<String, List<PickFormula>> recipes,
    double Function(String) minimumDirect,
  ) {
    double direct(String name) =>
        _direct.putIfAbsent(name, () => minimumDirect(name));
    for (final e in recipes.entries) {
      _unit[e.key] = 0;
      direct(e.key);
      for (final f in e.value) {
        for (final slot in f.ingredients) {
          for (final name in slot.keys) {
            direct(name);
          }
        }
      }
    }
    for (var pass = 0; pass < 10; pass++) {
      var changed = false;
      for (final e in recipes.entries) {
        var low = _direct[e.key]!;
        for (final f in e.value) {
          low = math.min(low, perUnit(f));
        }
        if (low > _unit[e.key]!) {
          _unit[e.key] = low;
          changed = true;
        }
      }
      if (!changed) break;
    }
  }

  final _direct = <String, double>{};
  final _unit = <String, double>{};

  double perUnit(PickFormula formula) {
    var sum = 0.0;
    for (final slot in formula.ingredients) {
      var best = double.infinity;
      for (final e in slot.entries) {
        best = math.min(best, e.value * (_unit[e.key] ?? _direct[e.key]!));
      }
      sum += best;
    }
    return sum / formula.output;
  }

  bool exceeds(PickFormula formula, double maximumReturn) =>
      perUnit(formula) > maximumReturn * (1 + 1e-8) + 1e-6;
}

class InventoryPickPlanner {
  InventoryPickPlanner({
    required this.recipes,
    required this.vendor,
    required this.netSale,
    required this.offers,
  });

  final Map<String, List<PickFormula>> recipes;
  final double? Function(String) vendor, netSale;
  final List<PickOffer> Function(String) offers;
  late Map<String, double> _owned;
  late Map<String, double> _startingStock;
  final _craftSupply = <String, double>{};
  final _checkingSupply = <String>{};
  late Map<String, double> _reserved;
  bool _preferOwned = true;
  bool _mixSubstituteTiers = true;
  bool _hasCompetingSubstitutes = false;
  bool _buyIntermediates = false;
  final _prices = <String, double>{};
  final _formulaPrices = <PickFormula, double>{};
  final _priceOrder = <Map<String, double>, List<MapEntry<String, double>>>{};
  final _hasOwnedChoice = <Map<String, double>, bool>{};
  final _books = <String, List<PickOffer>>{};
  final _vendors = <String, double?>{};
  final _sales = <String, double?>{};
  double? _shop(String n) => _vendors.putIfAbsent(n, () => vendor(n));
  double? _sale(String n) => _sales.putIfAbsent(n, () => netSale(n));
  List<PickOffer> _book(String n) => _books.putIfAbsent(
    n,
    () =>
        offers(n)
            .where((o) => o.price.isFinite && o.price > 0 && o.stock > 0)
            .toList()
          ..sort((a, b) => a.price.compareTo(b.price)),
  );

  final _supply = <String, double>{};
  double _listedQuantity(String item) => _supply.putIfAbsent(
    item,
    () => _book(item).fold<double>(0, (sum, level) => sum + level.stock),
  );

  // Raw substitutes cannot be crafted. Clamp the trial to the units actually
  // available instead of repeatedly trying impossible batches by bisection.
  int _rawRuns(String item, double amount, int wanted, _Budget b) {
    if (recipes.containsKey(item) || (_shop(item) ?? 0) > 0) return wanted;
    var available =
        (b.surplus[item] ?? 0) +
        _listedQuantity(item) -
        (_reserved[item] ?? 0) -
        (b.market[item] ?? 0);
    if (_sale(item) != null) {
      available += (_owned[item] ?? 0) - (b.used[item] ?? 0);
    }
    return math.min(wanted, ((available + 1e-8) / amount).floor());
  }

  // A missing ingredient late in a nested recipe can otherwise trigger thousands
  // of failed trials for its earlier ingredients. Use an optimistic ceiling:
  // alternatives may share supplies, and fractional yields are rounded only
  // when the real batch is priced. Cycles keep the ceiling open.
  double _craftableUnits(String name) {
    if (!recipes.containsKey(name)) return 0;
    if (_craftSupply[name] case final known?) return known;
    if (!_checkingSupply.add(name)) return double.infinity;
    var total = 0.0;
    for (final formula in recipes[name]!) {
      var runs = double.infinity;
      for (final slot in formula.ingredients) {
        var available = 0.0;
        for (final entry in slot.entries) {
          final item = entry.key;
          if ((_shop(item) ?? 0) > 0) {
            available = double.infinity;
            break;
          }
          available +=
              ((_startingStock[item] ?? 0) +
                  _listedQuantity(item) +
                  _craftableUnits(item)) /
              entry.value;
        }
        runs = math.min(runs, available);
        if (runs <= 0) break;
      }
      total += runs * formula.output;
    }
    _checkingSupply.remove(name);
    return _craftSupply[name] = total;
  }

  // Recheck two ingredient levels against this trial's remaining supplies.
  // Beyond that, the full-tree ceiling above keeps the check inexpensive.
  int _recipeLimit(
    PickFormula formula,
    int wanted,
    _Budget budget, [
    int depth = 2,
  ]) {
    var limit = wanted;
    for (final slot in formula.ingredients) {
      var runs = 0;
      for (final e in slot.entries) {
        final item = e.key;
        if ((_shop(item) ?? 0) > 0) {
          runs = limit;
          break;
        }
        var available =
            (_owned[item] ?? 0) +
            _listedQuantity(item) +
            (budget.surplus[item] ?? 0) -
            (budget.used[item] ?? 0) -
            (budget.market[item] ?? 0) -
            (_reserved[item] ?? 0);
        final target = (limit - runs) * e.value;
        if (available + 1e-8 < target) {
          final ceiling = _craftableUnits(item);
          if (depth == 0 || ceiling < 1) {
            available += ceiling;
          } else {
            var possible = 0.0;
            for (final sub in recipes[item]!) {
              final need = ((target - available - possible) / sub.output)
                  .ceil();
              possible +=
                  _recipeLimit(sub, need, budget, depth - 1) * sub.output;
              if (available + possible + 1e-8 >= target) break;
            }
            available += math.min(ceiling, possible);
          }
        }
        if (available + 1e-8 >= (limit - runs) * e.value) {
          runs = limit;
          break;
        }
        runs += ((math.max(0.0, available) + 1e-8) / e.value).floor();
      }
      limit = math.min(limit, runs);
      if (limit == 0) break;
    }
    return limit;
  }

  // The cheap estimate orders alternatives. Every accepted purchase is priced
  // separately against the quantities actually left at each price.
  double _estimate(String item, Set<String> visiting) {
    if (_prices[item] case final cached?) return cached;
    var price = math.min(
      _shop(item) ?? double.infinity,
      _book(item).firstOrNull?.price ?? double.infinity,
    );
    if ((_owned[item] ?? 0) > 0) {
      price = math.min(price, _sale(item) ?? double.infinity);
    }
    if (!visiting.add(item)) return price;
    for (final f in recipes[item] ?? const <PickFormula>[]) {
      price = math.min(price, _formulaCost(f, visiting));
    }
    visiting.remove(item);
    return _prices[item] = price;
  }

  double _formulaCost(PickFormula f, Set<String> visiting) {
    if (_formulaPrices[f] case final cached?) return cached;
    var total = 0.0;
    var stable = true;
    for (final row in f.ingredients) {
      var cheapest = double.infinity;
      for (final e in row.entries) {
        final unit = _estimate(e.key, visiting);
        if (!_prices.containsKey(e.key)) stable = false;
        cheapest = math.min(cheapest, unit * e.value);
      }
      total += cheapest;
    }
    final cost = total / f.output;
    if (stable) _formulaPrices[f] = cost;
    return cost;
  }

  // Try a whole batch first. If an option runs out, keep its feasible part
  // and try another substitute or supply route for the remaining runs.
  ({int runs, double covered}) _portion(
    int wanted,
    _Budget budget,
    double? Function(int, _Budget) run,
  ) {
    var lo = 1, hi = wanted, n = wanted, accepted = 0, covered = 0.0;
    _Budget? best;
    while (lo <= hi) {
      final trial = _Budget.copy(budget);
      final coverage = run(n, trial);
      if (coverage != null) {
        best = trial;
        accepted = n;
        covered = coverage;
        lo = n + 1;
      } else {
        hi = n - 1;
      }
      n = (lo + hi) ~/ 2;
    }
    if (best != null) budget.accept(best);
    return (runs: accepted, covered: covered);
  }

  void _clearEstimates() {
    _prices.clear();
    _formulaPrices.clear();
    _priceOrder.clear();
  }

  List<MapEntry<String, double>> _substitutes(
    Map<String, double> row,
    _Budget budget,
  ) {
    final preferOwned =
        _preferOwned &&
        _hasOwnedChoice.putIfAbsent(
          row,
          () => row.keys.any((name) => (_startingStock[name] ?? 0) > 0),
        );
    // The price order is shared across batch sizes. An inventory-first trial
    // needs its own order when it can spend any of these substitutes.
    if (!preferOwned) {
      final cached = _priceOrder[row];
      if (cached != null) return cached;
    }
    double cost(MapEntry<String, double> e) => _estimate(e.key, {}) * e.value;
    bool held(String name) => (_owned[name] ?? 0) > (budget.used[name] ?? 0);
    final sorted = row.entries.toList()
      ..sort((a, z) {
        final priority = preferOwned
            ? (held(z.key) ? 1 : 0) - (held(a.key) ? 1 : 0)
            : 0;
        return priority != 0 ? priority : cost(a).compareTo(cost(z));
      });
    if (!preferOwned) _priceOrder[row] = sorted;
    return sorted;
  }

  // Whole runs of a substitute may span two price levels. Cost those runs
  // together before comparing them with a different ingredient or grade.
  Iterable<({double cost, int runs})> _substituteLots(
    String item,
    double perRun,
    int wanted,
    _Budget budget,
  ) sync* {
    final worth = _sale(item);
    final held = (_owned[item] ?? 0) - (budget.used[item] ?? 0);
    final skip = (_reserved[item] ?? 0) + (budget.market[item] ?? 0);
    final tiers = [
      if ((budget.surplus[item] ?? 0) > 0)
        (price: 0.0, units: budget.surplus[item]!),
      if (worth != null && held > 0) (price: worth, units: held),
      ..._availablePrices(item, skip),
    ]..sort((a, b) => a.price.compareTo(b.price));
    var part = 0.0, partCost = 0.0, left = wanted;
    for (final tier in tiers) {
      var units = math.min(tier.units, left * perRun - part);
      if (part > 0) {
        final fill = math.min(perRun - part, units);
        part += fill;
        partCost += fill * tier.price;
        units -= fill;
        if (part < perRun - 1e-8) continue;
        yield (cost: partCost, runs: 1);
        if (--left == 0) return;
        part = partCost = 0;
      }
      final whole = math.min(left, ((units + 1e-8) / perRun).floor());
      if (whole > 0) {
        yield (cost: perRun * tier.price, runs: whole);
        left -= whole;
        if (left == 0) return;
        units -= whole * perRun;
      }
      if (units > 1e-8) {
        part = units;
        partCost = units * tier.price;
      }
    }
  }

  double? _sourceRawSubstitutes(
    Map<String, double> row,
    int count,
    _Budget budget,
    Set<String> path,
  ) {
    final lots =
        [
          for (final option in row.entries)
            if (!path.contains(option.key))
              for (final lot in _substituteLots(
                option.key,
                option.value,
                count,
                budget,
              ))
                (item: option.key, cost: lot.cost, runs: lot.runs),
        ]..sort((a, b) {
          final price = a.cost.compareTo(b.cost);
          return price != 0 ? price : a.item.compareTo(b.item);
        });
    if (!_hasCompetingSubstitutes && lots.length > 1) {
      _hasCompetingSubstitutes = lots.any((lot) => lot.item != lots.first.item);
    }
    final batches = <String, int>{};
    var left = count;
    for (final lot in lots) {
      final take = math.min(left, lot.runs);
      batches.update(lot.item, (n) => n + take, ifAbsent: () => take);
      left -= take;
      if (left == 0) break;
    }
    if (left > 0) return null;
    var coverage = 0.0;
    for (final batch in batches.entries) {
      final perRun = row[batch.key]!;
      final used = _source(batch.key, perRun * batch.value, budget, path);
      if (used == null) return null;
      coverage += used / perRun;
    }
    return coverage;
  }

  double? _runs(PickFormula f, int count, _Budget b, Set<String> path) {
    double coverage = 0;
    for (final row in f.ingredients) {
      if (row.length == 1) {
        final e = row.entries.first;
        final used = _source(e.key, count * e.value, b, path);
        if (used == null) return null;
        coverage += used / e.value;
        continue;
      }
      if (_mixSubstituteTiers &&
          !_preferOwned &&
          row.keys.every((name) => !recipes.containsKey(name))) {
        final used = _sourceRawSubstitutes(row, count, b, path);
        if (used == null) return null;
        coverage += used;
        continue;
      }
      int left = count;
      for (final e in _substitutes(row, b)) {
        if (left == 0) break;
        if (path.contains(e.key)) continue;
        final limit = _rawRuns(e.key, e.value, left, b);
        if (limit <= 0) continue;
        // A raw substitute has no recursive route that can fail partway.
        // _rawRuns already established the available quantity for this run.
        if (!recipes.containsKey(e.key)) {
          final used = _source(e.key, limit * e.value, b, path);
          if (used == null) return null;
          left -= limit;
          coverage += used / e.value;
          continue;
        }
        final portion = _portion(limit, b, (n, t) {
          final used = _source(e.key, n * e.value, t, path);
          return used == null ? null : used / e.value;
        });
        left -= portion.runs;
        coverage += portion.covered;
      }
      if (left > 0) return null;
    }
    return math.min(coverage, count.toDouble());
  }

  // Actual asks left after earlier reservations. A vendor caps the unit cost.
  Iterable<({double price, double units})> _availablePrices(
    String item,
    double skip,
  ) sync* {
    final shop = _shop(item);
    for (final tier in _book(item)) {
      if (shop != null && shop > 0 && tier.price >= shop) break;
      final passed = math.min(skip, tier.stock.toDouble());
      skip -= passed;
      if (passed < tier.stock) {
        yield (price: tier.price, units: tier.stock - passed);
      }
    }
    if (shop != null && shop > 0) yield (price: shop, units: double.infinity);
  }

  double _buyCost(String item, double quantity, double skip) =>
      _purchaseQuote(item, quantity, skip).cost;

  _PurchaseQuote _purchaseQuote(String item, double quantity, double skip) {
    var cost = 0.0, npcUnits = 0.0;
    for (final tier in _availablePrices(item, skip)) {
      final take = math.min(tier.units, quantity);
      cost += tier.price * take;
      if (tier.units.isInfinite) npcUnits += take;
      quantity -= take;
      if (quantity <= 1e-8) break;
    }
    return (
      cost: quantity <= 1e-8 ? cost : double.infinity,
      npcUnits: npcUnits,
    );
  }

  // Buying every intermediate and making every intermediate can both lose to
  // a split. For a direct-input recipe, try the batch sizes on either side of
  // an ingredient or finished-intermediate price change.
  int _splitAtListings(
    String item,
    PickFormula f,
    double need,
    int limit,
    _Budget b,
    Set<String> path,
  ) {
    if (limit < 1 ||
        f.ingredients.any(
          (row) => row.length != 1 || recipes.containsKey(row.keys.single),
        )) {
      return limit;
    }
    final skip = (_reserved[item] ?? 0) + (b.market[item] ?? 0);
    final direct = _availablePrices(item, skip).toList();
    if (direct.isEmpty) return limit;
    final counts = <int>{0, limit};
    void boundary(double n) {
      if (!n.isFinite || n < 0 || n > limit + 1) return;
      final base = n.floor();
      for (final count in [base - 1, base, base + 1]) {
        if (count > 0 && count < limit) counts.add(count);
      }
    }

    var available = 0.0;
    for (final tier in direct) {
      available += tier.units;
      boundary((need - available) / f.output);
    }
    final quantities = <String, double>{};
    for (final row in f.ingredients) {
      final e = row.entries.single;
      quantities.update(e.key, (n) => n + e.value, ifAbsent: () => e.value);
    }
    for (final e in quantities.entries) {
      final raw = e.key;
      final holdings = (_owned[raw] ?? 0) - (b.used[raw] ?? 0);
      final levels = [
        ..._availablePrices(raw, (_reserved[raw] ?? 0) + (b.market[raw] ?? 0)),
        if (holdings > 0 && _sale(raw) != null)
          (price: _sale(raw)!, units: holdings),
      ]..sort((a, z) => a.price.compareTo(z.price));
      var units = b.surplus[raw] ?? 0.0;
      for (final level in levels) {
        units += level.units;
        boundary(units / e.value);
      }
    }
    if (counts.length == 2 && f.output == f.output.floorToDouble()) {
      return limit;
    }
    if (limit <= 24) counts.addAll(Iterable.generate(limit, (i) => i + 1));
    var lowest = double.infinity, best = limit;
    for (final count in counts) {
      final trial = _Budget.copy(b);
      if (count > 0 && _runs(f, count, trial, path) == null) continue;
      final made = (count * f.output + 1e-9).floor();
      final total =
          trial.value -
          b.value +
          _buyCost(item, math.max(0, need - made), skip);
      if (total < lowest || (total == lowest && count > best)) {
        lowest = total;
        best = count;
      }
    }
    return best;
  }

  double? _source(String item, double need, _Budget b, Set<String> path) {
    if (path.contains(item)) return null;
    if (_rawRuns(item, need, 1, b) < 1) return null;
    final leftover = math.min(need, b.surplus[item] ?? 0.0);
    if (leftover > 0) {
      b.reusedSurplus = true;
      b.surplus[item] = b.surplus[item]! - leftover;
      need -= leftover;
    }
    final owned = math.min(need, (_owned[item] ?? 0.0) - (b.used[item] ?? 0.0));
    var covered = 0.0;
    final worth = _sale(item);
    final shop = _shop(item);
    final listings = _book(item);
    var ownedLeft = worth == null ? 0.0 : owned;
    void useOwned() {
      final take = math.min(need, ownedLeft);
      if (take <= 0) return;
      b.used[item] = (b.used[item] ?? 0) + take;
      b.materialValue += take * worth!;
      need -= take;
      covered += take;
      ownedLeft -= take;
    }

    if (_preferOwned) useOwned();
    if (need <= 1e-8) return covered;
    if (!recipes.containsKey(item)) {
      // Listings are already sorted. Only visit price tiers this batch uses.
      var skip = (_reserved[item] ?? 0) + (b.market[item] ?? 0);
      for (final listing in listings) {
        if (shop != null && shop > 0 && listing.price >= shop) break;
        if (ownedLeft > 0 && worth! <= listing.price) useOwned();
        if (need <= 1e-8) return covered;
        final taken = math.min(skip, listing.stock.toDouble());
        skip -= taken;
        final units = math.min(need, listing.stock - taken);
        if (units <= 0) continue;
        b.market[item] = (b.market[item] ?? 0) + units;
        b.cost += units * listing.price;
        need -= units;
        if (need <= 1e-8) return covered;
      }
      if (ownedLeft > 0 && (shop == null || shop <= 0 || worth! <= shop)) {
        useOwned();
      }
      if (need <= 1e-8) return covered;
      if (shop == null || shop <= 0) return null;
      b.vendor[item] = (b.vendor[item] ?? 0) + need;
      b.cost += need * shop;
      return covered;
    }
    final options =
        <({double unit, PickFormula? formula, bool npc, double available})>[];
    if (shop != null && shop > 0) {
      options.add((
        unit: shop,
        formula: null,
        npc: true,
        available: double.infinity,
      ));
    }
    var skip = (_reserved[item] ?? 0) + (b.market[item] ?? 0);
    for (final offer in listings) {
      final taken = math.min(offer.stock.toDouble(), skip);
      skip -= taken;
      if (taken < offer.stock) {
        options.add((
          unit: offer.price,
          formula: null,
          npc: false,
          available: offer.stock - taken,
        ));
      }
    }
    for (final formula in recipes[item] ?? const <PickFormula>[]) {
      final unit = _formulaCost(formula, {...path, item});
      if (unit.isFinite) {
        options.add((
          unit: unit,
          formula: formula,
          npc: false,
          available: double.infinity,
        ));
      }
    }
    options.sort((a, z) {
      if (_buyIntermediates && (a.formula == null) != (z.formula == null)) {
        return a.formula == null ? -1 : 1;
      }
      return a.unit.compareTo(z.unit);
    });
    for (final o in options) {
      if (need <= 1e-8) break;
      if (ownedLeft > 0 && worth! <= o.unit) useOwned();
      if (need <= 1e-8) break;
      final f = o.formula;
      if (f == null) {
        final amount = math.min(need, o.available);
        final purchases = o.npc ? b.vendor : b.market;
        purchases[item] = (purchases[item] ?? 0) + amount;
        b.cost += amount * o.unit;
        need -= amount;
      } else {
        final wanted = (need / f.output - 1e-10).ceil();
        final limit = _recipeLimit(f, wanted, b);
        if (limit == 0) continue;
        final next = {...path, item};
        final before = b.value;
        if (options.length == 1 && ownedLeft <= 0) {
          if (limit < wanted) return null;
          final fraction = _runs(f, wanted, b, next);
          if (fraction == null) return null;
          final units = (wanted * f.output + 1e-9).floor();
          if (units + 1e-8 < need) return null;
          b.produced(item, units, before);
          if (units > need) {
            b.surplus[item] = (b.surplus[item] ?? 0) + units - need;
          }
          return covered + math.min(need, fraction * f.output);
        }
        final make = !_preferOwned && !_buyIntermediates && ownedLeft <= 0
            ? _splitAtListings(item, f, need, limit, b, next)
            : limit;
        if (make == 0) continue;
        final part = _portion(make, b, (n, t) => _runs(f, n, t, next));
        final units = (part.runs * f.output + 1e-9).floorToDouble();
        b.produced(item, units.toInt(), before);
        final take = math.min(units, need);
        covered += math.min(take, part.covered * f.output);
        if (units > take) {
          b.surplus[item] = (b.surplus[item] ?? 0) + units - take;
        }
        need -= take;
      }
    }
    useOwned();
    return need <= 1e-8 ? covered : null;
  }

  InventoryPick? _batch(String name, PickFormula formula, int runs) {
    final outputPrice = _sale(name);
    if (outputPrice == null || runs < 1) return null;
    final budget = _Budget();
    final covered = _runs(formula, runs, budget, {name});
    // Picks spend the player's stock. The last partly owned run may buy
    // missing units; a lone owned item cannot unlock unlimited bought runs.
    if (covered == null || covered <= 0 || covered.ceil() < runs) return null;
    final units = (formula.output * runs + 1e-9).floor();
    return InventoryPick(
      name,
      units,
      runs,
      budget.used,
      budget.vendor,
      units * outputPrice - budget.cost - budget.materialValue,
      marketBuy: budget.market,
      intermediates: {
        for (final e
            in (budget.made ?? const <String, PickIntermediate>{}).entries)
          e.key: (
            units: e.value.units,
            value: budget.reusedSurplus || (budget.surplus[e.key] ?? 0) > 0
                ? null
                : e.value.value,
          ),
      },
      cost: budget.cost,
      materialValue: budget.materialValue,
    );
  }

  List<InventoryPick> allocate(
    Map<String, double> owned,
    Map<String, PickDemand> demand, {
    bool refine = true,
    void Function(List<InventoryPick>)? onFirstPlan,
  }) {
    _books.clear();
    _vendors.clear();
    _sales.clear();
    _mixSubstituteTiers = true;
    _hasCompetingSubstitutes = false;
    final mixed = _allocate(owned, demand, refine, onFirstPlan);
    if (!refine || !_hasCompetingSubstitutes) return mixed;

    // Spending less silver on one batch can take scarce ingredients from a
    // different recipe. Compare complete plans with the same prices and stock.
    _mixSubstituteTiers = false;
    final ordered = _allocate(owned, demand, refine, null);
    double craftGain(List<InventoryPick> plan) =>
        plan.where((p) => p.crafts > 0).fold(0.0, (s, p) => s + p.silver);
    return craftGain(ordered) > craftGain(mixed) ? ordered : mixed;
  }

  List<InventoryPick> _allocate(
    Map<String, double> owned,
    Map<String, PickDemand> demand,
    bool refine,
    void Function(List<InventoryPick>)? onFirstPlan,
  ) {
    _supply.clear();
    _startingStock = owned;
    _hasOwnedChoice.clear();
    _craftSupply.clear();
    _owned = Map.of(owned);
    _reserved = {};
    _clearEstimates();
    final costs = PickCostFloor(
      recipes,
      (n) => [
        if ((_owned[n] ?? 0) > 0 && _sale(n) != null) _sale(n)!,
        if ((_shop(n) ?? 0) > 0) _shop(n)!,
        if (_book(n).isNotEmpty) _book(n).first.price,
      ].fold<double>(double.infinity, math.min),
    );
    final uneconomic = <PickFormula>{
      for (final e in recipes.entries)
        for (final f in e.value)
          if (costs.exceeds(f, _sale(e.key) ?? 0)) f,
    };
    // A pick must use the player's stock. Over-count shared materials and
    // alternate routes here so this ceiling can only skip impossible batches.
    final coverage = PickInventoryCoverage(owned, recipes);
    final alternatives = _PickAlternatives();
    InventoryPick? possible(String name, {bool collect = false}) {
      final cap = demand[name]!.roomToCraft(_owned[name] ?? 0);
      if (cap < 1) return null;
      InventoryPick? best;
      for (final f in recipes[name] ?? const <PickFormula>[]) {
        if (uneconomic.contains(f)) continue;
        var lo = 1, hi = ((cap + 1 - 1e-8) / f.output).floor();
        final covered = coverage.runs(f);
        if (covered <= 0) continue;
        if (covered < hi) {
          hi = math.min(hi, (covered * (1 + 1e-9) + 1e-8).ceil());
        }
        hi = _recipeLimit(f, hi, _Budget());
        if (hi < 1) continue;
        final nested = f.ingredients.any(
          (row) => row.keys.any(recipes.containsKey),
        );
        final compareSources =
            nested ||
            f.ingredients.any(
              (row) =>
                  row.length > 1 ||
                  row.keys.any(
                    (name) =>
                        (_owned[name] ?? 0) > 0 &&
                        (_sale(name) ?? 0) >
                            math.min(
                              _shop(name) ?? double.infinity,
                              _book(name).firstOrNull?.price ?? double.infinity,
                            ),
                  ),
            );
        final tried = <int, InventoryPick?>{};
        InventoryPick? check(int n) {
          if (n < 1) return null;
          final p = tried.putIfAbsent(n, () {
            _preferOwned = true;
            _buyIntermediates = false;
            var winner = _batch(name, f, n);
            void remember(InventoryPick? route) {
              if (collect &&
                  route != null &&
                  route.units > 0 &&
                  route.units <= cap &&
                  route.silver > 0) {
                alternatives.add(route);
              }
            }

            remember(winner);
            _preferOwned = false;
            void compare() {
              final candidate = _batch(name, f, n);
              remember(candidate);
              if (candidate != null &&
                  (winner == null || candidate.silver > winner!.silver)) {
                winner = candidate;
              }
            }

            if (compareSources) compare();
            if (nested) {
              _buyIntermediates = true;
              compare();
            }
            return winner;
          });
          if (p != null &&
              p.units > 0 &&
              p.units <= cap &&
              p.silver > 0 &&
              (best == null || p.silver > best!.silver)) {
            best = p;
          }
          return p;
        }

        check(1);
        // Inspect small batches as well as the largest feasible batch: once
        // cheap listings or owned inputs run out, crafting more can pay less.
        while (lo <= hi) {
          final mid = (lo + hi) ~/ 2;
          if (check(mid) == null) {
            hi = mid - 1;
          } else {
            lo = mid + 1;
          }
        }
        lo = 1;
        if (collect && hi <= 24) {
          for (var n = 1; n <= hi; n++) {
            check(n);
          }
          continue;
        }
        while (hi - lo > 12) {
          final third = (hi - lo) ~/ 3, a = lo + third, z = hi - third;
          if ((check(a)?.silver ?? double.negativeInfinity) <
              (check(z)?.silver ?? double.negativeInfinity)) {
            lo = a + 1;
          } else {
            hi = z - 1;
          }
        }
        for (var i = lo; i <= hi; i++) {
          check(i);
        }
      }
      return best;
    }

    int ranked(InventoryPick a, InventoryPick b) {
      final order = b.silver.compareTo(a.silver);
      return order == 0 ? a.name.compareTo(b.name) : order;
    }

    final candidates = <InventoryPick>[
      for (final n in demand.keys)
        if (demand[n]!.limit > 0 && recipes.containsKey(n))
          ?possible(n, collect: true),
    ]..sort(ranked);
    final dependencies = <String, Set<String>>{};
    final batchCache = <String, Map<String, InventoryPick?>>{};
    InventoryPick? reprice(String name) {
      final inputs = dependencies.putIfAbsent(name, () {
        final visited = <String>{};
        void visit(String item) {
          if (!visited.add(item)) return;
          for (final formula in recipes[item] ?? const <PickFormula>[]) {
            for (final slot in formula.ingredients) {
              for (final option in slot.keys) {
                visit(option);
              }
            }
          }
        }

        visit(name);
        return visited;
      });
      // Within this allocation only remaining holdings and reserved listings
      // vary. Include the output (for its demand cap) and every nested substitute.
      final balances = [
        for (final item in inputs) ...[
          _owned[item] ?? 0.0,
          _reserved[item] ?? 0.0,
        ],
      ].join(',');
      return (batchCache[name] ??= {}).putIfAbsent(
        balances,
        () => possible(name),
      );
    }

    List<InventoryPick> planInOrder(
      List<InventoryPick> order, {
      bool reuseBatches = false,
      List<InventoryPick> keep = const [],
    }) {
      _owned = Map.of(owned);
      _reserved = {};
      _clearEstimates();
      final result = <InventoryPick>[];
      void reserve(InventoryPick p) {
        result.add(p);
        for (final e in p.used.entries) {
          _owned[e.key] = _owned[e.key]! - e.value;
        }
        for (final e in p.marketBuy.entries) {
          _reserved[e.key] = (_reserved[e.key] ?? 0) + e.value;
        }
      }

      // Keeping a craft's ingredients fixed still lets it buy at the first
      // remaining price tier. Reconcile its cost before testing its rivals.
      for (final p in keep) {
        if (p.used.entries.any((e) => e.value > (_owned[e.key] ?? 0) + 1e-8)) {
          return [];
        }
        final market = <String, double>{}, shop = <String, double>{};
        var cost = 0.0;
        for (final item in {...p.marketBuy.keys, ...p.buy.keys}) {
          final need = (p.marketBuy[item] ?? 0) + (p.buy[item] ?? 0);
          final q = _purchaseQuote(item, need, _reserved[item] ?? 0);
          if (!q.cost.isFinite) return [];
          cost += q.cost;
          if (q.npcUnits > 0) shop[item] = q.npcUnits;
          if (need > q.npcUnits) market[item] = need - q.npcUnits;
        }
        final repriced = p.withPricing(
          cost - p.cost,
          fromMarket: market,
          fromShop: shop,
        );
        if (repriced.silver <= 0) return [];
        reserve(repriced);
      }
      final keptNames = {for (final p in keep) p.name};
      for (final first in order) {
        if (keptNames.contains(first.name)) continue;
        final changed =
            owned[first.name] != _owned[first.name] ||
            first.used.keys.any((k) => owned[k] != _owned[k]) ||
            first.marketBuy.keys.any(_reserved.containsKey);
        if (changed) _clearEstimates();
        final p = !changed
            ? first
            : reuseBatches
            ? reprice(first.name)
            : possible(first.name);
        if (p == null) continue;
        reserve(p);
      }
      return result;
    }

    List<InventoryPick> finish(List<InventoryPick> result) {
      final made = {for (final p in result) p.name: p.units};
      final remaining = Map.of(owned);
      for (final p in result) {
        for (final e in p.used.entries) {
          remaining[e.key] = remaining[e.key]! - e.value;
        }
      }
      final committed = <String, double>{};
      for (final p in result) {
        for (final e in p.marketBuy.entries) {
          committed.update(e.key, (n) => n + e.value, ifAbsent: () => e.value);
        }
      }
      for (var i = 0; i < result.length; i++) {
        final p = result[i];
        // A combined plan may have repriced a raw input at a higher tier.
        // Attribute a step saving only when its recorded costs still add up
        // at the original tiers (a conservatively omitted note is preferable).
        if (p.intermediates.isEmpty) continue;
        PickSaving? saving;
        for (final e in p.intermediates.entries) {
          final making = e.value.value;
          if (making == null) continue;
          final spending = _buyCost(
            e.key,
            e.value.units.toDouble(),
            committed[e.key] ?? 0.0,
          );
          if (!spending.isFinite) continue;
          final difference = spending - making;
          if (difference >= 1 &&
              (saving == null || difference > saving.silver)) {
            saving = (name: e.key, silver: difference);
          }
        }
        if (saving != null) result[i] = p.withPricing(0, saving: saving);
      }
      final sales = <InventoryPick>[];
      for (final e in remaining.entries) {
        final units = math.min(
          e.value.floor(),
          (demand[e.key]?.limit ?? 0) - (made[e.key] ?? 0),
        );
        final value = _sale(e.key);
        if (units > 0 && value != null && value > 0) {
          sales.add(
            InventoryPick(
              e.key,
              units,
              0,
              {},
              {},
              units * value,
              keptForCrafts: owned[e.key]! - e.value,
            ),
          );
        }
      }
      return [...result..sort(ranked), ...sales..sort(ranked)];
    }

    final byGain = planInOrder(candidates);
    if (candidates.length < 2) return finish(byGain);
    // A single large gain can use the same stock as two better crafts combined.
    // Compare another feasible allocation that favors gains per share of inventory.
    double efficiency(InventoryPick p) {
      final share = p.used.entries.fold<double>(
        0,
        (sum, e) => sum + e.value / owned[e.key]!,
      );
      return p.silver / share;
    }

    final efficient = candidates.toList()
      ..sort((a, b) {
        final cmp = efficiency(b).compareTo(efficiency(a));
        return cmp == 0 ? ranked(a, b) : cmp;
      });
    final sameOrder = Iterable.generate(
      candidates.length,
    ).every((i) => identical(candidates[i], efficient[i]));
    final byEfficiency = sameOrder ? byGain : planInOrder(efficient);
    var contested = false;
    var bestPlan = alternatives.choose(
      owned,
      recipes,
      _shop,
      _book,
      byGain,
      byEfficiency,
      quote: _purchaseQuote,
      refine: refine,
      onFirstPlan: (plan) {
        contested = true;
        if (onFirstPlan != null) onFirstPlan(finish(plan));
      },
    );
    if (!refine) return finish(bestPlan);
    if (!contested && !candidates.any((p) => p.intermediates.isNotEmpty)) {
      return finish(bestPlan);
    }

    // Reprice a whole plan with an under-allocated recipe first. This can
    // discover a different source or batch size deeper in another recipe.
    final earnings = {for (final p in bestPlan) p.name: p.silver};
    double missed(InventoryPick p) => p.silver - (earnings[p.name] ?? 0);
    final contenders = candidates.where((p) => missed(p) > 1).toList()
      ..sort((a, b) {
        final order = missed(b).compareTo(missed(a));
        return order == 0 ? ranked(a, b) : order;
      });
    double gain(List<InventoryPick> plan) =>
        plan.fold(0.0, (v, p) => v + p.silver);
    var bestGain = gain(bestPlan);
    void consider(List<InventoryPick> trial) {
      final amount = gain(trial);
      if (amount > bestGain + 1e-6) {
        bestGain = amount;
        bestPlan = trial;
      }
    }

    final leads = <InventoryPick>{
      ...contenders.take(4),
      ...alternatives.splitBatchLeads,
    };
    for (final lead in leads) {
      for (final order in [candidates, if (!sameOrder) efficient]) {
        if (identical(lead, order.first)) continue;
        consider(
          planInOrder([
            lead,
            ...order.where((p) => p.name != lead.name),
          ], reuseBatches: true),
        );
      }
    }
    // A small group allows two batch commitments before sourcing the remaining
    // recipes. This can reveal a split between buying and making an intermediate.
    final smallBatches = alternatives.splitBatchLeads;
    if (smallBatches.length <= 96) {
      for (var i = 0; i < smallBatches.length; i++) {
        for (var j = i + 1; j < smallBatches.length; j++) {
          final a = smallBatches[i], b = smallBatches[j];
          if (a.name == b.name) continue;
          for (final order in [candidates, if (!sameOrder) efficient]) {
            consider(planInOrder(order, reuseBatches: true, keep: [a, b]));
          }
        }
      }
    }
    // A profitable combination can leave enough stock for another recipe.
    // Keep the winning batches, then test freeing one contested batch at a time.
    for (var pass = 0; pass < 10; pass++) {
      final initial = bestPlan;
      const scopes = [(4, 2), (12, 4), (32, 8), (64, 8)];
      final (breadth, swapCount) = scopes[math.min(pass, scopes.length - 1)];
      if (pass >= 3) {
        earnings
          ..clear()
          ..addEntries(bestPlan.map((p) => MapEntry(p.name, p.silver)));
        contenders.sort((a, b) {
          final diff = missed(b).compareTo(missed(a));
          return diff == 0 ? ranked(a, b) : diff;
        });
      }
      final displaced = contenders
          .take(breadth)
          .expand((p) => p.used.keys)
          .toSet();
      final competitors =
          initial.where((p) => p.used.keys.any(displaced.contains)).toList()
            ..sort((a, b) => a.silver.compareTo(b.silver));
      for (final release in <InventoryPick?>[
        null,
        ...competitors.take(breadth),
      ]) {
        final keep = [
          for (final p in bestPlan)
            if (p.name != release?.name) p,
        ];
        for (final order in [candidates, if (!sameOrder) efficient]) {
          final trial = planInOrder(order, reuseBatches: true, keep: keep);
          consider(trial);
        }
      }
      // Test preserving a smaller or differently sourced batch when two crafts
      // need the same holding. Rank possible swaps cheaply, then cost each chosen
      // swap with actual listings, remaining holdings and the other recipes.
      for (final target in contenders.take(breadth)) {
        final replacements = alternatives.replacementsFor(
          target,
          bestPlan,
          owned,
          swapCount,
        );
        for (final replacement in replacements) {
          final keep = [
            for (final p in bestPlan)
              if (p.name != target.name && p.name != replacement.name) p,
            replacement,
          ];
          final trial = planInOrder(
            [target, ...candidates.where((p) => p.name != target.name)],
            reuseBatches: true,
            keep: keep,
          );
          consider(trial);
        }
      }
      if (pass > 2 && identical(initial, bestPlan)) break;
    }
    return finish(bestPlan);
  }
}
