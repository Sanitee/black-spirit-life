part of 'market_workspace.dart';

class _TreasureRecipe {
  _TreasureRecipe(Map data, CatalogSnapshot catalog, PlannerRules rules)
    : name = data['name'],
      skill = data['type'],
      level = data['level'] {
    final items =
        (skill == 'Cooking' ? catalog.cooking : catalog.alchemy).items;
    final formula = items[name];
    for (final Map item in data['inputs']) {
      final String base = item['name'];
      final quantity = item['qty'] as int;
      final ingredient = formula?.ingredients
          .where((i) => i.name == base)
          .firstOrNull;
      final amounts = <String, int>{base: quantity};
      for (final n in {base, ...?ingredient?.options}) {
        if (rules.legacyUnavailableItems.contains(n) ||
            isTemporarilyArchivedItem(n, itemId: items[n]?.marketId)) {
          continue;
        }
        amounts[n] = ingredient?.unitsPerCraft(n).toInt() ?? quantity;
        if (ingredient == null || recipeHasAuthoritativeQualityVariants(name)) {
          continue;
        }
        for (final alternative in ingredientQualityAlternatives(
          rules: rules,
          ingredientName: n,
        )) {
          final grade = alternative.name;
          if (!items.containsKey(grade) ||
              rules.legacyUnavailableItems.contains(grade) ||
              isTemporarilyArchivedItem(
                grade,
                itemId: items[grade]?.marketId,
              )) {
            continue;
          }
          amounts[grade] = ingredient
              .unitsPerCraft(
                n,
                qualityName: grade,
                qualityValue: alternative.ratio,
              )
              .toInt();
        }
      }
      options.add(amounts);
    }
  }
  final String name, skill, level;
  final options = <Map<String, int>>[];
  Iterable<String> get candidates => options.expand((group) => group.keys);
}

class _TreasureCatalog {
  _TreasureCatalog(Map data, CatalogSnapshot catalog, PlannerRules rules)
    : recipes = [
        for (final row in data['recipes']) _TreasureRecipe(row, catalog, rules),
      ],
      ids = Map<String, String>.from(data['ids']),
      images = Map<String, String>.from(data['images']),
      bowl = data['bowl'];
  final List<_TreasureRecipe> recipes;
  late final byName = {for (final r in recipes) r.name: r};
  late final maxRequired = _ingredientQuantities();
  Iterable<String> get marketCandidates => maxRequired.keys;

  Map<String, int> _ingredientQuantities() {
    final quantities = <String, int>{};
    for (final recipe in recipes) {
      for (final group in recipe.options) {
        for (final entry in group.entries) {
          quantities[entry.key] = math.max(
            quantities[entry.key] ?? 0,
            entry.value,
          );
        }
      }
    }
    return quantities;
  }

  final Map<String, String> ids, images;
  final Map bowl;
}

typedef _CraftCapacity = ({
  _TreasureRecipe recipe,
  Map<String, int> inputs,
  num available,
  bool exact,
  Set<String> missingForOneCraft,
});

