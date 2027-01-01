import 'dart:math' as math;

import 'market_batch.dart'
    show marketBatchCapacity, marketBatchOutput, marketNetSilver;

part 'profit_guide_combinations.dart';

/// Per physical item, across the entire route. No yields per hour are assumed.
const profitGuideGatherLimit = 20000;

/// Buy excludes gathering, Gather requires at least one gathered input
/// (and can still include purchases). Any compares both for each product.
enum ProfitGuideSource { any, buy, gather }

class ProfitGuideInput {
  const ProfitGuideInput({
    required this.catalog,
    required this.ids,
    required this.vendors,
    required this.books,
    required this.rate,
    this.gatherable = const {},
    this.excluded = const {},
    this.source = ProfitGuideSource.buy,
    this.gatherLimit = profitGuideGatherLimit,
    this.depth = 2,
    this.targets,
    this.startItem,
    this.amount = 0,
  });
  final Map<String, ProfitGuideRecipe> catalog;
  final Map<String, String> ids;
  final Map<String, int> vendors;

  /// One regional file, indexed by market ID. Values are [asks, bids, ...].
  final Map books;
  final int rate, depth, gatherLimit;
  final Set<String> gatherable, excluded;
  final Set<String>? targets;
  final String? startItem;
  final int amount;
  final ProfitGuideSource source;
  bool get gathering => source != ProfitGuideSource.buy;
  bool get requiresGathering => source == ProfitGuideSource.gather;
}

class ProfitGuideRecipe {
  const ProfitGuideRecipe({
    required this.slots,
    required this.yieldRate,
    required this.method,
  });

  /// Each entry is one required ingredient. Each choice supplies a whole craft.
  final List<Map<String, int>> slots;
  final double yieldRate;
  final String method;
}

typedef _Json = Map<String, dynamic>;
Map<String, int> _quantities(Object? raw) => Map<String, int>.from(raw as Map);
List<T> _list<T>(Object? raw, T Function(_Json) decode) => [
  for (final item in raw as List) decode(_Json.from(item as Map)),
];

class ProfitGuideBuy {
  const ProfitGuideBuy(
    this.name,
    this.quantity,
    this.cost,
    this.maxAsk,
    this.npc,
  );
  factory ProfitGuideBuy.fromJson(Map<String, dynamic> m) => ProfitGuideBuy(
    m['name'],
    m['quantity'],
    m['cost'],
    m['maxAsk'],
    m['npc'],
  );
  final String name;
  final int quantity, cost, maxAsk;
  final bool npc;
  Map<String, dynamic> toJson() => {
    'name': name,
    'quantity': quantity,
    'cost': cost,
    'maxAsk': maxAsk,
    'npc': npc,
  };
}

class ProfitGuideGather {
  const ProfitGuideGather(
    this.name,
    this.quantity,
    this.value, {
    this.partialSale = 0,
    this.partialQuantity = 0,
  });
  factory ProfitGuideGather.fromJson(Map<String, dynamic> m) =>
      ProfitGuideGather(
        m['name'],
        m['quantity'],
        m['value'],
        partialSale: m['partialSale'] ?? 0,
        partialQuantity: m['partialQuantity'] ?? 0,
      );
  final String name;
  final int quantity;

  /// Proceeds of selling the same items, only when enough buyers exist.
  final int? value;
  final int partialSale, partialQuantity;
  int get coveredValue => value ?? partialSale;
  Map<String, dynamic> toJson() => {
    'name': name,
    'quantity': quantity,
    'value': value,
    if (partialQuantity > 0) 'partialSale': partialSale,
    if (partialQuantity > 0) 'partialQuantity': partialQuantity,
  };
}

class ProfitGuideBatch {
  const ProfitGuideBatch(this.crafts, this.inputs);
  factory ProfitGuideBatch.fromJson(Map<String, dynamic> m) =>
      ProfitGuideBatch(m['crafts'], _quantities(m['inputs']));
  final int crafts;
  final Map<String, int> inputs;
  Map<String, dynamic> toJson() => {'crafts': crafts, 'inputs': inputs};
}

class ProfitGuideStep {
  const ProfitGuideStep(
    this.name,
    this.method,
    this.crafts,
    this.produced,
    this.cost,
    this.inputs, [
    this.batches = const [],
  ]);
  factory ProfitGuideStep.fromJson(Map<String, dynamic> m) => ProfitGuideStep(
    m['name'],
    m['method'],
    m['crafts'],
    m['produced'],
    m['cost'],
    _quantities(m['inputs']),
    _list(m['batches'] ?? const [], ProfitGuideBatch.fromJson),
  );
  final String name, method;
  final int crafts, produced;

