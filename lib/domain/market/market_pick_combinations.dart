part of 'market_inventory_picks.dart';

/// Each option is a whole, independently priced batch. Keep different sourcing
/// choices: a cheaper route in isolation can use another recipe's only input.
class _PickAlternatives {
  final _byName = <String, Map<int, List<InventoryPick>>>{};
  final splitBatchLeads = <InventoryPick>[];

  void add(InventoryPick p) {
    final sizes = _byName.putIfAbsent(p.name, () => {});
    final routes = sizes.putIfAbsent(p.crafts, () => []);
    bool same(Map<String, double> a, Map<String, double> b) =>
        a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
    final index = routes.indexWhere(
      (q) => same(p.used, q.used) && same(p.marketBuy, q.marketBuy),
    );
    if (index < 0) {
      routes.add(p);
    } else if (p.silver > routes[index].silver) {
      routes[index] = p;
    }
  }

  // Score routes by how much contested stock they free. The allocator
  // validates the whole plan at real price tiers before accepting a swap.
  List<InventoryPick> replacementsFor(
    InventoryPick target,
    List<InventoryPick> bestPlan,
    Map<String, double> owned,
    int limit,
  ) {
    final free = Map.of(owned);
    var previousGain = 0.0;
    for (final p in bestPlan) {
      if (p.name == target.name) {
        previousGain = p.silver;
        continue;
      }
      for (final e in p.used.entries) {
        free[e.key] = free[e.key]! - e.value;
      }
    }
    final shortage = target.used.entries
        .where((e) => e.value > (free[e.key] ?? 0) + 1e-8)
        .toList();
    if (shortage.isEmpty) return [];
    final swaps = <({InventoryPick replacement, double estimate})>[];
    for (final p in bestPlan) {
      if (p.name == target.name ||
          !shortage.any((e) => p.used.containsKey(e.key))) {
        continue;
      }
      InventoryPick? replacement;
      double bestEstimate = 0;
      for (final routes in _byName[p.name]!.values) {
        for (final alt in routes) {
          var fraction = 1.0;
          for (final demand in target.used.entries) {
            final n = demand.key;
            final left = (free[n] ?? 0) + (p.used[n] ?? 0) - (alt.used[n] ?? 0);
            fraction = math.min(fraction, left / demand.value);
          }
          final estimate =
              alt.silver - p.silver + fraction * target.silver - previousGain;
          if (fraction > 0 && estimate > bestEstimate) {
            bestEstimate = estimate;
            replacement = alt;
          }
        }
      }
      if (replacement != null) {
        swaps.add((replacement: replacement, estimate: bestEstimate));
      }
    }
    swaps.sort((a, b) => b.estimate.compareTo(a.estimate));
    return [for (final swap in swaps.take(limit)) swap.replacement];
  }