_CraftCapacity _craftCapacity(
  _TreasureRecipe recipe,
  int Function(String) held,
  int? Function(String) listed,
  double? Function(String) vendor, {
  required bool market,
  required bool active,
}) {
  int? guaranteed, knownLimit;
  final inputs = <String, int>{};
  final uncertain = <String>{};
  for (final group in recipe.options) {
    var best = group.entries.first;
    num bestStock = -1;
    var bestOwned = -1;
    var bestCoversCraft = false;
    var bestVendorCost = double.infinity;
    for (final option in group.entries) {
      final price = vendor(option.key);
      final available = price == null
          ? listed(option.key) ?? 0
          : double.infinity;
      final inBag = held(option.key) ~/ option.value;
      final vendorCost = price == null ? double.infinity : price * option.value;
      final coversCraft = available + held(option.key) >= option.value;
      if (bestCoversCraft && !coversCraft) continue;
      if ((coversCraft && !bestCoversCraft) ||
          available > bestStock ||
          (available == bestStock &&
              (inBag > bestOwned ||
                  (inBag == bestOwned && vendorCost < bestVendorCost)))) {
        best = option;
        bestStock = available;
        bestOwned = inBag;
        bestCoversCraft = coversCraft;
        bestVendorCost = vendorCost;
      }
    }
    inputs[best.key] = (inputs[best.key] ?? 0) + best.value;
    if (market &&
        bestStock.isFinite &&
        group.keys.any((name) => listed(name) == null)) {
      uncertain.add(best.key);
    }
  }
  final missingForOneCraft = <String>{};
  for (final e in inputs.entries) {
    if (vendor(e.key) != null) continue;
    final quantity = held(e.key);
    final count = (quantity + (listed(e.key) ?? 0)) ~/ e.value;
    guaranteed = guaranteed == null ? count : math.min(guaranteed, count);
    if (!uncertain.contains(e.key)) {
      if (active && count == 0) missingForOneCraft.add(e.key);
      knownLimit = knownLimit == null ? count : math.min(knownLimit, count);
    }
  }
  final num available = guaranteed ?? (inputs.isEmpty ? 0 : double.infinity);
  return (
    recipe: recipe,
    inputs: inputs,
    available: available,
    exact: guaranteed == knownLimit,
    missingForOneCraft: missingForOneCraft,
  );
}

enum _TreasureSort {
  crafts('Most craftable'),
  cost('Cheapest craft'),
  orders('Most preorders'),
  stock('Most in stock');

  const _TreasureSort(this.label);
  final String label;
}

class _TreasureState {
  _TreasureSort sort = _TreasureSort.crafts;
  String? calculatorItem;
  bool get calculating => calculatorItem != null;
  final calculatorRevision = ValueNotifier<int>(0);
  final calculatorGraphs = <String>{'sales'};
  bool inventory = true, market = true, craftable = false;
  bool ordersOnly = false, profitOnly = false, showIngredients = true;
  bool loading = false, failed = false, showHistory = false;
  final skills = <String>{'Cooking', 'Alchemy'};
  String feed = 'Good Feed', query = '';
  final search = TextEditingController();
  final focus = FocusNode();
  String? open, historyItem;
  int? historyDays;
  _TreasureCatalog? catalog;
  ({String region, DailyMarketSnapshot file})? bookFile;
  List<_CraftCapacity>? sorted;
  bool get active => inventory || market;

  List<_CraftCapacity> plans(
    double Function(String) owned,
    int? Function(String) stock,
    double? Function(String) vendorPrice,
    num? Function(_CraftCapacity) sortValue,
    bool Function(_CraftCapacity) matchesFilters,
  ) {
    return sorted ??= _rank(
      owned,
      stock,
      vendorPrice,
      sortValue,
      matchesFilters,
    );
  }

  List<_CraftCapacity> _rank(
    double Function(String) owned,
    int? Function(String) stock,
    double? Function(String) vendorPrice,
    num? Function(_CraftCapacity) sortValue,
    bool Function(_CraftCapacity) matchesFilters,
  ) {
    final result = <_CraftCapacity>[];
    final stocks = <String, int?>{};
    final holdings = <String, int>{};
    final vendors = <String, double?>{};
    int held(String name) =>
        inventory ? holdings.putIfAbsent(name, () => owned(name).floor()) : 0;
    int? listed(String name) =>
        market ? stocks.putIfAbsent(name, () => stock(name)) : 0;
    double? vendor(String name) =>
        market ? vendors.putIfAbsent(name, () => vendorPrice(name)) : null;
    for (final recipe in catalog!.recipes) {
      if (skills.isNotEmpty && !skills.contains(recipe.skill)) continue;
      final plan = _craftCapacity(
        recipe,
        held,
        listed,
        vendor,
        market: market,
        active: active,
      );
      if (active && craftable && plan.available == 0) continue;
      if (!matchesFilters(plan)) continue;
      result.add(plan);
    }
    final values = {
      if (sort != _TreasureSort.crafts)
        for (final plan in result) plan.recipe.name: sortValue(plan),
    };
    result.sort((a, b) {
      final x = values[a.recipe.name], y = values[b.recipe.name];
      if (x != y) {
        if (x == null) return 1;
        if (y == null) return -1;
        return sort == _TreasureSort.cost ? x.compareTo(y) : y.compareTo(x);
      }
      if (active && a.available != b.available) {
        return b.available.compareTo(a.available);
      }
      if (active && a.exact != b.exact) return a.exact ? -1 : 1;
      return a.recipe.name.compareTo(b.recipe.name);
    });
    return result;
  }
}