  /// New purchases charged to this step. Earlier production is not charged twice.
  final int cost;
  final Map<String, int> inputs;

  /// Input totals per run. Empty when no ingredient change is needed.
  final List<ProfitGuideBatch> batches;
  Map<String, dynamic> toJson() => {
    'name': name,
    'method': method,
    'crafts': crafts,
    'produced': produced,
    'cost': cost,
    'inputs': inputs,
    if (batches.isNotEmpty) 'batches': batches.map((x) => x.toJson()).toList(),
  };
}

/// Valuation of a specified starting stack. Compare complete outcomes:
/// only the leftover units with waiting buyers can still be sold.
class ProfitGuideHolding {
  const ProfitGuideHolding(
    this.name,
    this.amount,
    this.used,
    this.baseline,
    this.sold,
    this.gross,
    this.net,
    this.minBid,
  );
  factory ProfitGuideHolding.fromJson(Map<String, dynamic> m) =>
      ProfitGuideHolding(
        m['name'],
        m['amount'],
        m['used'],
        m['baseline'],
        m['sold'],
        m['gross'],
        m['net'],
        m['minBid'],
      );
  final String name;
  final int amount, used, baseline, sold, gross, net, minBid;
  Map<String, dynamic> toJson() => {
    'name': name,
    'amount': amount,
    'used': used,
    'baseline': baseline,
    'sold': sold,
    'gross': gross,
    'net': net,
    'minBid': minBid,
  };
}

class ProfitGuidePlan {
  const ProfitGuidePlan({
    required this.name,
    required this.sold,
    required this.gross,
    required this.net,
    required this.cost,
    required this.minBid,
    required this.buys,
    required this.gathers,
    required this.steps,
    required this.surplus,
    this.holding,
  });
  factory ProfitGuidePlan.fromJson(Map<String, dynamic> m) => ProfitGuidePlan(
    name: m['name'],
    sold: m['sold'],
    gross: m['gross'],
    net: m['net'],
    cost: m['cost'],
    minBid: m['minBid'],
    buys: _list(m['buys'], ProfitGuideBuy.fromJson),
    gathers: _list(m['gathers'], ProfitGuideGather.fromJson),
    steps: _list(m['steps'], ProfitGuideStep.fromJson),
    surplus: _quantities(m['surplus']),
    holding: m['holding'] == null
        ? null
        : ProfitGuideHolding.fromJson(m['holding']),
  );
  final String name;
  final int sold, gross, net, cost, minBid;
  final List<ProfitGuideBuy> buys;
  final List<ProfitGuideGather> gathers;
  final List<ProfitGuideStep> steps;
  final Map<String, int> surplus;
  final ProfitGuideHolding? holding;
  bool get direct => steps.isEmpty;
  int get crafts => direct ? 0 : steps.last.crafts;
  int get totalCrafts => steps.fold(0, (n, step) => n + step.crafts);
  int get produced => direct ? 0 : steps.last.produced;
  int get receipts => net + (holding?.net ?? 0);
  int get profit => receipts - cost - (holding?.baseline ?? 0);
  int? get gatherValue {
    int total = 0;
    for (final g in gathers) {
      if (g.value == null) return null;
      total += g.value!;
    }
    return total;
  }

  int? get valuedProfit => gatherValue == null ? null : profit - gatherValue!;
  // Compare making this product with selling the same gathered materials.
  // A partial bid still puts a lower bound on their value when another
  // material has no quote. Never discard a known cost in the ranking.
  int get gainOverOrders =>
      gathers.fold<int>(profit, (sum, g) => sum - g.coveredValue);
  int get _gain => gainOverOrders;
  Map<String, dynamic> toJson() => {
    'name': name,
    'sold': sold,
    'gross': gross,
    'net': net,
    'cost': cost,
    'minBid': minBid,
    'buys': buys.map((x) => x.toJson()).toList(),
    'gathers': gathers.map((x) => x.toJson()).toList(),
    'steps': steps.map((x) => x.toJson()).toList(),
    'surplus': surplus,
    if (holding != null) 'holding': holding!.toJson(),
  };
}

/// A lower bound only. Ignore price, supply, quantities and alternative
/// conflicts here so no usable path is pruned. Include every spelling and
/// every recipe sharing an ID. Only the original solver can approve a route.
Map<String, int> _heldDepths(_Market market, String start, int maxDepth) {
  final uses = <String, Set<String>>{};
  for (final entry in market.input.catalog.entries) {
    final product = market.key(entry.key);
    for (final slot in entry.value.slots) {
      for (final name in slot.keys) {
        (uses[market.key(name)] ??= <String>{}).add(product);
      }
    }
  }
  // An immediate use needs depth 0. Depth 4 admits five transformations.
  final result = <String, int>{start: -1};
  var frontier = <String>[start];
  for (var depth = 0; depth <= maxDepth && frontier.isNotEmpty; ++depth) {
    final next = <String>[];
    for (final item in frontier) {
      final products = uses[item];
      if (products == null) continue;
      for (final product in products) {
        if (result.containsKey(product)) continue;
        result[product] = depth;
        next.add(product);
      }
    }
    frontier = next;
  }
  return result;
}

