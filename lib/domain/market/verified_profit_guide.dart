import 'dart:math' as math;

import 'profit_guide.dart';

/// Independent of the search's estimates, cost curves and rounding helpers.
/// Every published instruction must balance against the original order book.
List<ProfitGuidePlan> verifiedProfitGuides(ProfitGuideInput input) {
  final check = ProfitGuideVerifier(input);
  return findProfitGuides(input).where(check.accepts).toList();
}

typedef ProfitGuideChoice = ({ProfitGuidePlan best, ProfitGuidePlan? fewer});

/// Compare two *identical sales* in this snapshot. Only buy routes have
/// directly comparable effort. Extra gathering, extra ingredient changes or
/// an extra trip to a vendor could undo the benefit of fewer operations.
bool isSimplerGuide(ProfitGuidePlan best, ProfitGuidePlan other) {
  if (best.direct ||
      other.direct ||
      best.holding != null ||
      other.holding != null ||
      best.gathers.isNotEmpty ||
      other.gathers.isNotEmpty ||
      other.name != best.name ||
      best.sold != other.sold ||
      best.gross != other.gross ||
      best.net != other.net ||
      best.minBid != other.minBid ||
      other.steps.length + other.buys.length >=
          best.steps.length + best.buys.length ||
      other.buys.length > best.buys.length ||
      other.buys.any((b) => b.npc) && !best.buys.any((b) => b.npc)) {
    return false;
  }
  int changes(ProfitGuidePlan p) =>
      p.steps.fold(0, (n, s) => n + math.max(0, s.batches.length - 1));
  // Keep at least 90% of estimated profit and skip at least 20% of crafts.
  final gain = best.gainOverOrders;
  return gain > 0 &&
      other.gainOverOrders <= gain &&
      other.gainOverOrders >= gain - gain ~/ 10 &&
      other.totalCrafts * 5 <= best.totalCrafts * 4 &&
      changes(other) <= changes(best);
}

/// Keep the original ranking. Replay only the potentially useful alternatives
/// against the same stock, NPC prices, yields, orders and tax as the winner.
List<ProfitGuideChoice> verifiedGuideChoices(ProfitGuideInput input) {
  final check = ProfitGuideVerifier(input);
  final previous = <String, List<ProfitGuidePlan>>{};
  final best = findProfitGuides(
    input,
    onSuperseded: (plan) {
      if (plan.holding == null && plan.gathers.isEmpty) {
        (previous[plan.name] ??= []).add(plan);
      }
    },
  );
  ProfitGuidePlan? shortcut(ProfitGuidePlan winner) {
    ProfitGuidePlan? fewest;
    for (final option
        in previous[winner.name]?.reversed ?? const <ProfitGuidePlan>[]) {
      if (!isSimplerGuide(winner, option) || !check.accepts(option)) continue;
      if (fewest == null || option.totalCrafts < fewest.totalCrafts) {
        fewest = option;
      }
    }
    return fewest;
  }

  return [
    for (final p in best)
      if (check.accepts(p)) (best: p, fewer: shortcut(p)),
  ];
}

class ProfitGuideVerifier {
  ProfitGuideVerifier(this.data) {
    for (final e in data.vendors.entries) {
      if (e.value > 0) {
        vendors.update(
          key(e.key),
          (old) => math.min(old, e.value),
          ifAbsent: () => e.value,
        );
      }
    }
    blocked.addAll(data.excluded.map(key));
    blocked.addAll(vendors.keys);
    blocked.addAll(data.catalog.keys.map(key));
  }
  final ProfitGuideInput data;
  final vendors = <String, int>{};
  final blocked = <String>{};

  String key(String name) {
    final id = data.ids[name];
    return id == null || id.isEmpty || id == '0' ? name : id;
  }

