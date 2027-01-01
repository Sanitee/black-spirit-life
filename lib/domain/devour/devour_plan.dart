import 'dart:math' as math;

import '../opportunities/opportunity_market_models.dart';

const _normal = '65319';
const _faint = '767102';
const _refined = '767337';
const _dim = '760738';
const _resplendent = '767346';
const _early = [_normal, _faint, _refined, _dim];

const devourItemNames = {
  _normal: 'Origin of Dark Hunger',
  '65323': 'Essence of Devouring',
  _faint: 'Faint Origin of Dark Hunger',
  _refined: 'Refined Origin of Hunger',
  '767338': 'Refined Essence of Devouring',
  _resplendent: 'Resplendent Origin of Dark Hunger',
  '767347': 'Resplendent Essence of Devouring',
  _dim: '[Event] Dim Origin of Dark Hunger',
};

const devourEssenceIds = {
  _normal: '65323',
  _refined: '767338',
  _resplendent: '767347',
};

/// Event Dim Origins can be consumed from inventory only.
Set<String> devourMarketIds(int start, int target) => {
  if (start < target)
    for (final id in [
      if (start < 300) _normal,
      if (start < 300) _faint,
      if (start < 300) _refined,
      if (target > 300) _resplendent,
    ]) ...[id, ?devourEssenceIds[id]],
};

// Inclusive lower bounds for successive gains, from NA/EU Adventurer's
// Guide wikiNo=444. Refined doubles the ordinary gain, capped at +300
// (March 12 2026 correction, notice 9822). Resplendent is notice 9973.
// dart format off
const _normalBounds = [
  100, 102, 106, 109, 112, 116, 120, 125, 130, 136, 142, 149, 157,
  166, 176, 188, 197, 207, 218, 236, 255, 270, 292, 297, 298, 299,
];
const _faintBounds = [
  100, 105, 110, 118, 125, 135, 147, 164, 180, 206, 229, 268, 299,
];
const _dimBounds = [100, 105, 117, 137, 168, 210];
// dart format on

/// Stack excludes Valks' Cry and journal bonuses. Zero means ineligible.
int devourGain(String itemId, int stack) {
  if (stack < 100 || stack >= 350) return 0;
  if (stack >= 300) return itemId == _resplendent ? 1 : 0;
  int gain(List<int> bounds) =>
      bounds.length - bounds.lastIndexWhere((lower) => lower <= stack);
  return switch (itemId) {
    _normal => gain(_normalBounds),
    _faint => gain(_faintBounds),
    _refined => math.min(300 - stack, 2 * gain(_normalBounds)),
    _dim => gain(_dimBounds),
    _ => 0,
  };
}

final class DevourStep {
  const DevourStep(this.itemId, this.before, this.after, this.heated);

  /// Always the Origin consumed. [heated] requires four matching Essences.
  final String itemId;
  final int before;
  final int after;
  final bool heated;

  int get gain => after - before;
}

final class DevourSupply {
  const DevourSupply(
    this.itemId,
    this.ownedUsed,
    this.toBuy,
    this.totalSilver,
    this.maxUnitPrice,
  );

  final String itemId;
  final int ownedUsed;
  final int toBuy;
  final int totalSilver;
  final int maxUnitPrice;
}

final class DevourPlan {
  DevourPlan._(
    this.start,
    this.target,
    List<DevourStep> steps,
    Iterable<DevourSupply> supplies,
    Set<String> unknownIds,
  ) : steps = List.unmodifiable(steps),
      supplies = List.unmodifiable(supplies),
      unknownIds = Set.unmodifiable(unknownIds);

  final int start;
  final int target;
  final List<DevourStep> steps;
  final List<DevourSupply> supplies;

  /// These books could not be priced. Known empty books are excluded.
  final Set<String> unknownIds;

  int get end => steps.lastOrNull?.after ?? start;
  bool get reached => end >= target;
  int get totalSilver =>
      supplies.fold(0, (sum, line) => sum + line.totalSilver);
}

/// Minimize silver spent at actual ask levels, then overshoot, then uses.
/// Owned stock costs zero additional silver. If insufficient, find the
/// highest reachable stack and minimize the cost of reaching that instead.
DevourPlan planDevour({
  required int start,
  required int target,
  required Map<String, OpportunityMarketItem> items,
  required DateTime now,
  required Duration maxAge,
  Map<String, int> owned = const {},
}) {
  RangeError.checkValueInInterval(start, 100, 350, 'start');
  RangeError.checkValueInInterval(target, start, 350, 'target');
  final unknownIds = <String>{};
  final books = <String, List<OpportunityMarketLevel>>{};
  for (final id in devourMarketIds(start, target)) {
    final item = items[id];
    if (item == null ||
        item.itemId != id ||
        item.subId != 0 ||
        !item.bookIsFresh(now, maxAge) ||
        item.asks!.any((l) => l.price <= 0 || l.quantity < 0)) {
      unknownIds.add(id);
    } else if (!item.unlisted) {
      books[id] = item.asks!;
    }
  }

  List<DevourSupply> offers(String id, int limit) {
    final units = <DevourSupply>[];
    for (final source in [id, ?devourEssenceIds[id]]) {
      final count = source == id ? 1 : 4;
      units.addAll(
        _offers(source, count, limit, owned[source] ?? 0, books[source]),
      );
    }
    // Both streams are nondecreasing. Their cheapest k units are an exact
    // fill for k uses, independent of the order in which Origins are fed.
    // Prefer a whole Origin to heating when prices tie.
    units.sort((a, b) {
      final cost = a.totalSilver.compareTo(b.totalSilver);
      if (cost != 0 || a.itemId == b.itemId) return cost;
      return a.itemId == id ? -1 : 1;
    });
    return units;
  }

  final steps = <DevourStep>[];
  final supplies = <String, DevourSupply>{};
  var current = start;
  void consume(String id, DevourSupply unit) {
    final next = current + devourGain(id, current);
    steps.add(DevourStep(id, current, next, unit.itemId != id));
    current = next;
    final prev = supplies[unit.itemId];
    supplies[unit.itemId] = prev == null
        ? unit
        : DevourSupply(
            unit.itemId,
            prev.ownedUsed + unit.ownedUsed,
            prev.toBuy + unit.toBuy,
            prev.totalSilver + unit.totalSilver,
            math.max(prev.maxUnitPrice, unit.maxUnitPrice),
          );
  }

  final earlyTarget = math.min(target, 300);
  if (start < earlyTarget) {
    final tiers = [for (final id in _early) offers(id, earlyTarget - start)];
    final used = List.filled(_early.length, 0);
    for (final i in _bestOrder(start, earlyTarget, tiers)) {
      consume(_early[i], tiers[i][used[i]++]);
    }
  }

  // Every route above +300 has the same suffix and consumes disjoint stock.
  if (current >= 300 && current < target) {
    final needed = target - current;
    for (final unit in offers(_resplendent, needed).take(needed)) {
      consume(_resplendent, unit);
    }
  }
  return DevourPlan._(start, target, steps, supplies.values, unknownIds);
}