/// Search only executable sales. Candidate sizes come from price breaks and
/// whole-craft boundaries. This bounded search can miss an alternative route.
/// Each returned route is replayed with integer balances before ranking it.
List<ProfitGuidePlan> findProfitGuides(
  ProfitGuideInput input, {
  void Function(ProfitGuidePlan)? onSuperseded,
}) {
  if (input.rate <= 0 || input.rate > 100000) return [];
  final market = _Market(input);
  final plans = <ProfitGuidePlan>[];
  if (input.startItem case final item?) {
    if (input.amount <= 0 || input.amount > _cap) return [];
    final direct = market.remainder(0);
    if (!input.requiresGathering && direct.sold > 0) {
      plans.add(
        ProfitGuidePlan(
          name: item,
          sold: direct.sold,
          gross: direct.gross,
          net: direct.net,
          cost: 0,
          minBid: direct.minBid,
          buys: const [],
          gathers: const [],
          steps: const [],
          surplus: {
            if (input.amount > direct.sold) item: input.amount - direct.sold,
          },
          holding: ProfitGuideHolding(
            item,
            input.amount,
            0,
            direct.net,
            0,
            0,
            0,
            0,
          ),
        ),
      );
    }
  }
  final maxDepth = input.depth.clamp(0, 4);
  final depths = market.startKey == null || input.targets?.length == 1
      ? null
      : _heldDepths(market, market.startKey!, maxDepth);
  for (final name in input.targets ?? input.catalog.keys) {
    final minDepth = depths == null ? 0 : depths[market.key(name)];
    if (minDepth == null || minDepth < 0) continue;
    final bids = market.bids(market.key(name));
    if (bids.isEmpty || !input.catalog.containsKey(name)) continue;
    ProfitGuidePlan? best;
    // Also try keeping saleable ingredients for their buyers. A substitute
    // bought at the NPC can beat gathering a more valuable ingredient.
    for (final pass in [
      if (!input.requiresGathering) 0,
      if (market.harvest.isNotEmpty) ...[1, 2],
    ]) {
      final gather = pass != 0;
      for (int depth = minDepth; depth <= maxDepth; depth++) {
        final graph = _Graph(market, gather, keepOrders: pass == 2);
        final root = graph.build(name, depth + 1);
        if (root.recipe == null ||
            (market.startKey != null &&
                !graph.nodes.containsKey(market.startKey)) ||
            (depth > 0 && graph.deepest < depth) ||
            (gather && !graph.canGather) ||
            (pass == 2 && !graph.reservedOrders)) {
          continue;
        }
        final found = graph.search(root, bids, best);
        if (found != null && (best == null || found._gain > best._gain)) {
          // A shallower search often bought a finished intermediate. Keep
          // that candidate for a possible shortcut without another search.
          if (best != null) onSuperseded?.call(best);
          best = found;
        }
      }
    }
    if (best != null) plans.add(best);
  }
  return plans..sort(
    (a, b) => a._gain == b._gain
        ? a.name.compareTo(b.name)
        : b._gain.compareTo(a._gain),
  );
}

const _cap = 100000000;
const _cash = 1 << 60;

class _Yield {
  const _Yield(this.rate);
  final double rate;
  int units(int n) => marketBatchOutput(n, rate);
  int crafts(int q) => q <= 0 ? 0 : marketBatchCapacity(q - 1, rate) + 1;
}

typedef _Level = ({int price, int count});
typedef _Lot = ({double price, int count, bool made});
typedef _Quote = ({int total, int last});

_Quote? _price(List<_Level> levels, int count) {
  int total = 0;
  if (count == 0) return (total: 0, last: 0);
  for (final l in levels) {
    final n = math.min(l.count, count);
    if (l.price > (_cash - total) ~/ n) return null;
    total += n * l.price;
    count -= n;
    if (count == 0) return (total: total, last: l.price);
  }
  return null;
}