  /// Replay each level exactly once, in executable order. No last-price
  /// extrapolation. Numeric intermediates cannot overflow a signed 64-bit int.
  (BigInt, int)? _fill(String id, int quantity, {bool sell = false}) {
    final book = data.books[id];
    final index = sell ? 1 : 0;
    if (book is! List ||
        book.length <= index ||
        book[index] is! List ||
        quantity <= 0) {
      return null;
    }
    final levels =
        <List<int>>[
          for (final row in book[index] as List)
            if (row case [
              final int price,
              final int qty,
            ] when price > 0 && qty > 0)
              [price, qty],
        ]..sort(
          (a, b) =>
              sell ? b.first.compareTo(a.first) : a.first.compareTo(b.first),
        );
    var total = BigInt.zero;
    for (final level in levels) {
      final used = math.min(quantity, level.last);
      total += BigInt.from(used) * BigInt.from(level.first);
      quantity -= used;
      if (quantity == 0) return (total, level.first);
    }
    return null;
  }

  BigInt _net(BigInt gross) =>
      gross * BigInt.from(data.rate) ~/ BigInt.from(100000);

  bool _recipe(ProfitGuideRecipe r, int count, Map<String, int> supplies) {
    final left = <String, int>{};
    for (final e in supplies.entries) {
      if (e.value <= 0 || e.value % count != 0) return false;
      left.update(
        key(e.key),
        (n) => n + e.value ~/ count,
        ifAbsent: () => e.value ~/ count,
      );
    }
    // A single ingredient can be valid in several rows. Match each row
    // once, including paired inputs, rather than greeding the first match.
    final rows = [
      for (final slot in r.slots)
        [
          for (final e in slot.entries)
            if (e.value > 0 && left.containsKey(key(e.key)))
              (key(e.key), e.value),
        ],
    ]..sort((a, b) => a.length.compareTo(b.length));
    bool place(int index) {
      if (index == rows.length) return left.values.every((n) => n == 0);
      for (final (id, q) in rows[index]) {
        final n = left[id]!;
        if (n < q) continue;
        left[id] = n - q;
        if (place(index + 1)) return true;
        left[id] = n;
      }
      return false;
    }

    return rows.isNotEmpty && place(0);
  }