  List<InventoryPick> choose(
    Map<String, double> owned,
    Map<String, List<PickFormula>> recipes,
    double? Function(String) shop,
    List<PickOffer> Function(String) book,
    List<InventoryPick> byGain,
    List<InventoryPick> byEfficiency, {
    required _PurchaseQuote Function(String, double, double) quote,
    required bool refine,
    required void Function(List<InventoryPick>)? onFirstPlan,
  }) {
    // Separate independent decisions. Two products belong together if any
    // of their routes (including a fallback allocation) competes for stock.
    final parent = {for (final name in _byName.keys) name: name};
    String root(String name) {
      while (name != parent[name]) {
        parent[name] = parent[parent[name]]!;
        name = parent[name]!;
      }
      return name;
    }

    final holders = <String, String>{}, buyers = <String, String>{};
    void connect(
      String name,
      Iterable<String> items,
      Map<String, String> owners,
    ) {
      for (final item in items) {
        final other = owners.putIfAbsent(item, () => name);
        if (other != name) parent[root(other)] = root(name);
      }
    }

    final choices = <String, List<InventoryPick>>{};
    for (final entry in _byName.entries) {
      final rows = entry.value.values.expand((batch) => batch).toList()
        ..sort((a, b) => b.silver.compareTo(a.silver));
      choices[entry.key] = rows;
      connect(entry.key, rows.expand((p) => p.used.keys).toSet(), holders);
      connect(entry.key, rows.expand((p) => p.marketBuy.keys).toSet(), buyers);
    }
    for (final p in [...byGain, ...byEfficiency]) {
      connect(p.name, p.used.keys, holders);
      connect(p.name, p.marketBuy.keys, buyers);
    }
    final groups = <String, List<String>>{};
    for (final name in choices.keys) {
      groups.putIfAbsent(root(name), () => []).add(name);
    }
    double gain(Iterable<InventoryPick> picks) =>
        picks.fold(0.0, (sum, p) => sum + p.silver);
    final plans = <List<InventoryPick>>[];
    final unsettled = <int, List<String>>{};
    for (final entry in groups.entries) {
      final first = byGain.where((p) => root(p.name) == entry.key).toList();
      final second = byEfficiency
          .where((p) => root(p.name) == entry.key)
          .toList();
      final incumbent = gain(second) > gain(first) ? second : first;
      final names = entry.value
        ..sort((a, b) {
          final order = choices[b]!.first.silver.compareTo(
            choices[a]!.first.silver,
          );
          return order == 0 ? a.compareTo(b) : order;
        });
      // A solved set of fixed batches can still miss a mixed make/buy route.
      // For a small inventory, reserve each small batch first and let its
      // rivals reprice intermediates and substitutes against what is left.
      if (refine &&
          choices.length <= 6 &&
          names.length > 1 &&
          names.any(
            (n) => recipes[n]!.any(
              (f) => f.ingredients.any(
                (slot) => slot.length > 1 || slot.keys.any(recipes.containsKey),
              ),
            ),
          )) {
        for (final n in names) {
          if (_byName[n]!.keys.every((size) => size <= 24)) {
            splitBatchLeads.addAll(choices[n]!);
          }
        }
      }
      if (names.fold(0.0, (s, n) => s + choices[n]!.first.silver) <=
          gain(incumbent) + 1e-6) {
        plans.add(incumbent);
        continue;
      }
      final exact = _fixedMaterialPlan(
        names,
        choices,
        owned,
        recipes,
        shop,
        book,
      );
      if (exact != null) {
        plans.add(gain(exact) > gain(incumbent) + 1e-6 ? exact : incumbent);
      } else {
        final quick = _bestCombination(
          names,
          choices,
          owned,
          quote,
          incumbent,
          trials: _firstPassTrials(names),
        );
        if (refine && quick.exhausted) unsettled[plans.length] = names;
        plans.add(quick.picks);
      }
    }

    List<InventoryPick> combined() => [for (final group in plans) ...group];
    if (unsettled.isNotEmpty || splitBatchLeads.isNotEmpty) {
      onFirstPlan?.call(combined());
    }
    for (final entry in unsettled.entries) {
      final names = entry.value;
      final exact = _fixedMaterialPlan(
        names,
        choices,
        owned,
        recipes,
        shop,
        book,
        dimensions: 2,
      );
      if (exact != null) {
        if (gain(exact) > gain(plans[entry.key]) + 1e-6) {
          plans[entry.key] = exact;
        }
        continue;
      }
      final trials = 16 * _firstPassTrials(names);
      final scarcity = _scarceHolding(names, choices, owned);
      final deep = _bestCombination(
        names,
        choices,
        owned,
        quote,
        plans[entry.key],
        trials: trials,
        scarcity: scarcity,
      );
      plans[entry.key] = deep.picks;
      if (deep.exhausted && scarcity != null) {
        // The two orderings explore different combinations of batch sizes.
        plans[entry.key] = _bestCombination(
          names,
          choices,
          owned,
          quote,
          deep.picks,
          trials: trials,
        ).picks;
      }
    }
    return combined();
  }