class _Market {
  _Market(this.input) {
    for (final n in input.catalog.keys) {
      if (input.catalog[n]!.slots.isNotEmpty) {
        recipes.putIfAbsent(key(n), () => n);
      }
    }
    for (final e in input.vendors.entries) {
      if (e.value > 0) {
        vendors.update(
          key(e.key),
          (old) => math.min(old, e.value),
          ifAbsent: () => e.value,
        );
      }
    }
    if (input.gathering && input.gatherLimit > 0) {
      final blocked = {
        ...input.excluded.map(key),
        ...vendors.keys,
        ...recipes.keys,
      };
      for (final n in input.gatherable) {
        if (!blocked.contains(key(n))) harvest.putIfAbsent(key(n), () => n);
      }
    }
  }
  final ProfitGuideInput input;
  late final String? startKey = input.startItem == null
      ? null
      : key(input.startItem!);
  late final int demand = startKey == null
      ? 0
      : bids(
          startKey!,
        ).fold<int>(0, (n, b) => math.min(input.amount, n + b.count));
  late final int baseline = demand == 0
      ? 0
      : marketNetSilver(
          _price(bids(startKey!), demand)?.total ?? 0,
          input.rate,
        );
  // Selling a smaller stack gives up the cheapest covered bids first.
  // This curve is for ordering choices only. The final bill and remainder
  // are replayed separately in whole silver, including partial demand.
  late final List<_Lot> opportunity = _opportunity();
  List<_Lot> _opportunity() {
    int left = input.amount;
    final result = <_Lot>[];
    for (final level in bids(startKey!)) {
      final count = math.min(left, level.count);
      if (count <= 0) break;
      result.add((
        price: level.price * input.rate / 100000,
        count: count,
        made: false,
      ));
      left -= count;
    }
    if (left > 0) result.add((price: 0.0, count: left, made: false));
    return result.reversed.toList();
  }

  ProfitGuideHolding remainder(int used) {
    final n = math.min(input.amount - used, demand);
    final quote = n == 0 ? null : _price(bids(startKey!), n);
    final gross = quote?.total ?? 0;
    return ProfitGuideHolding(
      input.startItem!,
      input.amount,
      used,
      baseline,
      n,
      gross,
      marketNetSilver(gross, input.rate),
      quote?.last ?? 0,
    );
  }

  final _asks = <String, List<_Level>>{}, _bids = <String, List<_Level>>{};
  final recipes = <String, String>{};
  final vendors = <String, int>{};
  final harvest = <String, String>{};
  String key(String name) {
    final id = input.ids[name];
    return id == null || id.isEmpty || id == '0' ? name : id;
  }

  List<_Level> asks(String k) => _asks.putIfAbsent(k, () => _read(k, 0));
  List<_Level> bids(String k) => _bids.putIfAbsent(k, () => _read(k, 1));
  List<_Level> _read(String k, int index) {
    final raw = input.books[k];
    if (raw is! List || raw.length <= index || raw[index] is! List) return [];
    final rows = <_Level>[];
    for (final v in raw[index] as List) {
      if (v case [final int p, final int q] when p > 0 && q > 0 && p <= _cash) {
        if (index == 0 && p >= (vendors[k] ?? (_cash + 1))) continue;
        rows.add((price: p, count: math.min(_cap, q)));
      }
    }
    return rows..sort(
      (a, b) =>
          index == 0 ? a.price.compareTo(b.price) : b.price.compareTo(a.price),
    );
  }
}

/// A recipe's cost curve uses real order-book levels. The approximation
/// only ranks strategies. Exact bills are calculated in _Graph.quote.
class _Node {
  _Node(this.name, this.asks, this.vendor, this.gather);
  final String name;
  final List<_Level> asks;
  final int? vendor;
  final int gather;
  late final int listed = asks.fold<int>(0, (n, l) => n + l.count);
  late final int capacity = vendor != null
      ? _cap
      : math.min(_cap, gather + listed);
  _Recipe? recipe;
  List<_Lot>? held;
  late final List<_Lot> lots =
      held ??
      ([
        if (gather > 0) (price: 0.0, count: gather, made: false),
        for (final a in asks)
          (price: a.price.toDouble(), count: a.count, made: false),
        if (vendor != null)
          (price: vendor!.toDouble(), count: _cap, made: false),
        if (recipe != null) ...recipe!.supply(),
      ]..sort((a, b) {
        final d = a.price.compareTo(b.price);
        return d != 0 || a.made == b.made
            ? d
            : a.made
            ? 1
            : -1;
      }));
  int? cost(int n) {
    final paid = math.max(0, n - gather);
    final listedUnits = math.min(paid, listed);
    final market = _price(asks, listedUnits)?.total;
    if (market == null) return null;
    final extra = paid - listedUnits;
    if (extra == 0) return market;
    if (vendor == null || vendor! > (_cash - market) ~/ extra) return null;
    return market + extra * vendor!;
  }