/// One whole Origin or a complete heat. Walk sorted asks once. A heat may
/// cross price levels or use leftover inventory, never mix different tiers.
/// Work is bounded by the stack gap even with millions of items in stock.
Iterable<DevourSupply> _offers(
  String id,
  int count,
  int limit,
  int inventory,
  List<OpportunityMarketLevel>? asks,
) sync* {
  final levels = [...?asks]..sort((a, b) => a.price.compareTo(b.price));
  var level = 0;
  var left = 0;
  var price = 0;
  for (var i = 0; i < limit; i++) {
    final use = inventory.clamp(0, count);
    inventory -= use;
    var need = count - use;
    var cost = 0;
    while (need > 0) {
      if (left == 0) {
        if (level == levels.length) return;
        final ask = levels[level++];
        price = ask.price;
        left = ask.quantity;
      }
      final take = math.min(left, need);
      cost += take * price;
      left -= take;
      need -= take;
    }
    yield DevourSupply(id, use, count - use, cost, price);
  }
}

/// One label per (stack, counts of normal, faint, refined). On a tie the
/// path using the fewest Dim Origins wins. It leaves more of the free stock
/// and uses fewer steps. A single cheapest prefix per stack would be wrong
/// because it could exhaust a tier that a later gain needs.
final class _Path {
  const _Path(
    this.prev,
    this.tier,
    this.stack,
    this.silver,
    this.counts,
    this.steps,
  );

  final _Path? prev;
  final int tier;
  final int stack;
  final int silver;
  // Each count fits a byte. At most 200 uses are possible before +300.
  final int counts;
  final int steps;
  int used(int i) => (counts >> (8 * i)) & 255;

  _Path advance(int i, int next, int cost) =>
      _Path(this, i, next, cost, counts + (1 << (8 * i)), steps + 1);

  bool beats(_Path other, int target) {
    if (stack < target || other.stack < target) {
      if (stack != other.stack) return stack > other.stack;
    }
    if (silver != other.silver) return silver < other.silver;
    if (stack != other.stack) return stack < other.stack;
    return steps < other.steps;
  }
}

Iterable<int> _bestOrder(
  int start,
  int target,
  List<List<DevourSupply>> tiers,
) {
  final paths = [
    for (var stack = start; stack < target; stack++) <int, _Path>{},
  ];
  final initial = _Path(null, -1, start, 0, 0, 0);
  paths.first[0] = initial;
  // Seed the search with feasible single-tier routes. A player with a
  // large inventory often has an exact free solution. This rules out paid
  // paths and longer routes immediately, without assuming any given order.
  var best = initial;
  for (var i = 0; i < tiers.length; i++) {
    var path = initial;
    for (final unit in tiers[i]) {
      final next = path.stack + devourGain(_early[i], path.stack);
      path = path.advance(i, next, path.silver + unit.totalSilver);
      if (path.stack >= target) break;
    }
    if (path.beats(best, target)) best = path;
  }
  for (var stack = start; stack < target; stack++) {
    final here = paths[stack - start];
    if (here.isEmpty) continue;
    final gains = [for (final id in _early) devourGain(id, stack)];
    for (final path in here.values) {
      for (var i = 0; i < tiers.length; i++) {
        final n = path.used(i);
        if (n == tiers[i].length) continue;
        final cost = path.silver + tiers[i][n].totalSilver;
        if (best.stack >= target && cost > best.silver) continue;
        if (best.stack == target &&
            cost == best.silver &&
            path.steps + 1 >= best.steps) {
          continue;
        }
        final next = stack + gains[i];
        final counts = path.counts + (1 << (8 * i));
        final key = counts & 0xffffff; // Omit the Dim count.
        if (next < target) {
          final old = paths[next - start][key];
          if (old != null && old.steps <= path.steps + 1) continue;
        }
        final candidate = path.advance(i, next, cost);
        if (candidate.beats(best, target)) best = candidate;
        if (next < target) paths[next - start][key] = candidate;
      }
    }
    here.clear();
  }

  final reversed = <int>[];
  for (var p = best; p.prev != null; p = p.prev!) {
    reversed.add(p.tier);
  }
  return reversed.reversed;
}
