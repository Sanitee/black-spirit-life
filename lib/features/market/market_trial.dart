part of 'market_workspace.dart';

Map? _loadedBooks;
Future<Map> _loadTrialBooks() async {
  if (_loadedBooks != null) return _loadedBooks!;
  final s = await rootBundle.loadString('assets/data/trial-books.json');
  return _loadedBooks ??= jsonDecode(s) as Map;
}

enum _Supply {
  stock('Buy ingredients', Icons.shopping_bag_outlined),
  held('Inventory only', Icons.inventory_2_outlined),
  mixed('Buy missing', Icons.add_shopping_cart_rounded);

  const _Supply(this.label, this.icon);
  final String label;
  final IconData icon;
}

// Each calculation uses one regional snapshot for every input and output.
class _TrialPrices {
  _TrialPrices(this.market, this.books, this.supply);
  final _MarketWorkspaceState market;
  final Map books;
  final _Supply supply;
  late final int rate =
      (marketNetRate(market.widget.app.marketTax.value) * 100000).round();
  List? book(String name) => books[market.ids[name]] as List?;
  // An old capitalization can still be the real key in the user's inventory.
  // Never sum potential aliases of the same stack.
  late final _aliases = <String, String>{};
  String _alias(String name) {
    final id = market.ids[name];
    if (id == null || id.isEmpty || id == '0') return name;
    final selected = _aliases[id];
    if (selected != null) return selected;
    return _aliases[id] = _ownedAliases[id] ?? name;
  }

  late final Map<String, String> _ownedAliases = batchInventoryAliases(
    market.ids,
    market.widget.app.active.state.value.inventory,
  );

  final _stock = <String, Map?>{};
  Map? _input(String name) => _stock.putIfAbsent(name, () {
    final prices = book(name);
    final offers = (prices?[0] as List?) ?? const [];
    final buyers = (prices?[1] as List?) ?? const [];
    final vendor = market.vendorPrice(name)?.ceil();
    final owned = supply == _Supply.stock
        ? 0
        : math.max(0, market.ownedFor(name).floor());
    final stock = BatchStock(
      asks: offers,
      bids: buyers,
      owned: owned,
      buy: supply != _Supply.held,
      vendor: vendor,
    );
    if (stock.capacity == 0) return null;
    return {
      'name': name,
      'owned': owned,
      'levels': stock.levels,
      'capacity': stock.capacity,
      'replaceable': stock.replaceable,
      // Availability describes the complete book. Only the cheaper asks in
      // 'listings' can beat a vendor and contribute to the shopping list.
      'stock': prices == null ? null : _available(offers),
      'orders': prices == null ? null : _available(buyers),
      'buyers': buyers,
      'listings': stock.listings,
      'vendor': vendor,
      'source': vendor != null ? 'NPC' : 'Market',
    };
  });

  // Preserve the selected formula as a unit. One candidate per ingredient
  // is used throughout the batch, rounded by the existing planner rules.
  List<Map>? inputs(String name, {int? target, List<String>? missing}) {
    final recipe = market.recipes[name]?.recipe;
    if (recipe == null || recipe.ingredients.isEmpty) return null;
    final materials = <String, Map>{};
    for (final row in recipe.ingredients) {
      Map? best;
      double bestCost = double.infinity;
      int bestCount = 0;
      final desired = target ?? 1;
      for (final option in {row.name, ...row.options}) {
        if (option == name) continue;
        final chosen = _alias(option);
        final unit = _input(chosen);
        if (unit == null) continue;
        final qty = row.unitsPerCraft(option).toInt();
        if (qty <= 0) continue;
        final previous = (materials[chosen]?['amount'] as int?) ?? 0;
        final count = math.min(
          desired,
          (unit['capacity'] as int) ~/ (qty + previous),
        );
        if (count == 0) continue;
        final value =
            (_depth(unit['levels'], count * (qty + previous)) -
                _depth(unit['levels'], count * previous)) /
            count;
        if (count > bestCount || (count == bestCount && value < bestCost)) {
          best = {...unit, 'amount': qty + previous};
          bestCost = value;
          bestCount = count;
        }
      }
      if (best == null) {
        if (missing == null) return null;
        missing.add(row.name);
        continue;
      }
      final chosen = best['name'] as String;
      final prior = materials[chosen];
      // A single quoted stack can cover more than one recipe row. Keep the
      // original ingredient names so Planner can compare against saved swaps.
      best['bases'] = <String>[
        if (prior != null) ...(prior['bases'] as List<String>),
        row.name,
      ];
      materials[chosen] = best;
    }
    return missing?.isNotEmpty == true ? null : materials.values.toList();
  }