  /// Buy everything, make everything or switch where the relative prices
  /// cross. Try both sides of each whole-craft boundary. Leftovers earn zero.
  int? make(int quantity) {
    final r = recipe;
    if (r == null) return cost(quantity) == null ? null : 0;
    int remaining = quantity, fromRecipe = 0;
    for (final lot in lots) {
      final used = math.min(remaining, lot.count);
      if (lot.made) fromRecipe += used;
      remaining -= used;
      if (remaining == 0) break;
    }
    if (remaining > 0) return null;
    final lo = r.y.crafts(math.max(0, quantity - capacity));
    final hi = math.min(r.limit, r.y.crafts(quantity));
    final split = r.y.crafts(fromRecipe);
    int? result;
    double best = double.infinity;
    for (final n in {lo, hi, split - 1, split, split + 1}) {
      if (n < lo || n > hi) continue;
      final paid = cost(math.max(0, quantity - r.y.units(n)));
      if (paid == null) continue;
      final total = paid + r.estimate(n);
      if (total < best) {
        best = total;
        result = n;
      }
    }
    return result;
  }
}

typedef _Portion = ({int count, double price, _Node node, int amount});
typedef _Span = ({int end, double price, double cost});

/// Carry a partially filled attempt across prices of the same SKU only.
/// Different grades must always supply complete attempts.
List<_Portion> _slot(Map<_Node, int> choices, [Map<_Node, int>? reserved]) {
  final runs = <_Portion>[];
  for (final e in choices.entries) {
    final node = e.key, q = e.value;
    int tail = 0, skip = reserved?[node] ?? 0;
    double carried = 0;
    void add(int count, double value) {
      runs.add((count: count, price: value, node: node, amount: q));
    }

    for (final lot in node.lots) {
      final ignored = math.min(skip, lot.count);
      skip -= ignored;
      int n = lot.count - ignored;
      if (n == 0) continue;
      if (tail > 0) {
        final used = math.min(q - tail, n);
        tail += used;
        n -= used;
        carried += used * lot.price;
        if (tail < q) continue;
        add(1, carried);
        carried = 0;
      }
      if (n >= q) add(n ~/ q, lot.price * q);
      tail = n % q;
      carried = tail * lot.price;
    }
  }
  return runs..sort((a, b) {
    final diff = a.price.compareTo(b.price);
    return diff != 0 ? diff : a.node.name.compareTo(b.node.name);
  });
}

class _Recipe {
  _Recipe(this.spec, this.choices) : y = _Yield(spec.yieldRate) {
    final seen = <_Node>{};
    for (final row in choices) {
      for (final node in row.keys) {
        if (!seen.add(node)) overlap = true;
      }
    }
    if (overlap) choices.sort((a, b) => a.length.compareTo(b.length));
    rows = choices.map((row) => _slot(row)).toList();
    if (rows.any((r) => r.isEmpty)) return;
    final indices = List.filled(rows.length, 0);
    final ends = [for (final row in rows) row.first.count];
    int start = 0;
    double total = 0;
    while (start < _cap) {
      final end = math.min(_cap, ends.reduce(math.min));
      double price = 0;
      for (int i = 0; i < rows.length; i++) {
        price += rows[i][indices[i]].price;
      }
      total += (end - start) * price;
      spans.add((end: end, price: price, cost: total));
      start = end;
      for (int i = 0; i < rows.length; i++) {
        if (ends[i] != end) continue;
        if (++indices[i] >= rows[i].length) return;
        ends[i] += rows[i][indices[i]].count;
      }
    }
  }
  final ProfitGuideRecipe spec;
  final _Yield y;
  final List<Map<_Node, int>> choices;
  late final List<List<_Portion>> rows;
  final spans = <_Span>[];
  bool overlap = false;
  int get limit => spans.isEmpty ? 0 : spans.last.end;
  double estimate(int n) {
    final span = spans.firstWhere((s) => s.end >= n);
    return span.cost - (span.end - n) * span.price;
  }

  Iterable<_Lot> supply() sync* {
    int produced = 0;
    for (final s in spans) {
      final units = y.units(s.end);
      if (units > produced) {
        yield (count: units - produced, price: s.price / y.rate, made: true);
      }
      produced = units;
    }
  }