  // With straight recipes, fixed unit costs and one or two shared holdings, this
  // is a bounded knapsack. Solve all quantities, including batch sizes that
  // were never worth selecting when any one product was priced in isolation.
  List<InventoryPick>? _fixedMaterialPlan(
    List<String> names,
    Map<String, List<InventoryPick>> choices,
    Map<String, double> owned,
    Map<String, List<PickFormula>> recipes,
    double? Function(String) shop,
    List<PickOffer> Function(String) book, {
    int dimensions = 1,
  }) {
    final occurrences = <String, int>{}, listed = <String>{};
    final singles = <InventoryPick>[];
    for (final name in names) {
      final formulas = recipes[name]!;
      if (formulas.length != 1) return null;
      final f = formulas.single;
      if (f.output != f.output.floorToDouble() ||
          f.ingredients.any(
            (r) => r.length != 1 || recipes.containsKey(r.keys.single),
          )) {
        return null;
      }
      final unit = _byName[name]?[1]?.firstOrNull;
      if (unit == null) return null;
      singles.add(unit);
      for (final key in f.ingredients.map((r) => r.keys.single).toSet()) {
        final vendor = shop(key), asks = book(key);
        if ((owned[key] ?? 0) > 0) {
          if ((vendor ?? 0) > 0 ||
              asks.isNotEmpty ||
              !unit.used.containsKey(key)) {
            return null;
          }
          occurrences.update(key, (n) => n + 1, ifAbsent: () => 1);
        } else if (vendor != null &&
            vendor > 0 &&
            (asks.isEmpty || asks.first.price >= vendor)) {
          continue;
        } else if (asks.isEmpty ||
            (vendor ?? 0) > 0 ||
            asks.first.price != asks.last.price ||
            !listed.add(key)) {
          return null;
        }
      }
    }
    final shared = occurrences.keys.where((n) => occurrences[n]! > 1).toList();
    if (shared.length != dimensions) return null;
    final weights = <List<int>>[];
    final capacities = <int>[];
    for (final item in shared) {
      final units = singles.map((p) => p.used[item] ?? 0.0).toList();
      if (units.any((n) => n < 0 || n != n.floorToDouble())) return null;
      final divisor = units.map((n) => n.toInt()).reduce((a, b) => a.gcd(b));
      if (divisor == 0) return null;
      weights.add([for (final n in units) n.toInt() ~/ divisor]);
      capacities.add(owned[item]!.floor() ~/ divisor);
    }
    final bundles = <({int product, int runs, int a, int b, double gain})>[];
    var totalA = 0, totalB = 0;
    for (var i = 0; i < names.length; i++) {
      var remaining = choices[names[i]]!.first.crafts;
      for (var size = 1; remaining > 0; size *= 2) {
        final runs = math.min(size, remaining);
        final a = weights.first[i] * runs;
        final b = dimensions == 2 ? weights.last[i] * runs : 0;
        bundles.add((
          product: i,
          runs: runs,
          a: a,
          b: b,
          gain: singles[i].silver * runs,
        ));
        totalA += a;
        totalB += b;
        remaining -= runs;
      }
    }
    final capA = math.min(capacities.first, totalA);
    final capB = dimensions == 2 ? math.min(capacities.last, totalB) : 0;
    final stride = capB + 1;
    if (capA + 1 > 4000000 ~/ bundles.length ~/ stride) return null;
    final cells = (capA + 1) * stride;
    final gains = Float64List(cells);
    final take = <Uint8List>[];
    for (final bundle in bundles) {
      final chosen = Uint8List(cells);
      final offset = bundle.a * stride + bundle.b;
      for (var a = capA; a >= bundle.a; a--) {
        for (var b = capB; b >= bundle.b; b--) {
          final cell = a * stride + b;
          final candidate = gains[cell - offset] + bundle.gain;
          if (candidate > gains[cell]) {
            gains[cell] = candidate;
            chosen[cell] = 1;
          }
        }
      }
      take.add(chosen);
    }
    final counts = List<int>.filled(names.length, 0);
    var left = cells - 1;
    for (var j = bundles.length - 1; j >= 0; j--) {
      if (take[j][left] == 0) continue;
      final bundle = bundles[j];
      counts[bundle.product] += bundle.runs;
      left -= bundle.a * stride + bundle.b;
    }
    final result = <InventoryPick>[];
    for (var i = 0; i < names.length; i++) {
      final n = counts[i], p = singles[i];
      if (n == 0) continue;
      Map<String, double> scale(Map<String, double> m) => {
        for (final e in m.entries) e.key: e.value * n,
      };
      result.add(
        InventoryPick(
          p.name,
          p.units * n,
          n,
          scale(p.used),
          scale(p.buy),
          p.silver * n,
          marketBuy: scale(p.marketBuy),
          cost: p.cost * n,
          materialValue: p.materialValue * n,
        ),
      );
    }
    return result;
  }