extension _TreasureCrafts on _MarketWorkspaceState {
  Future<void> _openTreasure() async {
    if (treasure.catalog != null || treasure.loading) return;
    treasure.loading = true;
    try {
      final data = await rootBundle.loadString('assets/treasure/recipes.json');
      if (!mounted) return;
      treasure.catalog = _TreasureCatalog(
        jsonDecode(data),
        widget.app.catalog,
        widget.app.plannerRules,
      );
      treasure.failed = false;
    } catch (_) {
      treasure.failed = true;
    } finally {
      treasure.loading = false;
    }
    if (mounted && section == _MarketSection.treasure) {
      _updateDetail(() {});
    }
  }

  int? _treasureSupply(String name) {
    if (keyFor(name) == null) return null;
    return hasMarketSource(name) ? stockFor(name) : 0;
  }

  int? _treasureOrders(String name) {
    final q = quote(name);
    return q?.bookIsFresh(today, _displayAge) == true ? q!.preorderCount : null;
  }

  bool _treasureMatchesFilters(_CraftCapacity p) {
    if (treasure.ordersOnly && (_treasureOrders(p.recipe.name) ?? 0) <= 0) {
      return false;
    }
    if (!treasure.active || !treasure.profitOnly) return true;
    final margin = _treasureSaleMargin(
      p,
      1,
      _treasurePurchaseCost(p, 1)?.silver,
      inventory: treasure.inventory,
    );
    return (margin?.round() ?? 0) > 0;
  }

  num? _treasureSortValue(_CraftCapacity p) {
    final name = p.recipe.name;
    return switch (treasure.sort) {
      _TreasureSort.crafts => p.available,
      _TreasureSort.cost => _treasurePurchaseCost(p, 1)?.silver,
      _TreasureSort.stock => stockFor(name),
      _TreasureSort.orders => _treasureOrders(name),
    };
  }

  void _treasureFilter(VoidCallback update) {
    _updateDetail(() {
      update();
      if (!treasure.active && treasure.sort == _TreasureSort.cost) {
        treasure.sort = _TreasureSort.crafts;
      }
      treasure.sorted = null;
      if (treasure.open != null &&
          !treasure
              .plans(
                ownedFor,
                _treasureSupply,
                vendorPrice,
                _treasureSortValue,
                _treasureMatchesFilters,
              )
              .any((p) => p.recipe.name == treasure.open)) {
        treasure.open = treasure.historyItem = null;
      }
      _top();
    });
  }

  Widget _treasureArt(
    String name,
    double size, {
    String? shortageHint,
    bool openInfo = true,
  }) {
    final asset = treasure.catalog?.images[name];
    final artwork = asset == null
        ? _itemArtwork(name, size)
        : Image.asset(
            'assets/treasure/$asset',
            width: size,
            height: size,
            fit: BoxFit.contain,
          );
    final marked = shortageHint == null
        ? artwork
        : Stack(
            clipBehavior: Clip.none,
            children: [
              artwork,
              Positioned(
                right: -3,
                bottom: -3,
                child: MissingIngredientMark(hint: shortageHint),
              ),
            ],
          );
    final hasItemInfo =
        asset == null ||
        ids.containsKey(name) ||
        widget.app.modes.values.any((mode) => mode.recipes.containsKey(name));
    return openInfo && hasItemInfo ? itemInfoArt(name, size, marked) : marked;
  }

  Widget _choice(String label, bool active, VoidCallback action, Widget icon) =>
      Semantics(
        toggled: active,
        child: AppTooltip(
          message: label,
          child: quietChoice(
            active: active,
            onTap: action,
            minHeight: 50,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: icon,
          ),
        ),
      );