  Map<_Node, int>? requiredFor(int crafts, [List<ProfitGuideBatch>? batches]) {
    if (crafts <= 0 || crafts > limit) return null;
    final used = <_Node, int>{};
    final runs = <Map<_Node, int>>[];
    final ends = <int>{crafts};
    for (int i = 0; i < rows.length; i++) {
      final row = overlap && i > 0 ? _slot(choices[i], used) : rows[i];
      final mix = <_Node, int>{};
      int left = crafts;
      for (final lot in row) {
        final n = math.min(lot.count, left);
        final total = (used[lot.node] ?? 0) + n * lot.amount;
        if (total > _cap) return null;
        used[lot.node] = total;
        if (batches != null) {
          mix.update(lot.node, (old) => old + n, ifAbsent: () => n);
        }
        left -= n;
        if (left == 0) break;
      }
      if (left > 0) return null;
      if (batches != null) {
        int end = 0;
        for (final run in mix.values) {
          end += run;
          ends.add(end);
        }
        runs.add(mix);
      }
    }
    if (batches != null && ends.length > 1) {
      int start = 0;
      for (final end in ends.toList()..sort()) {
        final count = end - start;
        final inputs = <String, int>{};
        for (final (i, mix) in runs.indexed) {
          final node = mix.keys.first;
          final quantity = choices[i][node]! * count;
          inputs.update(
            node.name,
            (old) => old + quantity,
            ifAbsent: () => quantity,
          );
          if ((mix[node] = mix[node]! - count) == 0) mix.remove(node);
        }
        batches.add(ProfitGuideBatch(count, inputs));
        start = end;
      }
    }
    return used;
  }
}

class _Graph {
  _Graph(this.market, this.gathering, {this.keepOrders = false});
  final _Market market;
  final bool gathering;
  final bool keepOrders;
  bool reservedOrders = false;
  final nodes = <String, _Node>{};
  final visiting = <String>{};

  /// All child inputs appear before their parent, including shared inputs.
  final order = <_Node>[];
  int deepest = 0;
  bool canGather = false;

  _Node build(String name, int remaining, [int level = 0]) {
    final key = market.key(name);
    final cached = nodes[key];
    if (cached != null) return cached;
    // The chosen item is a finite stock, never purchased again, regathered
    // or made via a circular conversion to pad a recommendation.
    if (key == market.startKey) {
      final stock = _Node(
        market.input.startItem!,
        const [],
        null,
        market.input.amount,
      );
      stock.held = market.opportunity;
      nodes[key] = stock;
      order.add(stock);
      return stock;
    }
    visiting.add(key);
    final gatherable = gathering && market.harvest.containsKey(key);
    final reserve = keepOrders && gatherable && market.bids(key).isNotEmpty;
    reservedOrders |= reserve;
    final label =
        (gatherable && !reserve ? market.harvest[key] : null) ??
        (market.input.catalog.containsKey(name)
            ? name
            : market.recipes[key] ?? name);
    final gather = gatherable && !reserve
        ? math.min(_cap, market.input.gatherLimit)
        : 0;
    canGather |= gather > 0;
    final item = _Node(label, market.asks(key), market.vendors[key], gather);
    final spec = market.input.catalog[label];
    if (remaining > 0 &&
        spec != null &&
        spec.slots.isNotEmpty &&
        spec.yieldRate.isFinite &&
        spec.yieldRate >= 1 &&
        spec.yieldRate <= 100000) {
      final slots = <Map<_Node, int>>[];
      for (final row in spec.slots) {
        final options = <_Node, int>{};
        for (final entry in row.entries) {
          final q = entry.value;
          if (q <= 0 || q > _cap || visiting.contains(market.key(entry.key))) {
            continue;
          }
          final source = build(entry.key, remaining - 1, level + 1);
          if (source.lots.isEmpty) continue;
          options.update(source, (old) => math.min(old, q), ifAbsent: () => q);
        }
        if (options.isEmpty) break;
        slots.add(options);
      }
      if (slots.length == spec.slots.length) {
        final recipe = _Recipe(spec, slots);
        if (recipe.limit > 0) {
          item.recipe = recipe;
          deepest = math.max(deepest, level);
        }
      }
    }
    visiting.remove(key);
    nodes[key] = item;
    order.add(item);
    return item;
  }