  int _firstPassTrials(List<String> names) => names.length <= 8 ? 80000 : 16000;

  // Price the most contested holding for the search only. At a trial price,
  // each product independently chooses its most attractive batch (or none).
  // Find the price where their combined use first fits in the inventory.
  ({String name, double price})? _scarceHolding(
    List<String> names,
    Map<String, List<InventoryPick>> choices,
    Map<String, double> owned,
  ) {
    final wanted = <String, double>{};
    for (final name in names) {
      for (final e in choices[name]!.first.used.entries) {
        wanted[e.key] = (wanted[e.key] ?? 0) + e.value;
      }
    }
    String? scarce;
    var greatest = 1.0;
    for (final e in wanted.entries) {
      final stock = owned[e.key]!;
      if (stock > 0 && e.value / stock > greatest) {
        scarce = e.key;
        greatest = e.value / stock;
      }
    }
    if (scarce == null) return null;
    final stock = owned[scarce]!;
    var low = 0.0, high = 0.0;
    for (final name in names) {
      for (final p in choices[name]!) {
        final qty = p.used[scarce] ?? 0;
        if (qty > 0) high = math.max(high, p.silver / qty);
      }
    }
    for (var i = 0; i < 32; i++) {
      final price = (low + high) / 2;
      var totalUse = 0.0;
      for (final name in names) {
        var best = 0.0, use = 0.0;
        for (final p in choices[name]!) {
          final qty = p.used[scarce] ?? 0.0;
          final adjusted = p.silver - qty * price;
          if (adjusted > best || (adjusted == best && qty < use)) {
            best = adjusted;
            use = qty;
          }
        }
        totalUse += use;
      }
      if (totalUse > stock) {
        low = price;
      } else {
        high = price;
      }
    }
    return (name: scarce, price: high);
  }