  Widget _treasureControls() => Wrap(
    spacing: 15,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final skill in ['Cooking', 'Alchemy'])
            _choice(
              skill,
              treasure.skills.contains(skill),
              () => _treasureFilter(() {
                if (!treasure.skills.remove(skill)) {
                  treasure.skills.add(skill);
                }
              }),
              AppVectorGlyph(skill == 'Cooking' ? 'pot' : 'flask', size: 28),
            ),
        ],
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _choice(
            'Use inventory',
            treasure.inventory,
            () =>
                _treasureFilter(() => treasure.inventory = !treasure.inventory),
            AvailabilityGameIcon(
              artwork: AvailabilityArtwork.inventory,
              color: spec.palette.text,
              size: 28,
            ),
          ),
          _choice(
            'Use marketplace',
            treasure.market,
            () => _treasureFilter(() => treasure.market = !treasure.market),
            AvailabilityGameIcon(
              artwork: AvailabilityArtwork.stock,
              color: spec.palette.text,
              size: 28,
            ),
          ),
        ],
      ),
    ],
  );

  Set<SharedMarketKey> _treasureMissingBooks() {
    final keys = <SharedMarketKey>{};
    for (final input in treasure.catalog!.maxRequired.entries) {
      final name = input.key;
      final owned = treasure.inventory ? ownedFor(name).floor() : 0;
      if (owned >= input.value ||
          vendorPrice(name) != null ||
          !hasMarketSource(name)) {
        continue;
      }
      final item = quote(name);
      if (item?.bookIsFresh(today, _displayAge) == true) continue;
      if ((item?.stockFor(today, _displayAge) ?? 0) + owned < input.value) {
        keys.add(keyFor(name)!);
      }
    }
    return keys;
  }

  ({double silver, bool estimated})? _treasurePurchaseCost(
    _CraftCapacity plan,
    int crafts,
  ) {
    var total = 0.0;
    var estimated = false;
    for (final input in plan.inputs.entries) {
      final line = _ingredientPurchase(
        input.key,
        input.value * crafts,
        inventory: treasure.inventory,
        market: treasure.market,
      );
      final cost = line.silver;
      if (cost == null) return null;
      total += cost;
      estimated |= line.estimated;
    }
    return (silver: total, estimated: estimated);
  }

  double? _treasureSaleMargin(
    _CraftCapacity plan,
    int crafts,
    double? cash, {
    required bool inventory,
  }) {
    final product = plan.recipe.name;
    final unitPrice = hasMarketSource(product) ? priceFor(product) : null;
    if (cash == null || unitPrice == null || !recipes.containsKey(product)) {
      return null;
    }
    final yieldCount = _yieldFor(product);
    if (!yieldCount.isFinite || yieldCount <= 0) return null;
    final tax = widget.app.marketTax.value;
    var materialValue = 0.0;
    if (inventory) {
      for (final input in plan.inputs.entries) {
        final used = math.min(
          input.value * crafts,
          ownedFor(input.key).floor(),
        );
        if (used <= 0) continue;
        final marketable =
            hasMarketSource(input.key) && quote(input.key)?.unlisted != true;
        final price = marketable ? priceFor(input.key) : vendorPrice(input.key);
        if (price == null) return null;
        materialValue +=
            used * (marketable ? marketNetProceeds(price, tax) : price);
      }
    }
    return marketNetProceeds(crafts * yieldCount * unitPrice, tax) -
        cash -
        materialValue;
  }

  Widget _historyHeading(bool open, VoidCallback toggle) => Wrap(
    spacing: 10,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      TextButton.icon(
        icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 18),
        label: const Text('Market history'),
        onPressed: toggle,
      ),
      if (open)
        SizedBox(
          width: 96,
          child: AppSelect<int>(
            key: const ValueKey('treasure-history-period'),
            semanticLabel: 'History period',
            inline: true,
            value: graphDays,
            items: const [7, 30, 90],
            labelFor: (days) => '$days days',
            onChanged: _setTreasureHistoryDays,
          ),
        ),
    ],
  );

  Widget _treasureDetails(_CraftCapacity p) {
    final r = p.recipe;
    final historyItems = {r.name, ...p.inputs.keys};
    final item = historyItems.contains(treasure.historyItem)
        ? treasure.historyItem!
        : r.name;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !widget.active ||
          section != _MarketSection.treasure ||
          treasure.calculating ||
          treasure.open != r.name) {
        return;
      }
      _readBooks(historyItems.where(hasMarketSource));
    });
    if (treasure.showHistory && !treasure.calculating) {
      _showChartHistory([
        {'name': item},
      ]);
    }
    final paint = spec.palette;
    final materials = <Widget>[];
    if (treasure.showIngredients) {
      for (final e in p.inputs.entries) {
        final badges = _treasureBadges(e.key);
        materials.add(
          Container(
            key: ValueKey('treasure-ingredient-${e.key}'),
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: detailIngredient(
              name: e.key,
              quantity: e.value.toString(),
              surface: 'treasure-ingredient',
              icon: _treasureArt(
                e.key,
                42,
                shortageHint: p.missingForOneCraft.contains(e.key)
                    ? 'Not enough ${e.key} for one craft from the selected sources'
                    : null,
              ),
              badges: [?badges],
            ),
          ),
        );
      }
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paint.surfaceRaised.withAlpha(150),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: paint.trim.withAlpha(105)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                itemSources(
                  r.name,
                  'treasure-detail',
                  _treasureArt(r.name, 64),
                  openRecipeCalculator: () => _openRecipeCalculator(r),
                  recipeMode: r.skill == 'Cooking'
                      ? CraftMode.cooking
                      : CraftMode.alchemy,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      itemLabel(r.name, Text(r.name, style: detailTitle)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          AppVectorGlyph(
                            r.skill == 'Cooking' ? 'pot' : 'flask',
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: AppTooltip(
                              message:
                                  'Residence · Treasure drop: ${r.skill} ${r.level}+',
                              child: Text(
                                r.skill == 'Cooking'
                                    ? 'Cooking Utensil'
                                    : 'Alchemy Tool',
                                style: small.copyWith(fontSize: 14),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                QuietIconButton(
                  tooltip: 'Close recipe',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => _updateDetail(() {
                    treasure.open = treasure.historyItem = null;
                    treasure.showHistory = false;
                  }),
                ),
              ],
            ),
            if (_treasureBadges(
                  r.name,
                  amounts: _craftMoneyTags(p, detail: true),
                )
                case final badges?) ...[
              const SizedBox(height: 14),
              badges,
            ],
            const SizedBox(height: 22),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('treasure-ingredients-toggle'),
                onPressed: () => _updateDetail(
                  () => treasure.showIngredients = !treasure.showIngredients,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      treasure.showIngredients
                          ? Icons.expand_less
                          : Icons.expand_more,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text('Ingredients', style: sectionTitle),
                    const SizedBox(width: 8),
                    Text('${p.inputs.length}', style: small),
                  ],
                ),
              ),
            ),
            ...materials,
            _historyHeading(
              treasure.showHistory,
              () => _updateDetail(
                () => treasure.showHistory = !treasure.showHistory,
              ),
            ),
            if (treasure.showHistory) ...[
              Wrap(
                spacing: 12,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<String>(
                    isDense: true,
                    value: item,
                    items: [
                      for (final n in historyItems)
                        DropdownMenuItem(
                          value: n,
                          child: Text(n, style: body),
                        ),
                    ],
                    onChanged: (n) {
                      if (n != null) {
                        _updateDetail(() => treasure.historyItem = n);
                      }
                    },
                  ),
                  for (final m in ['price', 'stock', 'sales'])
                    Semantics(
                      key: ValueKey('treasure-graph-$m'),
                      toggled: graphModes.contains(m),
                      child: quietChoice(
                        active: graphModes.contains(m),
                        onTap: () => _toggleGraph(m),
                        child: graphLabel(m),
                      ),
                    ),
                ],
              ),
              marketCharts({
                'name': item,
                'id': keyFor(item)?.itemId ?? item,
              }, expanded: true),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showBowlGuide(Map bowl) {
    final name = bowl['name'] as String;
    final palette = spec.palette;
    List<(String, int)> parts(String key) => [
      for (final List pair in bowl[key]) (pair[0] as String, pair[1] as int),
    ];
    final feeds = parts('feed'), rewards = parts('combine');
    Widget ingredient((String, int) entry, {String? source}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          _treasureArt(entry.$1, 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    itemLabel(
                      entry.$1,
                      Text(
                        entry.$1,
                        style: body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '×${formatQuantity(entry.$2.toDouble())}',
                      style: body.copyWith(
                        color: palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                if (source != null) Text(source, style: small),
              ],
            ),
          ),
        ],
      ),
    );
    Widget heading(String label, Widget caption, Widget icon) => Row(
      children: [
        icon,
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: sectionTitle),
              caption,
            ],
          ),
        ),
      ],
    );
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: palette.surfaceInset,
        insetPadding: const EdgeInsets.all(18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.trimBright.withAlpha(140)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 756, maxHeight: 690),
          child: StatefulBuilder(
            builder: (_, update) {
              final jar = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading(
                    'Feed Jar',
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _treasureArt('Simple Alchemy', 19, openInfo: false),
                        const SizedBox(width: 4),
                        Text('Simple Alchemy', style: small),
                      ],
                    ),
                    _treasureArt('Feed Jar', 47),
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final feed in feeds)
                        quietChoice(
                          active: treasure.feed == feed.$1,
                          onTap: () => update(() => treasure.feed = feed.$1),
                          child: Text(feed.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final feed in feeds)
                    if (treasure.feed == feed.$1) ingredient(feed),
                  for (final e in parts('common')) ingredient(e),
                ],
              );
              final exchange = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading(
                    'Hand in to ${bowl['npc']}',
                    Text(bowl['place'], style: small),
                    Icon(
                      Icons.person_pin_circle_outlined,
                      size: 31,
                      color: palette.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final e in parts('handIn'))
                    ingredient(
                      e,
                      source: switch (e.$1) {
                        'Flavor Crystal' =>
                          'Chance from eligible Cooking recipes',
                        'Trace of Blessing' =>
                          'Chance from eligible Alchemy recipes',
                        _ => 'Made with Simple Alchemy',
                      },
                    ),
                  const SizedBox(height: 13),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(
                        palette.primary.withAlpha(18),
                        palette.surfaceRaised,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Quest rewards', style: sectionTitle),
                          const SizedBox(height: 4),
                          for (final e in rewards) ingredient(e),
                          Text(
                            'Also unlocks the “Sit, Wait” title.',
                            style: small,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ColoredBox(
                    color: palette.surfaceRaised,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 13, 10, 13),
                      child: Row(
                        children: [
                          _treasureArt(name, 58),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: sectionTitle.copyWith(fontSize: 26),
                                ),
                                Text('Unlimited pet feed', style: small),
                              ],
                            ),
                          ),
                          QuietIconButton(
                            tooltip: 'Close bowl recipe',
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => Navigator.of(dialogContext).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LayoutBuilder(
                            builder: (_, space) => space.maxWidth >= 596
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: jar),
                                      const SizedBox(width: 26),
                                      Expanded(child: exchange),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      jar,
                                      const SizedBox(height: 20),
                                      exchange,
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 17),
                          heading(
                            'Combine both rewards',
                            Text(
                              'Treasure Codex → Yaz’s Combinables Pouch',
                              style: small,
                            ),
                            _treasureArt(
                              'Yaz’s Combinables Pouch',
                              34,
                              openInfo: false,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Wrap(
                            spacing: 7,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (var i = 0; i < rewards.length; i++) ...[
                                if (i > 0) const Text('+'),
                                AppTooltip(
                                  message: rewards[i].$1,
                                  child: _treasureArt(rewards[i].$1, 36),
                                ),
                              ],
                              const Icon(Icons.arrow_forward, size: 17),
                              _treasureArt(name, 39),
                              Text(
                                name,
                                style: body.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