  /// Exact pricing for the selected route. Pool all requests for the same
  /// market ID before buying or crafting it, then charge that bill once.
  ProfitGuidePlan? quote(
    _Node root,
    List<_Level> bids,
    int quantity,
    int demand, {
    _Node? vary,
    int change = 0,
    Map<_Node, _Production>? selected,
  }) {
    final needed = <_Node, int>{};
    final incoming = <_Node, Map<_Node, int>>{};
    final counts = <_Node, int>{};
    final paid = <_Node, int>{};
    final buys = <ProfitGuideBuy>[];
    final gathers = <ProfitGuideGather>[];
    ProfitGuideHolding? holding;
    final surplus = <String, int>{};
    int total = 0;
    for (final current in order.reversed) {
      final target = identical(current, root);
      final q = needed[current] ?? 0;
      if (!target && q == 0) continue;
      int? crafts = target
          ? quantity
          : selected?[current]?.crafts ?? current.make(q);
      if (crafts == null) return null;
      if (current == vary) {
        crafts += change;
        if (crafts < 0 || crafts > current.recipe!.y.crafts(q)) return null;
      }
      final produced = crafts > 0 ? current.recipe!.y.units(crafts) : 0;
      if (crafts > 0) {
        final inputs =
            selected?[current]?.needs ?? current.recipe!.requiredFor(crafts);
        if (inputs == null) return null;
        counts[current] = crafts;
        incoming[current] = inputs;
        for (final e in inputs.entries) {
          final combined = (needed[e.key] ?? 0) + e.value;
          if (combined > _cap) return null;
          needed[e.key] = combined;
        }
      }
      if (target) continue;
      final missing = q - produced;
      if (missing < 0) surplus[current.name] = -missing;
      if (missing <= 0) continue;
      final gathered = math.min(missing, current.gather);
      if (market.startKey == market.key(current.name)) {
        if (gathered != missing) return null;
        holding = market.remainder(gathered);
        final left = holding.amount - gathered - holding.sold;
        if (left > 0) surplus[holding.name] = left;
      } else if (gathered > 0) {
        final offers = market.bids(market.key(current.name));
        final covered = offers.fold<int>(
          0,
          (n, o) => math.min(gathered, n + o.count),
        );
        final price = _price(offers, covered);
        if (price == null) return null;
        final proceeds = marketNetSilver(price.total, market.input.rate);
        gathers.add(
          ProfitGuideGather(
            current.name,
            gathered,
            covered == gathered ? proceeds : null,
            partialSale: covered < gathered ? proceeds : 0,
            partialQuantity: covered < gathered ? covered : 0,
          ),
        );
      }
      final n = missing - gathered;
      if (n == 0) continue;
      final marketUnits = math.min(n, current.listed);
      final quote = _price(current.asks, marketUnits);
      final bill = current.cost(missing);
      if (quote == null || bill == null || bill > _cash - total) return null;
      if (marketUnits > 0) {
        buys.add(
          ProfitGuideBuy(
            current.name,
            marketUnits,
            quote.total,
            quote.last,
            false,
          ),
        );
      }
      if (n > marketUnits) {
        buys.add(
          ProfitGuideBuy(
            current.name,
            n - marketUnits,
            bill - quote.total,
            current.vendor!,
            true,
          ),
        );
      }
      total += bill;
    }
    final output = root.recipe!.y.units(quantity);
    final sold = math.min(output, demand);
    final revenue = _price(bids, sold);
    if (revenue == null || sold < 1) return null;
    if (output > sold) surplus[root.name] = output - sold;

    // Verify the exact sequence in execution order. Shared purchase costs
    // use the actual additional units consumed in each step.
    final stock = <_Node, int>{
      for (final entry in needed.entries)
        entry.key: math.max(
          0,
          entry.value -
              (entry.key.recipe?.y.units(counts[entry.key] ?? 0) ?? 0),
        ),
    };
    final steps = <ProfitGuideStep>[];
    int charged = 0;
    for (final node in order) {
      final n = counts[node];
      if (n == null) continue;
      int expense = 0;
      final inputs = <String, int>{};
      for (final e in incoming[node]!.entries) {
        final src = e.key;
        final available = stock[src] ?? 0;
        if (available < e.value) return null;
        stock[src] = available - e.value;
        final made = src.recipe?.y.units(counts[src] ?? 0) ?? 0;
        final before = paid[src] ?? 0;
        final int after =
            before +
            math.min(e.value, math.max(0, (needed[src] ?? 0) - made - before));
        if (after > before) {
          expense += src.cost(after)! - src.cost(before)!;
          paid[src] = after;
        }
        inputs[src.name] = e.value;
      }
      final produced = node.recipe!.y.units(n);
      final batches = <ProfitGuideBatch>[];
      if (selected?[node] case final production?) {
        batches.addAll(production.batches());
      } else if (node.recipe!.choices.any((r) => r.length > 1)) {
        node.recipe!.requiredFor(n, batches);
      }
      stock[node] = (stock[node] ?? 0) + produced;
      charged += expense;
      steps.add(
        ProfitGuideStep(
          node.name,
          node.recipe!.spec.method,
          n,
          produced,
          expense,
          inputs,
          batches,
        ),
      );
    }
    if (charged != total || stock[root] != output) return null;
    if (market.startKey != null && holding == null) return null;
    return ProfitGuidePlan(
      name: root.name,
      holding: holding,
      sold: sold,
      gross: revenue.total,
      net: marketNetSilver(revenue.total, market.input.rate),
      cost: total,
      minBid: revenue.last,
      buys: buys,
      gathers: gathers,
      steps: steps,
      surplus: surplus,
    );
  }

