part of 'profit_guide.dart';

/// One concrete allocation, expressed as craft counts per option per slot.
/// Runs are aligned at changes of formula, never at arbitrary unit boundaries.
class _Production {
  _Production(this.crafts, this.needs, this.slots);
  final int crafts;
  final Map<_Node, int> needs;
  final List<List<(_Node, int, int)>> slots;
  List<ProfitGuideBatch> batches() {
    if (slots.every((s) => s.length <= 1)) return [];
    final left = List.filled(slots.length, 0);
    final next = List.filled(slots.length, 0);
    final result = <ProfitGuideBatch>[];
    for (int done = 0; done < crafts;) {
      for (int i = 0; i < slots.length; i++) {
        if (left[i] == 0) left[i] = slots[i][next[i]++].$3;
      }
      final n = left.reduce(math.min);
      final inputs = <String, int>{};
      for (int i = 0; i < slots.length; i++) {
        final (node, q, _) = slots[i][next[i] - 1];
        inputs.update(node.name, (v) => v + q * n, ifAbsent: () => q * n);
        left[i] -= n;
      }
      result.add(ProfitGuideBatch(n, inputs));
      done += n;
    }
    return result;
  }
}

/// Enumerate integer partitions of each slot. Pool the resulting demand
/// before visiting the next node. Prune impossible branches immediately.
/// A state budget bounds pathological custom recipes with many choices.
ProfitGuidePlan? _combinations(
  _Graph graph,
  _Node root,
  List<_Level> bids,
  int demand,
  int limit,
  int incumbent,
) {
  final selected = <_Node, _Production>{};
  final demandByNode = <_Node, int>{};
  var budget = 12000;
  ProfitGuidePlan? best;
  int wanted = limit;
  void visit(int index) {
    if (--budget < 0) return;
    if (index < 0) {
      final option = graph.quote(
        root,
        bids,
        wanted,
        demand,
        selected: selected,
      );
      if (option != null &&
          (!graph.market.input.requiresGathering ||
              option.gathers.isNotEmpty) &&
          option._gain > incumbent) {
        best = option;
        incumbent = option._gain;
      }
      return;
    }
    final node = graph.order[index];
    final recipe = node.recipe;
    final units = demandByNode[node] ?? 0;
    if (node != root && (units == 0 || recipe == null)) {
      if (units <= node.capacity) visit(index - 1);
      return;
    }
    if (recipe == null) return;
    final low = node == root
        ? wanted
        : recipe.y.crafts(math.max(0, units - node.capacity));
    final high = node == root
        ? wanted
        : math.min(recipe.limit, recipe.y.crafts(units));
    if (high < low) return;
    final slots = [for (final row in recipe.choices) row.entries.toList()];
    final rows = [for (final _ in slots) <(_Node, int, int)>[]];
    final bill = <_Node, int>{};
    void portion(int crafts, int i, int j, int remaining) {
      if (--budget < 0) return;
      if (i == rows.length || crafts == 0) {
        selected[node] = _Production(crafts, bill, rows);
        visit(index - 1);
        selected.remove(node);
        return;
      }
      final e = slots[i][j], src = e.key, q = e.value;
      final used = demandByNode[src] ?? 0, previous = bill[src] ?? 0;
      final available =
          src.capacity + (src.recipe?.y.units(src.recipe!.limit) ?? 0) - used;
      final last = j + 1 == slots[i].length;
      final minCount = last ? remaining : 0;
      for (
        int n = math.min(remaining, available ~/ q);
        n >= minCount && budget > 0;
        n--
      ) {
        if (n > 0) {
          rows[i].add((src, q, n));
          bill[src] = previous + n * q;
          demandByNode[src] = used + n * q;
        }
        if (n == remaining) {
          portion(crafts, i + 1, 0, crafts);
        } else if (!last) {
          portion(crafts, i, j + 1, remaining - n);
        }
        if (n > 0) {
          rows[i].removeLast();
          if (previous == 0) {
            bill.remove(src);
          } else {
            bill[src] = previous;
          }
          demandByNode[src] = used;
        }
      }
    }

    for (int n = low; n <= high && budget > 0; n++) {
      portion(n, 0, 0, n);
    }
  }

  for (; wanted >= 1 && budget > 0; wanted--) {
    visit(graph.order.length - 1);
  }
  return best;
}