  double expected(String name) {
    final recipe = market.recipes[name]!.recipe;
    final normal = market._yieldFor(name);
    // Do not assume the standard mastery multiplier for perfume recipes
    // with an unrecorded yield range.
    if (recipe.group == 'Perfumes' && recipe.outputMaximum == null) {
      return math.min(normal, recipe.baseOutput * (recipe.outputMinimum ?? 1));
    }
    return normal;
  }

  // Share the actual formula (including graded alternatives) with the guide.
  List<Map<String, int>> slots(String name) {
    final entry = market.recipes[name]!;
    final rules = market.widget.app.plannerRules;
    final allowGrades =
        entry.owner.mode != CraftMode.processing &&
        !recipeHasAuthoritativeQualityVariants(name);
    final result = <Map<String, int>>[];
    for (final row in entry.recipe.ingredients) {
      final options = <String, int>{};
      for (final base in {row.name, ...row.options}) {
        options[base] = row.unitsPerCraft(base).toInt();
        if (!allowGrades) continue;
        for (final alt in ingredientQualityAlternatives(
          rules: rules,
          ingredientName: base,
        )) {
          if (!entry.owner.recipes.containsKey(alt.name)) continue;
          options.putIfAbsent(
            alt.name,
            () => row
                .unitsPerCraft(
                  base,
                  qualityName: alt.name,
                  qualityValue: alt.ratio,
                )
                .toInt(),
          );
        }
      }
      final slot = <String, int>{};
      final seen = <String>{};
      for (final option in options.keys) {
        final qty = options[option]!;
        if (option == name ||
            qty <= 0 ||
            rules.legacyUnavailableItems.contains(option) ||
            isTemporarilyArchivedItem(
              option,
              itemId: entry.owner.recipes[option]?.marketId,
            )) {
          continue;
        }
        // Spelling and capitalization variants can reference the same stock.
        final id = market.ids[option];
        if (id != null && id.isNotEmpty && id != '0' && !seen.add(id)) continue;
        slot[_alias(option)] = qty;
      }
      result.add(slot);
    }
    return result;
  }

  // Picks may switch formula between whole crafts. Imperial still quotes
  // a single packing recipe through inputs().
  (MarketBatchPlan, List<Map>)? _plan(String name, int demand) {
    final entry = market.recipes[name]!;
    final data = <String, Map>{};
    final rows = <List<BatchIngredient>>[];
    for (final (index, options) in slots(name).indexed) {
      final row = entry.recipe.ingredients[index];
      final slot = <BatchIngredient>[];
      for (final MapEntry(key: option, value: qty) in options.entries) {
        final unit = _input(option);
        if (unit == null || (unit['capacity'] as int) < qty) continue;
        final m = data.putIfAbsent(
          option,
          () => {...unit, 'amount': qty, 'bases': <String>[]},
        );
        (m['bases'] as List<String>).add(row.name);
        slot.add(
          BatchIngredient(option, qty, [
            for (final List l in unit['levels']) (l[0] as int, l[1] as int),
          ], base: row.name),
        );
      }
      if (slot.isEmpty) return null;
      rows.add(slot);
    }
    final plan = MarketBatchPlan.build(rows, demand);
    return plan == null ? null : (plan, data.values.toList());
  }

  Iterable<_ExampleTrade> recipes() sync* {
    for (final name in market.recipes.keys) {
      final quote = book(name);
      if (quote == null) continue;
      final orders = quote[1] as List, asks = quote[0] as List;
      if (orders.isEmpty && asks.isEmpty) continue;
      final rateOut = expected(name);
      if (!rateOut.isFinite || rateOut < 1) continue;
      // Only suggest a sale at the quantities real buyers ordered.
      // With no orders, compare a single craft instead of inventing demand.
      final size = orders.isEmpty
          ? 1
          : marketBatchCapacity(_available(orders), rateOut);
      if (size < 1) continue;
      final result = _plan(name, size);
      if (result == null) continue;
      final (plan, ingredients) = result;
      final trade = _ExampleTrade({
        'name': name,
        'method': market.methodFor(name),
        'limit': size,
        'takeHome': rate,
        'yieldN': rateOut,
        'inputs': ingredients,
        'bids': orders,
        'volume': quote[2],
        'ask': asks.isEmpty ? null : (asks.first as List)[0],
        'stock': _available(asks),
      }, plan: plan);
      if (trade.maxCrafts > 0) yield trade;
    }
  }
}

