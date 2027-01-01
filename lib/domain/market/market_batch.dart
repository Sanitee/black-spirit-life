import 'dart:math' as math;

/// One inventory key per physical item. Keep the actual saved spelling and
/// never add two historical spellings of a single holding together.
Map<String, String> batchInventoryAliases(
  Map<String, String> ids,
  Map<String, double> inventory,
) {
  final names = <String, String>{};
  for (final entry in inventory.entries) {
    final id = ids[entry.key];
    if (id == null || id.isEmpty || id == '0' || entry.value <= 0) continue;
    final prior = names[id];
    if (prior == null || inventory[prior]! < entry.value) {
      names[id] = entry.key;
    }
  }
  return names;
}

/// One copy of the replacement book serves both the shopping list and the
/// inventory estimate. Purchases get the cheapest asks first. When replacement
/// runs out, only already owned units can use the remaining bids as a proxy.
class BatchStock {
  BatchStock({
    required List asks,
    required List bids,
    required this.owned,
    required bool buy,
    int? vendor,
  }) {
    final limit = buy ? 1000000000 : owned;
    void add(int price, int amount) {
      final n = math.min(amount, limit - capacity);
      if (n <= 0 || price <= 0) return;
      levels.add([price, n]);
      capacity += n;
    }

    for (final List offer in asks) {
      if (vendor != null && (offer[0] as int) >= vendor) break;
      add(offer[0], offer[1]);
    }
    listings = capacity;
    if (vendor != null) add(vendor, limit);
    replaceable = capacity;
    var left = owned;
    for (final List bid in bids) {
      if (left <= 0 || capacity >= limit) break;
      final n = math.min(left, bid[1] as int);
      add(bid[0], n);
      left -= n;
    }
  }
  final int owned;
  final levels = <List<int>>[];
  int capacity = 0;
  late final int listings, replaceable;
}

/// Each stack is consumed in order, starting with held stock when enabled.
class BatchIngredient {
  const BatchIngredient(this.name, this.units, this.levels, {this.base});
  final String name;
  final String? base;
  final int units;
  final List<(int, int)> levels; // (unit price, available units)
}

/// A range of whole crafts with one formula. Offsets are zero based, end exclusive.
class MarketBatch {
  const MarketBatch(this.start, this.end, this.ingredients);
  final int start, end;
  final List<BatchIngredient> ingredients;
  int get count => end - start;
  Map<String, int> get units {
    final amounts = <String, int>{};
    for (final item in ingredients) {
      amounts.update(
        item.name,
        (old) => old + item.units,
        ifAbsent: () => item.units,
      );
    }
    return amounts;
  }
}

typedef _Run = ({int crafts, int cost, BatchIngredient item});

/// A price level can end partway through a craft. Carry the remainder into the
/// next price of the same item, never into another grade's recipe.
Iterable<_Run> _lots(BatchIngredient item) sync* {
  final q = item.units;
  int left = q, carried = 0;
  for (final (price, available) in item.levels) {
    var units = available;
    if (left < q) {
      final take = math.min(left, units);
      units -= take;
      left -= take;
      carried += price * take;
      if (left > 0) continue;
      yield (crafts: 1, cost: carried, item: item);
      carried = 0;
      left = q;
    }
    if (units >= q) {
      yield (crafts: units ~/ q, cost: q * price, item: item);
    }
    final tail = units % q;
    left -= tail;
    carried += price * tail;
  }
}

/// Merge by marginal cost. Keeping one head per stack also respects the
/// order of bid-only valuations when there is no replacement listing.
List<_Run> _cheapest(
  List<BatchIngredient> row,
  int limit, [
  BatchIngredient? first,
]) {
  final stacks = [
    for (final item in row)
      if (item.units > 0) _lots(item).iterator,
  ]..removeWhere((s) => !s.moveNext());
  final runs = <_Run>[];
  while (limit > 0 && stacks.isNotEmpty) {
    var best = stacks.first;
    for (final s in stacks) {
      if (s.current.item == first ||
          best.current.item != first && s.current.cost < best.current.cost) {
        best = s;
      }
    }
    runs.add(best.current);
    limit -= best.current.crafts;
    if (!best.moveNext()) stacks.remove(best);
  }
  return runs;
}