  bool accepts(ProfitGuidePlan p) {
    if (data.rate < 1 ||
        data.rate > 100000 ||
        p.sold < 1 ||
        (data.requiresGathering && p.gathers.isEmpty) ||
        (p.direct ? p.holding == null : p.steps.last.name != p.name) ||
        p.holding?.name != data.startItem) {
      return false;
    }
    final supply = <String, int>{};
    final acquired = <(String, String)>{};
    final target = key(p.name);
    var cost = BigInt.zero;
    var charged = BigInt.zero;
    void put(String id, int q) =>
        supply.update(id, (v) => v + q, ifAbsent: () => q);
    if (p.holding case final h?) {
      if (h.amount != data.amount ||
          h.used < 0 ||
          h.used > h.amount ||
          p.direct != (h.used == 0)) {
        return false;
      }
      final id = key(h.name);
      if (p.direct != (id == target)) return false;
      final book = data.books[id];
      int demand = 0;
      if (book is List && book.length > 1 && book[1] is List) {
        for (final v in book[1] as List) {
          if (v case [
            final int price,
            final int qty,
          ] when price > 0 && qty > 0) {
            demand += qty;
          }
        }
      }
      final sale = _fill(id, math.min(h.amount, demand), sell: true);
      if (_net(sale?.$1 ?? BigInt.zero) != BigInt.from(h.baseline)) {
        return false;
      }
      if (p.direct && p.sold != math.min(h.amount, demand)) return false;
      if (h.sold != (p.direct ? 0 : math.min(h.amount - h.used, demand))) {
        return false;
      }
      final left = _fill(id, h.sold, sell: true);
      if ((left?.$1 ?? BigInt.zero) != BigInt.from(h.gross) ||
          (left?.$2 ?? 0) != h.minBid ||
          _net(BigInt.from(h.gross)) != BigInt.from(h.net)) {
        return false;
      }
      blocked.add(id);
      put(id, h.amount - h.sold);
    }
    for (final b in p.buys) {
      if (data.startItem != null && key(data.startItem!) == key(b.name)) {
        return false;
      }
      final id = key(b.name);
      if (id == target ||
          b.quantity < 1 ||
          b.cost < 1 ||
          !acquired.add((id, b.npc ? 'npc' : 'market'))) {
        return false;
      }
      if (b.npc) {
        if (vendors[id] != b.maxAsk ||
            BigInt.from(b.quantity) * BigInt.from(b.maxAsk) !=
                BigInt.from(b.cost)) {
          return false;
        }
      } else {
        final price = _fill(id, b.quantity);
        if (price == null ||
            price.$1 != BigInt.from(b.cost) ||
            price.$2 != b.maxAsk) {
          return false;
        }
        if (vendors[id] != null && b.maxAsk > vendors[id]!) return false;
      }
      put(id, b.quantity);
      cost += BigInt.from(b.cost);
    }
    if (cost != BigInt.from(p.cost)) return false;
    var forgone = BigInt.zero;
    for (final g in p.gathers) {
      final id = key(g.name);
      if (!data.gathering ||
          !data.gatherable.contains(g.name) ||
          blocked.contains(id) ||
          g.quantity <= 0 ||
          g.quantity > data.gatherLimit ||
          !acquired.add((id, 'gather'))) {
        return false;
      }
      int covered = 0;
      final book = data.books[id];
      if (book is List && book.length > 1 && book[1] is List) {
        for (final row in book[1] as List) {
          if (row case [
            final int price,
            final int qty,
          ] when price > 0 && qty > 0) {
            covered += math.min(qty, g.quantity - covered);
          }
        }
      }
      final sale = _fill(id, covered, sell: true);
      final net = _net(sale?.$1 ?? BigInt.zero);
      forgone += net;
      final partial = covered < g.quantity;
      if (partial != (g.value == null) ||
          g.partialQuantity != (partial ? covered : 0) ||
          (!partial && g.partialSale != 0) ||
          BigInt.from(g.coveredValue) != net) {
        return false;
      }
      put(id, g.quantity);
    }
    for (final s in p.steps) {
      final id = key(s.name);
      final r = data.catalog[s.name];
      if (r == null ||
          r.method != s.method ||
          s.crafts <= 0 ||
          s.cost < 0 ||
          !acquired.add((id, 'craft'))) {
        return false;
      }
      final made =
          BigInt.from((r.yieldRate * 100000000).round()) *
          BigInt.from(s.crafts) ~/
          BigInt.from(100000000);
      if (made != BigInt.from(s.produced)) return false;
      final batches = s.batches.isEmpty
          ? [ProfitGuideBatch(s.crafts, s.inputs)]
          : s.batches;
      var count = 0;
      final totals = <String, int>{};
      for (final batch in batches) {
        if (batch.crafts <= 0 || !_recipe(r, batch.crafts, batch.inputs)) {
          return false;
        }
        count += batch.crafts;
        for (final e in batch.inputs.entries) {
          final source = key(e.key);
          if (source == id || (supply[source] ?? 0) < e.value) return false;
          put(source, -e.value);
          totals.update(e.key, (n) => n + e.value, ifAbsent: () => e.value);
        }
      }
      if (count != s.crafts ||
          totals.length != s.inputs.length ||
          s.inputs.entries.any((e) => totals[e.key] != e.value)) {
        return false;
      }
      put(id, s.produced);
      charged += BigInt.from(s.cost);
    }
    if (p.holding case final h? when !p.direct) {
      if (supply[key(h.name)] != h.amount - h.sold - h.used) return false;
    }
    if (charged != cost || (supply[target] ?? 0) < p.sold) return false;
    put(target, -p.sold);
    for (final e in p.surplus.entries) {
      if (e.value <= 0) return false;
      put(key(e.key), -e.value);
    }
    if (supply.values.any((n) => n != 0)) return false;
    final proceeds = _fill(target, p.sold, sell: true);
    return proceeds != null &&
        proceeds.$2 == p.minBid &&
        proceeds.$1 == BigInt.from(p.gross) &&
        _net(proceeds.$1) == BigInt.from(p.net) &&
        p.net > p.cost &&
        (p.direct ? p.profit == 0 : BigInt.from(p.profit) > forgone);
  }
}