extension _TrialPlanner on _MarketWorkspaceState {
  void openPick(_ExampleTrade trade, int count) {
    final batches =
        trade.plan?.batches(count).toList() ?? const <MarketBatch>[];
    openEstimate(
      trade.name,
      trade.output(count),
      count,
      trade.materialsFor(count),
      source: 'Market Picks',
      marketBatches: batches.length < 2
          ? const []
          : [
              for (final batch in batches)
                PlannerMarketBatch(batch.count, batch.units),
            ],
    );
  }

  void openEstimate(
    String name,
    int amount,
    int crafts,
    List<Map> materials, {
    required String source,
    List<PlannerMarketBatch> marketBatches = const [],
  }) {
    final entry = recipes[name];
    final open = widget.itemActions?.openPlannerTarget;
    if (entry == null || open == null || amount <= 0) return;
    final inputs = <String, String>{};
    final quantities = <String, int>{};
    final owned = <String, int>{};
    final ambiguous = <String>{};
    for (final m in materials) {
      final bases = m['bases'] as List<String>;
      final selected = m['name'] as String;
      for (final base in bases) {
        if (inputs.containsKey(base)) ambiguous.add(base);
        inputs[base] = selected;
        // Never attribute the entire cost or quantity of a shared stack to
        // one of its rows. Only its resolved name is unambiguous.
        if (bases.length == 1) {
          final total = m['total'] as int? ?? crafts * (m['amount'] as int);
          quantities[base] = total;
          owned[base] = math.min(total, m['owned'] as int);
        }
      }
    }
    for (final key in ambiguous) {
      inputs.remove(key);
      quantities.remove(key);
      owned.remove(key);
    }
    open(
      PlannerTargetRequest(
        mode: entry.owner.mode,
        exactName: name,
        quantity: amount,
        variantId: entry.owner.selectedRecipeVariantId(name),
        estimatedInputs: inputs,
        estimatedQuantities: quantities,
        estimatedOwned: owned,
        marketBatches: marketBatches,
        estimateSource: source,
      ),
    );
  }
}

/// Direct entry for the same craft count as the steppers. The display is
/// grouped at rest, and selects plain digits for quick replacement on focus.
class _CraftQuantity extends StatefulWidget {
  const _CraftQuantity({
    super.key,
    required this.count,
    required this.max,
    required this.onChanged,
    required this.ui,
  });
  final int count;
  final int max;
  final ValueChanged<int> onChanged;
  final _Desk ui;

  @override
  State<_CraftQuantity> createState() => _CraftQuantityState();
}

class _CraftQuantityState extends State<_CraftQuantity> {
  final focus = FocusNode();
  late final field = TextEditingController(text: _num(widget.count));

  @override
  void initState() {
    super.initState();
    focus.addListener(_sync);
  }

  void _sync() {
    final text = focus.hasFocus ? '${widget.count}' : _num(widget.count);
    field.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
  }