  ProfitGuidePlan? search(
    _Node root,
    List<_Level> bids,
    ProfitGuidePlan? prior,
  ) {
    final incumbent = prior?._gain ?? 0;
    final recipe = root.recipe!, y = recipe.y;
    final demand = bids.fold<int>(0, (n, b) => math.min(_cap, n + b.count));
    final limit = math.min(recipe.limit, y.crafts(demand));
    if (limit <= 0) return null;
    final candidates = <int>{};
    if (limit <= 36) {
      for (int i = 1; i <= limit; i++) {
        candidates.add(i);
      }
    } else {
      // Constant costs and bids give a piecewise linear estimate. Cover
      // both sides of high-value breaks plus small, stock-limited orders.
      final breaks = {1, limit};
      for (final s in recipe.spans) {
        if (s.end >= limit) break;
        breaks.add(s.end);
      }
      int volume = 0;
      for (final b in bids) {
        volume += b.count;
        final n = y.crafts(volume);
        if (n > limit) break;
        breaks.add(n);
        if (n > 1) breaks.add(n - 1);
      }
      if (market.startKey != null) {
        for (final n in breaks) {
          candidates.add(n);
          if (n > 1) candidates.add(n - 1);
          if (n < limit) candidates.add(n + 1);
        }
      }
      final ranked = <({int n, double gain})>[];
      for (final n in breaks) {
        final gross = _price(bids, math.min(y.units(n), demand));
        if (gross != null) {
          ranked.add((
            n: n,
            gain:
                marketNetSilver(gross.total, market.input.rate) -
                recipe.estimate(n),
          ));
        }
      }
      ranked.sort((a, b) => b.gain.compareTo(a.gain));
      // When branches draw on the same limited material, an independently
      // ranked price break can be optimistic. Probe around the best proven
      // shallower plan, which has already accounted for shared stock.
      if (prior != null) {
        for (
          int n = math.max(1, prior.crafts - 12);
          n <= math.min(limit, prior.crafts + 12);
          n++
        ) {
          candidates.add(n);
        }
      }
      for (final (i, p) in ranked.take(12).indexed) {
        final radius = i < 3 ? 12 : 2;
        for (
          int n = math.max(1, p.n - radius);
          n <= math.min(limit, p.n + radius);
          n++
        ) {
          candidates.add(n);
        }
      }
      candidates.addAll([1, 2, 3, 4, limit]);
    }
    ProfitGuidePlan? best;
    int feasible = 0, unfunded = limit + 1;
    void consider(int n, {_Node? vary, int change = 0}) {
      final option = quote(root, bids, n, demand, vary: vary, change: change);
      if (option == null) {
        unfunded = math.min(unfunded, n);
        return;
      }
      feasible = math.max(feasible, n);
      // Check before comparing gains. A better buy-only option must not
      // displace a valid gathering route for the same product.
      if (market.input.requiresGathering && option.gathers.isEmpty) return;
      final score = option._gain;
      if (score <= incumbent) return;
      if (best == null ||
          score > best!._gain ||
          score == best!._gain && option.cost < best!.cost) {
        best = option;
      }
    }

    for (final n in candidates) {
      if (n <= limit) consider(n);
    }
    // A small mixed order can require deliberately taking the more
    // expensive substitute so another branch can still be supplied.
    if (limit <= 36 &&
        order.length <= 20 &&
        (deepest > 0 ||
            recipe.overlap ||
            market.startKey != null ||
            canGather && recipe.choices.any((r) => r.length > 1))) {
      final extra = _combinations(
        this,
        root,
        bids,
        demand,
        limit,
        math.max(incumbent, best?._gain ?? 0),
      );
      if (extra != null) best = extra;
    }
    // Independent curves can overestimate a shared resource. Find the last
    // affordable quantity through a fresh allocation of the joined request.
    if (unfunded <= limit) {
      while (unfunded > feasible + 1) {
        consider((unfunded + feasible) ~/ 2);
      }
    }
    // Fractional yields in a deeper branch can free a whole craft or
    // trigger one extra purchase. Re-quote the local buy / make split.
    if (best != null && deepest > 0) {
      final center = best!.crafts;
      for (final node in order) {
        if (node == root || node.recipe == null || node.capacity == 0) continue;
        for (
          int n = math.max(1, center - 2);
          n <= math.min(center + 2, limit);
          n++
        ) {
          for (final delta in const [-2, -1, 1, 2]) {
            consider(n, vary: node, change: delta);
          }
        }
      }
    }
    return best;
  }
}