int marketNetSilver(int gross, int rate) =>
    gross ~/ 100000 * rate + (gross % 100000) * rate ~/ 100000;

/// Normalize the mastery table's decimal precision once. For example, an
/// average of 2.635 across 600 crafts gives exactly 1,581 whole items.
const _scale = 100000000;
const _safeUnits = 92233720367;
int _yieldUnits(double rate) {
  if (!rate.isFinite || rate <= 0) return 0;
  return (rate * _scale).round();
}

int _units(int n, int y) {
  if (n <= 0 || y <= 0) return 0;
  final whole = n * (y ~/ _scale);
  final rest = y % _scale;
  if (n <= _safeUnits) return whole + n * rest ~/ _scale;
  return whole + (n ~/ _scale) * rest + (n % _scale) * rest ~/ _scale;
}

int _capacity(int available, int y) {
  if (available < 0 || y <= 0) return 0;
  // floor(n*y/scale) <= available iff n*y < (available + 1)*scale.
  if (available < _safeUnits) return ((available + 1) * _scale - 1) ~/ y;
  return (((BigInt.from(available) + BigInt.one) * BigInt.from(_scale) -
              BigInt.one) ~/
          BigInt.from(y))
      .toInt();
}

int marketBatchOutput(int crafts, double yieldRate) =>
    _units(crafts, _yieldUnits(yieldRate));

/// Largest attempt count for which all estimated whole units can sell.
int marketBatchCapacity(int units, double yieldRate) =>
    _capacity(units, _yieldUnits(yieldRate));

typedef _PriceSpan = ({int end, int spend, int perCraft});

/// Custom recipes can use the same material in several slots. Reserve the
/// constrained rows first, then price the remainder of each physical stack.
/// A separate path keeps ordinary, disjoint market listings on the fast merge.
class _Allocation {
  _Allocation(this.slots) : order = List.generate(slots.length, (i) => i) {
    order.sort((a, b) => slots[a].length.compareTo(slots[b].length));
    final flexible = <String>{};
    for (final i in order.where((i) => slots[i].length > 1)) {
      for (final item in slots[i]) {
        if (!flexible.add(item.name)) competing = true;
      }
    }
  }
  bool competing = false;
  final List<List<BatchIngredient>> slots;
  final List<int> order;

  static bool declines(BatchIngredient item) {
    for (int i = 1; i < item.levels.length; i++) {
      if (item.levels[i].$1 < item.levels[i - 1].$1) return true;
    }
    return false;
  }

  BatchIngredient _remaining(BatchIngredient item, int used) {
    if (used == 0) return item;
    final levels = <(int, int)>[];
    for (final (price, n) in item.levels) {
      final skip = math.min(n, used);
      used -= skip;
      if (skip < n) levels.add((price, n - skip));
    }
    return BatchIngredient(item.name, item.units, levels, base: item.base);
  }

  int? _amount(List<_Run> runs, int n) {
    int total = 0;
    for (final r in runs) {
      final used = math.min(r.crafts, n);
      total += r.cost * used;
      n -= used;
      if (n == 0) return total;
    }
    return null;
  }

  MarketBatchPlan? quote(int count) {
    var best = _allocate(count, order);
    if (!competing) return best;
    // Alternative rows sharing stock can have different fallback prices.
    // Try each as the first flexible choice, with fixed inputs reserved.
    final flexible = order.where((i) => slots[i].length > 1).toList();
    for (final i in flexible.skip(1)) {
      final p = _allocate(count, [
        ...order.take(order.length - flexible.length),
        i,
        ...flexible.where((j) => j != i),
      ]);
      if (p != null && (best == null || p.cost(count) < best.cost(count))) {
        best = p;
      }
    }
    return best;
  }