  ({List<InventoryPick> picks, bool exhausted}) _bestCombination(
    List<String> names,
    Map<String, List<InventoryPick>> choices,
    Map<String, double> owned,
    _PurchaseQuote Function(String, double, double) quote,
    List<InventoryPick> incumbent, {
    required int trials,
    ({String name, double price})? scarcity,
  }) {
    var best = incumbent;
    var bestGain = best.fold(0.0, (v, p) => v + p.silver);
    // Subtract a scarcity charge from each option, then give the search
    // credit for all the remaining stock. This is an upper bound even when
    // many recipes compete for that stock. Actual gains keep their real prices.
    final scores = <InventoryPick, double>{};
    final rows = <List<InventoryPick>>[];
    for (final name in names) {
      final options = choices[name]!;
      if (scarcity == null) {
        rows.add(options);
      } else {
        for (final p in options) {
          scores[p] = p.silver - scarcity.price * (p.used[scarcity.name] ?? 0);
        }
        rows.add(
          options.toList()..sort((a, b) {
            final order = scores[b]!.compareTo(scores[a]!);
            return order != 0 ? order : b.silver.compareTo(a.silver);
          }),
        );
      }
    }
    final bound = List<double>.filled(names.length + 1, 0);
    for (var i = names.length - 1; i >= 0; i--) {
      // Ignoring competition and using the first price tiers is optimistic.
      bound[i] =
          bound[i + 1] +
          math.max(0.0, scores[rows[i].first] ?? rows[i].first.silver);
    }
    final credit = scarcity == null
        ? 0.0
        : owned[scarcity.name]! * scarcity.price;
    // Allow for cancellation between the credit and adjusted scores at large prices.
    final slack = scarcity == null
        ? 0.0
        : 1e-12 * (credit + bound.first + bestGain + 1);
    if (credit + bound.first + slack <= bestGain + 1e-6) {
      return (picks: best, exhausted: false);
    }

    final used = <String, double>{}, bought = <String, double>{};
    final selected = <InventoryPick>[];
    // Count option trials, including infeasible ones. Large connected groups
    // keep the strongest feasible plan visited within this calculation budget.
    var trialsLeft = trials;
    void reserve(
      Map<String, double> pool,
      Map<String, double> amounts,
      int sign,
    ) {
      for (final e in amounts.entries) {
        final next = (pool[e.key] ?? 0) + sign * e.value;
        if (next.abs() < 1e-8) {
          pool.remove(e.key);
        } else {
          pool[e.key] = next;
        }
      }
    }

    void visit(int i, double total) {
      if (total > bestGain + 1e-6) {
        bestGain = total;
        best = List.of(selected);
      }
      final remainingCredit = scarcity == null
          ? 0.0
          : ((owned[scarcity.name]!) - (used[scarcity.name] ?? 0)) *
                scarcity.price;
      final optimistic = total + remainingCredit + slack;
      if (i == names.length || optimistic + bound[i] <= bestGain + 1e-6) return;
      for (final p in rows[i]) {
        if (--trialsLeft < 0) return;
        if (optimistic + (scores[p] ?? p.silver) + bound[i + 1] <=
            bestGain + 1e-6) {
          break;
        }
        if (p.used.entries.any(
          (e) => e.value + (used[e.key] ?? 0) > owned[e.key]! + 1e-8,
        )) {
          continue;
        }
        var extra = 0.0;
        Map<String, double>? fromMarket, fromShop;
        for (final e in p.marketBuy.entries) {
          final skip = bought[e.key] ?? 0;
          if (skip <= 0) continue;
          final remaining = quote(e.key, e.value, skip);
          extra += remaining.cost - quote(e.key, e.value, 0).cost;
          if (remaining.npcUnits > 0) {
            fromMarket ??= Map.of(p.marketBuy);
            fromShop ??= Map.of(p.buy);
            final listed = e.value - remaining.npcUnits;
            if (listed > 1e-8) {
              fromMarket[e.key] = listed;
            } else {
              fromMarket.remove(e.key);
            }
            fromShop[e.key] = (fromShop[e.key] ?? 0) + remaining.npcUnits;
          }
        }
        final net = p.silver - extra;
        if (net <= 0) continue;
        final adjusted = extra == 0 && fromShop == null
            ? p
            : p.withPricing(extra, fromMarket: fromMarket, fromShop: fromShop);
        selected.add(adjusted);
        reserve(used, p.used, 1);
        reserve(bought, adjusted.marketBuy, 1);
        visit(i + 1, total + net);
        reserve(bought, adjusted.marketBuy, -1);
        reserve(used, p.used, -1);
        selected.removeLast();
      }
      if (trialsLeft > 0) visit(i + 1, total);
    }

    visit(0, 0);
    return (picks: best, exhausted: trialsLeft <= 0);
  }
}
