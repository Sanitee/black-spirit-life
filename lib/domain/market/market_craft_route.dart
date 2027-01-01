import 'dart:math' as math;

typedef CraftMaterials = Map<String, double>? Function(String name);
typedef CraftStop = ({String name, double? change, double? gain});

/// One final craft. Work backwards to pool shared requirements before rounding
/// each intermediate up to whole crafts, then execute in ingredient order.
class MarketCraftRoute {
  MarketCraftRoute._(this.root, this.materials, this.order, this.cyclic);

  factory MarketCraftRoute(String root, CraftMaterials lookup) {
    final materials = <String, Map<String, double>>{};
    final order = <String>[], active = <String>{}, visited = <String>{};
    var cyclic = false;
    void visit(String name) {
      if (active.contains(name)) {
        cyclic = true;
        return;
      }
      if (!visited.add(name)) return;
      final inputs = lookup(name);
      if (inputs == null || inputs.isEmpty) return;
      active.add(name);
      materials[name] = inputs;
      for (final input in inputs.keys) {
        visit(input);
      }
      active.remove(name);
      order.add(name);
    }

    visit(root);
    return MarketCraftRoute._(root, materials, order, cyclic);
  }

  final String root;
  final Map<String, Map<String, double>> materials;
  final List<String> order;
  final bool cyclic;

  CraftStopComparison? compare({
    required bool fromScratch,
    required double Function(String) yieldFor,
    required double Function(String) owned,
    required double? Function(String) buy,
    required double? Function(String) netSale,
    required bool Function(String) marketable,
  }) {
    if (!materials.containsKey(root) || (fromScratch && cyclic)) return null;
    final steps = fromScratch ? order : [root];
    final needs = <String, double>{}, attempts = <String, double>{};
    for (final name in steps.reversed) {
      final yield = yieldFor(name);
      if (!yield.isFinite || yield <= 0) return null;
      final count = name == root
          ? 1.0
          : ((needs[name] ?? 0) / yield - 1e-9)
                .ceilToDouble()
                .clamp(1.0, double.infinity)
                .toDouble();
      attempts[name] = count;
      for (final item in materials[name]!.entries) {
        if (!item.value.isFinite || item.value <= 0) return null;
        needs.update(
          item.key,
          (n) => n + item.value * count,
          ifAbsent: () => item.value * count,
        );
      }
    }

    final start = <String, double>{
      for (final item in needs.entries)
        if (!attempts.containsKey(item.key))
          item.key: owned(item.key).clamp(0, item.value).toDouble(),
    };
    // A balance is the change in sellable goods since the start. Unused
    // ingredients cancel out; leftover output still belongs to the player.
    double? liquidation(Map<String, double> balance) {
      var total = 0.0;
      for (final item in balance.entries) {
        if (item.value.abs() < 1e-8 || !marketable(item.key)) continue;
        final price = netSale(item.key);
        if (price == null) return null;
        total += price * item.value;
      }
      return total;
    }

    final ownedLeft = Map.of(start), balance = <String, double>{};
    final stops = <CraftStop>[];
    final bought = <String, double>{};
    final unitPrices = <String, double?>{};
    double? spent = 0;
    for (final name in steps) {
      final count = attempts[name]!;
      final delta = <String, double>{name: count * yieldFor(name)};
      double? cost = 0;
      for (final item in materials[name]!.entries) {
        final amount = item.value * count, ingredient = item.key;
        var used = amount;
        if (!attempts.containsKey(ingredient)) {
          used = math.min(amount, ownedLeft[ingredient] ?? 0);
          ownedLeft[ingredient] = (ownedLeft[ingredient] ?? 0) - used;
          if (amount > used) {
            final unit = unitPrices.putIfAbsent(
              ingredient,
              () => buy(ingredient),
            );
            bought[ingredient] = (bought[ingredient] ?? 0) + amount - used;
            cost = cost == null || unit == null
                ? null
                : cost + (amount - used) * unit;
          }
        }
        delta[ingredient] = (delta[ingredient] ?? 0) - used;
      }
      for (final item in delta.entries) {
        balance[item.key] = (balance[item.key] ?? 0) + item.value;
      }
      spent = spent == null || cost == null ? null : spent + cost;
      final stepValue = liquidation(delta), totalValue = liquidation(balance);
      stops.add((
        name: name,
        change: stepValue == null || cost == null ? null : stepValue - cost,
        gain: totalValue == null || spent == null ? null : totalValue - spent,
      ));
    }
    final baseline = liquidation(start);
    String? best;
    if (baseline != null &&
        stops.where((s) => marketable(s.name)).every((s) => s.gain != null)) {
      var high = 0.0;
      best = '';
      for (final stop in stops) {
        if (marketable(stop.name) && stop.gain! > high + 0.00001) {
          high = stop.gain!;
          best = stop.name;
        }
      }
    }
    final limits = <String, int>{};
    final finishValue = marketable(root) ? liquidation(balance) : null;
    if (finishValue != null && finishValue.isFinite) {
      // The target price can be unknown. All other shopping costs must be known.
      var knownCost = 0.0, missing = 0;
      for (final item in bought.entries) {
        final price = unitPrices[item.key];
        if (price == null || !price.isFinite) {
          missing++;
        } else {
          knownCost += item.value * price;
        }
      }
      for (final item in bought.entries) {
        final price = unitPrices[item.key];
        final known = price != null && price.isFinite;
        if (missing > (known ? 0 : 1)) continue;
        final otherCost = knownCost - (known ? price * item.value : 0);
        // Keep at least one silver of estimated profit on the whole craft.
        final cap = (finishValue - otherCost - 1) / item.value;
        if (cap.isFinite) limits[item.key] = math.max(0, cap.floor());
      }
    }
    return CraftStopComparison(
      baseline,
      stops,
      best,
      limits,
      purchases: Map.unmodifiable(bought),
    );
  }
}

class CraftStopComparison {
  const CraftStopComparison(
    this.sellIngredients,
    this.stops,
    this.best,
    this.maxBuyPrices, {
    this.purchases = const {},
  });
  final double? sellIngredients;
  final List<CraftStop> stops;
  final Map<String, int> maxBuyPrices;

  /// Units to buy after pooling shared requirements, making intermediates
  /// and consuming owned ingredients once. Prices do not imply availability.
  final Map<String, double> purchases;

  List<MarketSupplyGap> supplyGaps({
    required int? Function(String) stockFor,
    required bool Function(String) isNpc,
  }) {
    final short = <MarketSupplyGap>[], unknown = <MarketSupplyGap>[];
    for (final entry in purchases.entries) {
      if (isNpc(entry.key)) continue;
      final stock = stockFor(entry.key);
      if (stock != null && stock >= entry.value - 1e-8) continue;
      final gap = MarketSupplyGap(entry.key, entry.value, stock);
      (stock == null ? unknown : short).add(gap);
    }
    return short..addAll(unknown);
  }

  /// Empty means sell the starting ingredients. Null means prices are missing.
  final String? best;
}

class MarketSupplyGap {
  const MarketSupplyGap(this.name, this.quantity, this.stock);
  final String name;
  final double quantity;
  final int? stock;
  double? get missing => stock == null ? null : quantity - stock!;
}