  MarketBatchPlan? _allocate(int count, List<int> priority) {
    final reserved = <String, int>{};
    final rows = List<List<_Run>>.filled(slots.length, const []);
    for (final i in priority) {
      final options = [
        for (final item in slots[i]) _remaining(item, reserved[item.name] ?? 0),
      ];
      var selected = _cheapest(options, count);
      var cost = _amount(selected, count);
      if (cost == null) return null;
      // Falling bids can make a whole run cheaper than repeatedly picking
      // the cheapest next craft. Compare those runs at the actual quantity.
      if (options.length > 1) {
        for (final first in options.where(declines)) {
          final alt = _cheapest(options, count, first);
          final bill = _amount(alt, count);
          if (bill != null && bill < cost!) {
            selected = alt;
            cost = bill;
          }
        }
      }
      int left = count;
      for (final run in selected) {
        final units = math.min(left, run.crafts) * run.item.units;
        reserved.update(run.item.name, (n) => n + units, ifAbsent: () => units);
        left -= math.min(left, run.crafts);
      }
      rows[i] = selected;
    }
    return MarketBatchPlan._merge(rows, count);
  }
}

class MarketBatchPlan {
  MarketBatchPlan._(
    this.limit,
    this._prices,
    this._batches, [
    this._allocation,
  ]);
  final int limit;
  final List<_PriceSpan> _prices;
  final List<MarketBatch> _batches;
  final _Allocation? _allocation;
  MarketBatchPlan? _last;

  /// Build a small number of price spans even for millions of open orders.
  static MarketBatchPlan? build(List<List<BatchIngredient>> slots, int demand) {
    if (slots.isEmpty || demand <= 0) return null;
    final seen = <String>{};
    bool adaptive = false;
    for (final slot in slots) {
      final row = <String>{};
      for (final item in slot) {
        if (!row.add(item.name)) return null;
        if (!seen.add(item.name) ||
            slot.length > 1 && _Allocation.declines(item)) {
          adaptive = true;
        }
      }
    }
    if (!adaptive) {
      return _merge([
        for (final slot in slots) _cheapest(slot, demand),
      ], demand);
    }
    final allocation = _Allocation(slots);
    var best = allocation.quote(demand);
    int hi = demand;
    while ((best?.limit ?? 0) < hi) {
      final mid = ((best?.limit ?? 0) + hi + 1) ~/ 2;
      final attempt = allocation.quote(mid);
      if (attempt == null) {
        hi = mid - 1;
      } else {
        best = attempt;
      }
    }
    return best == null
        ? null
        : MarketBatchPlan._(
            best.limit,
            best._prices,
            best._batches,
            allocation,
          );
  }

  static MarketBatchPlan? _merge(List<List<_Run>> runs, int demand) {
    final rows = <Iterator<_Run>>[];
    final ends = <int>[];
    for (final slot in runs) {
      final it = slot.iterator;
      if (!it.moveNext()) return null;
      rows.add(it);
      ends.add(it.current.crafts);
    }
    var start = 0, spend = 0;
    final prices = <_PriceSpan>[];
    final batches = <MarketBatch>[];
    while (start < demand) {
      final end = math.min(demand, ends.reduce(math.min));
      final cost = rows.fold<int>(0, (v, r) => v + r.current.cost);
      spend += (end - start) * cost;
      prices.add((end: end, spend: spend, perCraft: cost));
      final items = [for (final row in rows) row.current.item];
      var from = start;
      if (batches.isNotEmpty &&
          items.indexed.every((e) => batches.last.ingredients[e.$1] == e.$2)) {
        from = batches.removeLast().start;
      }
      batches.add(MarketBatch(from, end, items));
      start = end;
      for (int i = 0; i < rows.length; i++) {
        if (ends[i] != end) continue;
        if (!rows[i].moveNext()) return MarketBatchPlan._(end, prices, batches);
        ends[i] += rows[i].current.crafts;
      }
    }
    return MarketBatchPlan._(start, prices, batches);
  }

  MarketBatchPlan _at(int count) {
    if (_allocation == null || count <= 0 || count == limit) return this;
    if (_last?.limit == count) return _last!;
    return _last = _allocation.quote(count) ?? this;
  }

  Iterable<MarketBatch> batches(int count) sync* {
    for (final b in _at(count)._batches) {
      if (b.start >= count) break;
      yield b.end <= count ? b : MarketBatch(b.start, count, b.ingredients);
    }
  }

  int cost(int count) {
    final plan = _at(count);
    if (_allocation != null && plan == this && count < limit) {
      return prefixCost(limit, count);
    }
    final s = plan._prices.firstWhere((s) => s.end >= count);
    return s.spend - (s.end - count) * s.perCraft;
  }