  @override
  void didUpdateWidget(_CraftQuantity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count != oldWidget.count &&
        (!focus.hasFocus || int.tryParse(field.text) != widget.count)) {
      _sync();
    }
  }

  @override
  void dispose() {
    focus.dispose();
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = widget.ui;
    final textSize = MediaQuery.textScalerOf(context).scale(18);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('×', style: ui.muted(17)),
        SizedBox(
          width: textSize * math.max(3.2, _num(widget.max).length * .6 + .25),
          child: Semantics(
            label: 'Crafts, up to ${_num(widget.max)}',
            child: TextField(
              key: const ValueKey('market-pick-crafts'),
              controller: field,
              focusNode: focus,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              selectAllOnFocus: true,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (value) {
                if (value.isEmpty) return;
                final n = int.tryParse(value) ?? widget.max;
                final valid = n.clamp(1, widget.max);
                if (n != valid || value != '$valid') {
                  field.value = TextEditingValue(
                    text: '$valid',
                    selection: TextSelection.collapsed(offset: '$valid'.length),
                  );
                }
                widget.onChanged(valid);
              },
              style: ui.txt(18, color: ui.p.primaryBright),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 7),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: ui.p.trimBright),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: ui.p.primaryBright),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

extension _TrialMarket on _IncomePreviewState {
  Widget _pickTarget(
    _ExampleTrade trade,
    int count,
    String surface,
    Widget child,
  ) {
    if (!_trial) return child;
    return widget.market.itemSources(
      trade.name,
      surface,
      child,
      quantity: trade.output(count),
      onSetPlannerTarget:
          widget.market.widget.itemActions?.openPlannerTarget == null
          ? null
          : () => widget.market.openPick(trade, count),
    );
  }

  Widget _pickBadges(
    String name,
    int? stock,
    int? orders, {
    bool npc = false,
    bool comfortable = false,
    bool compactNumbers = true,
  }) {
    final owned = widget.market.ownedFor(name);
    final density = comfortable
        ? MarketBadgeDensity.comfortable
        : MarketBadgeDensity.compact;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        if (owned > 0)
          InventoryCountBadge(
            key: ValueKey('pick-owned-$name'),
            owned: owned,
            density: density,
          ),
        MarketCountBadges(
          key: ValueKey('pick-book-$name'),
          stock: stock,
          preorders: orders,
          npc: npc,
          showMarket: stock != null || !npc,
          compactNumbers: compactNumbers,
          density: density,
        ),
      ],
    );
  }

  Widget _batchRows(_ExampleTrade trade, List<MarketBatch> batches) {
    final changes = <int>{
      for (final (i, item) in batches.first.ingredients.indexed)
        if (batches.any((b) => b.ingredients[i].name != item.name)) i,
    };
    Widget row(int index, MarketBatch batch) {
      final selected = batches.last.end;
      final profit =
          trade.payout(batch.end) -
          trade.payout(batch.start) -
          (trade.plan!.prefixCost(selected, batch.end) -
              trade.plan!.prefixCost(selected, batch.start));
      return Padding(
        key: ValueKey('pick-batch-$index'),
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Batch ${index + 1} · ${_num(batch.count)} ${batch.count == 1 ? 'craft' : 'crafts'}',
                  style: ui.txt(15, weight: FontWeight.w700),
                ),
                _silver(
                  profit,
                  'batch-$index',
                  size: 15,
                  color: profit > 0 ? ui.good : ui.bad,
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final i in changes)
                  widget.market.itemSources(
                    batch.ingredients[i].name,
                    'pick-batch-$index',
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        widget.market.art(batch.ingredients[i].name, 29),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            batch.ingredients[i].name,
                            style: ui.muted(15),
                          ),
                        ),
                      ],
                    ),
                    quantity: batch.count * batch.ingredients[i].units,
                  ),
                if (widget.market.widget.itemActions?.openPlannerTarget != null)
                  QuietIconButton(
                    key: ValueKey('pick-batch-target-$index'),
                    icon: const Icon(Icons.playlist_add_check),
                    iconSize: 20,
                    visualDensity: VisualDensity.compact,
                    color: ui.p.primaryBright,
                    tooltip:
                        '${RecipeBookCallingContext.planner.targetLabel} · Batch ${index + 1}',
                    onPressed: () => widget.market.openEstimate(
                      trade.name,
                      trade.output(batch.count),
                      batch.count,
                      trade.materialsFor(
                        batch.end,
                        from: batch.start,
                        selected: selected,
                      ),
                      source: 'Market Picks',
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        for (final (i, batch) in batches.indexed) ...[ui.rule(), row(i, batch)],
        ui.rule(),
      ],
    );
  }

  Widget _materialRow(_ExampleTrade trade, Map e, int crafts, int? limit) {
    final name = e['name'] as String;
    final need = trade.requiredUnits(e, crafts);
    final held = trade.held(e, crafts);
    final missing = need - held;
    final vendor = math.max(0, missing - (e['listings'] as int));
    final market = missing - vendor;
    // Do not suggest purchasing the stock count or the replacement value.
    // The full batch remains the Planner target, even on a split purchase.
    final batchTotal = Text('×${_num(need)}', style: ui.muted(15));
    final owned = widget.market.ownedFor(name);
    final shopping = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        if (missing == 0)
          Text('From inventory', style: ui.txt(14, color: ui.good)),
        if (market > 0)
          if (vendor > 0)
            ui.buy(market, npc: false, emphasized: true)
          else
            BuyCountBadge(quantity: market.toDouble(), emphasized: true),
        if (vendor > 0) ui.buy(vendor, npc: true, emphasized: true),
      ],
    );
    final supplyInfo = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        if (showDetails)
          _pickBadges(
            name,
            e['stock'],
            e['orders'],
            compactNumbers: false,
            npc: vendor == 0 && e['vendor'] != null && e['stock'] == null,
          )
        else ...[
          if (owned > 0)
            InventoryCountBadge(
              key: ValueKey('pick-owned-$name'),
              owned: owned,
            ),
          if (market > 0 || (vendor > 0 && e['stock'] != null))
            Semantics(
              excludeSemantics: true,
              label: 'Market stock ${_num(e['stock'])}',
              child: MarketCountBadges(
                key: ValueKey('pick-book-$name'),
                stock: e['stock'],
                preorders: null,
              ),
            ),
        ],
        if (limit != null)
          Text('Max ${_num(limit)} crafts', style: ui.txt(14, color: ui.gold)),
      ],
    );
    return widget.market.itemSources(
      name,
      'pick-ingredient',
      Container(
        key: limit == null ? null : ValueKey('market-pick-limit-$name'),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: ui.p.trim.withAlpha(93))),
        ),
        child: Row(
          children: [
            widget.market.art(name, 43),
            const SizedBox(width: 11),
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final compact =
                      bounds.maxWidth /
                              MediaQuery.textScalerOf(context).scale(1) <
                          280 ||
                      (vendor > 0 && market > 0);
                  final info = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(name, style: ui.txt(16)),
                          if (held > 0 ||
                              showDetails ||
                              vendor > 0 && market > 0)
                            batchTotal,
                        ],
                      ),
                      if (showDetails ||
                          owned > 0 ||
                          market > 0 ||
                          limit != null ||
                          e['stock'] != null) ...[
                        const SizedBox(height: 4),
                        supplyInfo,
                      ],
                    ],
                  );
                  final cost = Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      shopping,
                      if (showDetails) ...[
                        const SizedBox(height: 3),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ui.caption('Value'),
                            const SizedBox(width: 6),
                            _silver(
                              trade.expense(e, crafts),
                              'input-$name',
                              size: 15,
                            ),
                          ],
                        ),
                      ],
                    ],
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [info, const SizedBox(height: 4), cost],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: info),
                      const SizedBox(width: 8),
                      cost,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      quantity: need,
    );
  }

  Widget _silver(int value, String id, {double size = 17, Color? color}) =>
      OpportunitySilverAmount(
        key: ValueKey('pick-silver-$id'),
        value: value,
        showIcon: true,
        wholeSilver: true,
        style: ui.txt(size, color: color, weight: FontWeight.w700),
      );

  Widget _inventoryValue(int cost, int? alternative, {required bool usesBids}) {
    final label = usesBids
        ? 'Inventory value · includes bids'
        : 'Inventory value';
    if (alternative == null) {
      return ui.row(label, _silver(-cost, 'inventory'));
    }
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('pick-inventory-compare'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => toggleHeldComparison(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(label, style: ui.muted(15))),
                      Icon(
                        compareHeld ? Icons.expand_less : Icons.expand_more,
                        color: ui.p.primaryBright,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _silver(-cost, 'inventory'),
          ],
        ),
        if (compareHeld)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: ui.p.primary.withAlpha(18),
              borderRadius: BorderRadius.circular(7),
            ),
            child: ui.row(
              'Sell these materials instead · after tax',
              _silver(alternative, 'alternative', size: 15),
            ),
          ),
      ],
    );
  }

  Widget _board(BuildContext context) {
    final owner = widget.market;
    final books = pickFeed.region == owner.region ? pickFeed.books : null;
    if (books == null) {
      return pickFeed.status(ui, owner, retryPrices, widget.showInventory);
    }
    final inputs = (supply, _trialPriceInputs(owner), books);
    if (inputKey != inputs) {
      inputKey = inputs;
      items = _TrialPrices(owner, books, supply).recipes().toList();
      priced.clear();
      for (final t in items) {
        final count = t.fit();
        if (count > 0) priced.add((t, count, t.profit(count)));
      }
      priced.sort((a, b) => b.$3.compareTo(a.$3));
    }
    final terms = query.text.toLowerCase().trim().split(RegExp(r'\s+'));
    final candidates = priced
        .where(
          (r) =>
              terms.every(r.$1.name.toLowerCase().contains) &&
              (!buyersOnly || r.$1.instant),
        )
        .toList();
    final ready = candidates.where((e) => e.$1.instant && e.$3 > 0).toList();
    final wait = candidates.where((e) => !e.$1.instant && e.$3 > 0).toList();
    final loss = candidates.where((e) => e.$3 <= 0).toList();
    final visible = [...ready, ...wait, if (showLoss) ...loss];
    final current =
        visible.where((e) => e.$1.name == selectedName).firstOrNull ??
        visible.firstOrNull;
    return LayoutBuilder(
      builder: (context, b) {
        final narrow =
            b.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 885;
        final wide =
            b.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 1100;
        final selection = Wrap(
          spacing: 14,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 246,
              child: OpenItemSearch(
                controller: query,
                focusNode: searchFocus,
                hint: 'Find a recipe',
                fontSize: 16,
                fontWeight: FontWeight.w500,
                showIdleUnderline: true,
                submit: () => updateTrial(),
                onChanged: (_) => updateTrial(),
                onClear: query.text.isEmpty
                    ? null
                    : () => updateTrial(query.clear),
              ),
            ),
            Semantics(
              toggled: buyersOnly,
              hint: 'Show recipes with waiting buyers',
              child: ui.choice(
                'Demand',
                buyersOnly,
                () => updateTrial(() => buyersOnly = !buyersOnly),
                icon: AvailabilityGameIcon(
                  artwork: AvailabilityArtwork.preorders,
                  size: 18,
                  color: buyersOnly ? ui.p.primaryBright : ui.p.textMuted,
                ),
              ),
            ),
          ],
        );
        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ui.heading(
              'Market picks',
              trailing: ui.stamp('', label: pickFeed.label),
            ),
            const SizedBox(height: 17),
            Wrap(
              spacing: 18,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (wide) selection,
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final option in _Supply.values)
                      ui.choice(
                        option.label,
                        supply == option,
                        () => updateTrial(() => supply = option),
                        icon: Icon(
                          option.icon,
                          size: 18,
                          color: supply == option
                              ? ui.p.primaryBright
                              : ui.p.textMuted,
                        ),
                      ),
                  ],
                ),
                ui.action(
                  Icons.refresh_rounded,
                  'Live inventory',
                  widget.showInventory,
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
        );
        // Defer item art, badges and arithmetic for offscreen results.
        final blocks = <Widget Function()>[];
        for (final group in [ready, wait, loss]) {
          if (group.isEmpty) continue;
          if (group == loss) {
            blocks.add(
              () => Align(
                alignment: Alignment.centerLeft,
                child: ui.action(
                  showLoss ? Icons.expand_less : Icons.expand_more,
                  'At a loss  ·  ${loss.length}',
                  () => updateTrial(() => showLoss = !showLoss),
                ),
              ),
            );
            if (!showLoss) continue;
          } else {
            blocks.add(
              () => Padding(
                padding: const EdgeInsets.only(bottom: 11, top: 15),
                child: ui.section(
                  group == ready ? 'Buyers waiting' : 'Needs a buyer',
                  other: ui.caption(
                    group == ready ? 'Profit' : 'Per craft if sold',
                  ),
                ),
              ),
            );
          }
          for (final (index, entry) in group.indexed) {
            final (trade, count, _) = entry;
            final active = entry == current;
            blocks.add(
              () => _tradeRow(
                trade,
                active ? (custom ?? count).clamp(1, trade.maxCrafts) : count,
                active,
                index,
                () => refreshSelection(trade.name),
              ),
            );
            if (narrow && active) {
              blocks.add(
                () => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: StudioEntrance(
                    page: trade.name,
                    child: _detail(trade, count),
                  ),
                ),
              );
            }
          }
        }
        if (ready.isEmpty && wait.isEmpty) {
          blocks.insert(
            0,
            () => Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: ui.caption(
                candidates.isEmpty
                    ? 'No matches. Try another source.'
                    : 'No profitable trades for these settings.',
              ),
            ),
          );
        }
        Widget list() => ListView.builder(
          primary: false,
          controller: scroll,
          key: ValueKey((supply, query.text, buyersOnly)),
          itemCount: blocks.length,
          itemBuilder: (_, i) => blocks[i](),
          padding: const EdgeInsets.only(bottom: 20),
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(
            narrow ? 16 : 30,
            24,
            narrow ? 16 : 30,
            12,
          ),
          child: narrow
              ? ListView.builder(
                  primary: false,
                  itemCount: blocks.length + 2,
                  itemBuilder: (_, i) => switch (i) {
                    0 => header,
                    1 => selection,
                    _ => blocks[i - 2](),
                  },
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 12,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!wide) selection,
                                Expanded(child: list()),
                              ],
                            ),
                          ),
                          const SizedBox(width: 24),
                          if (current != null)
                            Expanded(
                              flex: 11,
                              child: SingleChildScrollView(
                                primary: false,
                                key: ValueKey(current.$1.name),
                                child: StudioEntrance(
                                  page: current.$1.name,
                                  child: _detail(current.$1, current.$2),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