  /// Incremental batch totals must follow the selected order's formula,
  /// even if a smaller, separately optimized order would use another grade.
  int prefixCost(int selected, int count) {
    if (_allocation == null) return this.cost(count);
    final amounts = <String, int>{};
    for (final b in batches(selected)) {
      if (b.start >= count) break;
      for (final item in b.ingredients) {
        final n = item.units * (math.min(b.end, count) - b.start);
        amounts.update(item.name, (v) => v + n, ifAbsent: () => n);
      }
    }
    int cost = 0;
    for (final slot in _allocation.slots) {
      for (final item in slot) {
        int left = amounts.remove(item.name) ?? 0;
        for (final (price, n) in item.levels) {
          if (left == 0) break;
          final q = math.min(left, n);
          cost += q * price;
          left -= q;
        }
        if (left > 0) throw StateError('Insufficient volume for this batch');
      }
    }
    return cost;
  }

  /// Maximize total net silver. A constant-price span with integer output
  /// is monotone. With fractional yield, check the exact cumulative floor,
  /// including the interior of a span and crafts straddling a bid boundary.
  int bestCount(double yieldRate, int rate, List<(int, int)> bids) {
    if (_allocation == null) return _bestFixed(yieldRate, rate, bids);
    final available = bids.fold<int>(0, (n, b) => n + b.$2);
    final max = math.min(limit, marketBatchCapacity(available, yieldRate));
    if (max == 0) return 0;
    final candidates = <int>{1, max, _bestFixed(yieldRate, rate, bids)};
    if (max <= 96) {
      candidates.addAll(List.generate(max, (i) => i + 1));
    } else {
      // Reprice stock, sales and grade-switch boundaries for the exact size.
      void around(int n) {
        candidates.addAll([n - 1, n, n + 1]);
      }

      int sold = 0;
      for (final b in bids) {
        sold += b.$2;
        around(marketBatchCapacity(sold, yieldRate));
      }
      for (final s in _prices) {
        around(s.end);
      }
      for (final row in _allocation.slots) {
        for (final item in row) {
          if (item.units <= 0) continue;
          int quantity = 0;
          for (final level in item.levels) {
            quantity += level.$2;
            around(quantity ~/ item.units);
          }
        }
      }
    }
    int best = 0, gain = 0;
    for (final n in candidates) {
      if (n < 1 || n > max) continue;
      int left = marketBatchOutput(n, yieldRate), gross = 0;
      for (final (price, units) in bids) {
        final take = math.min(units, left);
        gross += take * price;
        left -= take;
        if (left == 0) break;
      }
      final value = marketNetSilver(gross, rate) - cost(n);
      if (best == 0 || value > gain || value == gain && n < best) {
        gain = value;
        best = n;
      }
    }
    return best;
  }

  int _bestFixed(double yieldRate, int rate, List<(int, int)> bids) {
    int best = 0, gain = 0, sold = 0, gross = 0, first = 1, index = 0;
    final y = _yieldUnits(yieldRate);
    if (y <= 0) return 0;
    final low = y ~/ _scale;
    final whole = y % _scale == 0;
    for (final (price, volume) in bids) {
      final available = sold + volume;
      final lastAtPrice = _capacity(available, y);
      while (first <= limit) {
        final s = _prices[index];
        final last = math.min(s.end, lastAtPrice);
        if (last < first) break;
        // The first craft in a new bid may also use the previous bid's
        // remaining units. Gross and sold carry those units into the total.
        // Skip interior quantities only when even the smallest output
        // covers the cost, or even the largest cannot cover it.
        final monotone =
            whole ||
            marketNetSilver(price * low, rate) >= s.perCraft ||
            marketNetSilver(price * (low + 1), rate) < s.perCraft;
        final step = monotone && last > first ? last - first : 1;
        for (int n = first; n <= last; n += step) {
          final revenue = gross + (_units(n, y) - sold) * price;
          final value =
              marketNetSilver(revenue, rate) -
              (s.spend - (s.end - n) * s.perCraft);
          if (best == 0 || value > gain) {
            best = n;
            gain = value;
          }
        }
        first = last + 1;
        if (last == s.end) index++;
      }
      if (first > limit) break;
      sold = available;
      gross += price * volume;
    }
    return best;
  }
}
