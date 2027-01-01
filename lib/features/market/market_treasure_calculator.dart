part of 'market_workspace.dart';

typedef _TreasurePurchase = ({
  int listed,
  int vendor,
  int short,
  int? bid,
  double? silver,
  bool estimated,
});

extension _TreasureCalculatorActions on _MarketWorkspaceState {
  _TreasurePurchase _ingredientPurchase(
    String name,
    int required, {
    required bool inventory,
    required bool market,
  }) {
    final held = inventory ? ownedFor(name).floor() : 0;
    var left = math.max(0, required - held);
    var cost = 0.0, estimated = false;
    var listed = 0, fromVendor = 0;
    int? bid;
    if (left > 0 && market) {
      final vendor = vendorPrice(name);
      final item = hasMarketSource(name) ? quote(name) : null;
      final stock = item?.stockFor(today, _displayAge);
      final freshBook =
          item != null &&
          !item.unlisted &&
          item.bookIsFresh(today, _displayAge);
      if (freshBook &&
          stock == item.asks!.fold<int>(0, (n, level) => n + level.quantity)) {
        final fill = fillMarketDepth(
          levels: vendor == null
              ? item.asks!
              : item.asks!.where((level) => level.price < vendor).toList(),
          quantity: left,
          buying: true,
        );
        listed = fill.filledQuantity;
        cost += fill.totalSilver;
      } else if (stock != null && stock > 0) {
        final price = recipeMarketUnitPrice(item, today, _displayAge);
        if (price != null && (vendor == null || price < vendor)) {
          listed = math.min(left, stock);
          cost += listed * price;
          estimated = true;
        }
      }
      left -= listed;
      if (left > 0 && vendor != null) {
        fromVendor = left;
        cost += left * vendor;
        left = 0;
      }
      if (left > 0 && freshBook) {
        bid = item.highestPreorderPrice;
        if (bid != null) {
          cost += left * bid;
          estimated = true;
        }
      }
    }
    return (
      listed: listed,
      vendor: fromVendor,
      short: left,
      bid: bid,
      silver: left == 0 || bid != null ? cost : null,
      estimated: estimated,
    );
  }

  Future<void> _openRecipeCalculator(_TreasureRecipe recipe) async {
    if (treasure.calculating) return;
    treasure.calculatorItem = recipe.name;
    if (!treasure.market && !_sharedPrices) _schedule();
    treasure.calculatorGraphs
      ..clear()
      ..add('sales');
    _resetChartRequest();
    views.clear();
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => _RecipeCalculator(owner: this, recipe: recipe),
      );
    } finally {
      if (mounted) {
        treasure.calculatorItem = null;
        _resetChartRequest();
        views.clear();
        _refreshView(full: false);
      }
    }
  }
}

class _RecipeCalculator extends StatefulWidget {
  const _RecipeCalculator({required this.owner, required this.recipe});
  final _MarketWorkspaceState owner;
  final _TreasureRecipe recipe;
  @override
  State<_RecipeCalculator> createState() => _RecipeCalculatorState();
}

class _RecipeCalculatorState extends State<_RecipeCalculator> {
  _MarketWorkspaceState get ui => widget.owner;
  late bool inventory = ui.treasure.inventory, market = ui.treasure.market;
  bool showHistory = false;
  final amount = TextEditingController();
  String quantity(num v) => formatQuantity(v.toDouble());

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ui.treasure.calculatorRevision,
    builder: (_, _) => _panel(),
  );

  Widget _panel() {
    final recipe = widget.recipe;
    final palette = ui.spec.palette;
    final active = inventory || market;
    final plan = _craftCapacity(
      recipe,
      (name) => inventory ? ui.ownedFor(name).floor() : 0,
      (name) => market ? ui._treasureSupply(name) : 0,
      (name) => market ? ui.vendorPrice(name) : null,
      market: market,
      active: active,
    );
    final raw = amount.text.trim();
    final count = raw.isEmpty
        ? 1
        : RegExp(r'^(?:\d+|\d{1,3}(?:\.\d{3})+)$').hasMatch(raw)
        ? int.tryParse(raw.replaceAll('.', ''))
        : null;
    final valid = count != null && count > 0 && count <= 0x7fffffff;
    final maximum = !active ? '—' : ui._capacityText(plan);
    final maxLabel = !plan.exact && plan.available > 0
        ? 'Confirmed $maximum'
        : 'Max $maximum';
    final canUseMax =
        active &&
        plan.available.isFinite &&
        plan.available > 0 &&
        plan.available <= 0x7fffffff;
    final row = {
      'name': recipe.name,
      'id': ui.keyFor(recipe.name)?.itemId ?? recipe.name,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !ui.mounted ||
          !ui.widget.active ||
          !ui.treasure.calculating) {
        return;
      }
      if (market) {
        ui._readBooks(
          {recipe.name, ...plan.inputs.keys}.where(ui.hasMarketSource),
        );
      }
    });
    if (showHistory) ui._showChartHistory([row]);
    final purchases = {
      if (valid && active)
        for (final e in plan.inputs.entries)
          e.key: ui._ingredientPurchase(
            e.key,
            e.value * count,
            inventory: inventory,
            market: market,
          ),
    };
    final complete =
        purchases.isNotEmpty && purchases.values.every((v) => v.silver != null);
    final total = complete
        ? purchases.values.fold<double>(0, (s, v) => s + v.silver!)
        : null;
    final margin = valid && active
        ? ui._treasureSaleMargin(plan, count, total, inventory: inventory)
        : null;
    final preorder = purchases.values.any((v) => v.bid != null);
    final estimated = purchases.values.any((v) => v.estimated);

    return Dialog(
      key: const ValueKey('treasure-calculator'),
      backgroundColor: palette.surfaceRaised,
      insetPadding: const EdgeInsets.all(14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.trimBright.withAlpha(145)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 536, maxHeight: 760),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 17, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Recipe calculator', style: ui.sectionTitle),
                  ),
                  QuietIconButton(
                    tooltip: 'Close calculator',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  ui._treasureArt(recipe.name, 58),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ui.itemLabel(
                          recipe.name,
                          Text(recipe.name, style: ui.detailTitle),
                        ),
                        if (ui._treasureBadges(
                              recipe.name,
                              useInventory: inventory,
                            )
                            case final tags?)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: tags,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 16,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 184,
                    child: TextField(
                      key: const ValueKey('calculator-crafts'),
                      controller: amount,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      style: ui.detailQuantity,
                      decoration: InputDecoration(
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        labelText: 'Crafts',
                        hintText: maxLabel,
                        hintStyle: ui.body.copyWith(color: palette.textMuted),
                        errorText: valid ? null : 'Enter a whole craft count',
                        suffixIcon: canUseMax
                            ? TextButton(
                                onPressed: () {
                                  amount.value = TextEditingValue(
                                    text: maximum,
                                    selection: TextSelection.collapsed(
                                      offset: maximum.length,
                                    ),
                                  );
                                  setState(() {});
                                },
                                child: const AppTooltip(
                                  message: 'Maximum with the ingredients shown',
                                  child: Text('Max'),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ui._choice(
                        'Use inventory',
                        inventory,
                        () => setState(() => inventory = !inventory),
                        AvailabilityGameIcon(
                          artwork: AvailabilityArtwork.inventory,
                          color: palette.text,
                          size: 23,
                        ),
                      ),
                      ui._choice(
                        'Use marketplace',
                        market,
                        () => setState(() => market = !market),
                        AvailabilityGameIcon(
                          artwork: AvailabilityArtwork.stock,
                          color: palette.text,
                          size: 23,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (raw.isNotEmpty && active)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(maxLabel, style: ui.small),
                ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Ingredients', style: ui.sectionTitle),
                  if (valid)
                    Text(
                      count == 1
                          ? 'For 1 craft'
                          : 'For ${quantity(count)} crafts',
                      style: ui.small,
                    ),
                ],
              ),
              for (final e in plan.inputs.entries)
                _ingredient(
                  e.key,
                  valid ? count * e.value : null,
                  purchases[e.key],
                  inventory,
                ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: palette.surfaceInset,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('Investment', style: ui.detailQuantity),
                        ),
                        OpportunitySilverAmount(
                          key: const ValueKey('calculator-total'),
                          value: total,
                          estimated: estimated,
                          showIcon: true,
                          style: ui.detailQuantity.copyWith(fontSize: 20),
                        ),
                      ],
                    ),
                    if (valid && active)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: ui._saleMarginTag(
                          margin,
                          const ValueKey('calculator-sale-margin'),
                          batch: true,
                        ),
                      ),
                    if (preorder ||
                        estimated ||
                        (total == null && active && valid))
                      Text(
                        !complete
                            ? (market
                                  ? 'Some ingredients have no purchase price.'
                                  : 'Inventory is short for this batch.')
                            : preorder
                            ? 'Includes estimated preorders.'
                            : 'Includes estimated listing prices.',
                        style: ui.small,
                      ),
                  ],
                ),
              ),
              if (ui.hasMarketSource(recipe.name)) ...[
                const SizedBox(height: 8),
                ui._historyHeading(showHistory, () {
                  setState(() => showHistory = !showHistory);
                  if (!showHistory) ui._resetChartRequest();
                }),
                if (showHistory) _history(row),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _ingredient(
    String name,
    int? required,
    _TreasurePurchase? buy,
    bool useInventory,
  ) {
    final badges = ui._treasureBadges(name, useInventory: useInventory);
    final desk = _Desk(ui.spec, ui._itemArtwork);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: ui.detailIngredient(
              name: name,
              surface: 'calculator-ingredient',
              quantity: required == null ? '—' : quantity(required),
              icon: ui._treasureArt(name, 42),
              badges: [
                ?badges,
                if (buy != null && buy.listed > 0)
                  if (ui.isNpc(name))
                    desk.buy(buy.listed, npc: false)
                  else
                    BuyCountBadge(quantity: buy.listed.toDouble()),
                if (buy != null && buy.vendor > 0)
                  if (ui.hasMarketSource(name))
                    desk.buy(buy.vendor, npc: true)
                  else
                    BuyCountBadge(quantity: buy.vendor.toDouble()),
                if (buy != null && buy.short > 0)
                  if (buy.bid != null)
                    PreorderCountBadge(quantity: buy.short.toDouble())
                  else
                    NeedCountBadge(need: buy.short.toDouble()),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (buy != null)
            OpportunitySilverAmount(
              key: ValueKey('calculator-cost-$name'),
              value: buy.silver,
              estimated: buy.estimated,
              showIcon: true,
              style: ui.detailQuantity,
            ),
        ],
      ),
    );
  }

  Widget _history(Map<String, dynamic> row) {
    final graphs = ui.treasure.calculatorGraphs;
    final readings = (ui.window(row)['sales'] as List).whereType<num>();
    final daily = readings.isEmpty
        ? null
        : readings.reduce((a, b) => a + b) / readings.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final mode in ['price', 'stock', 'sales'])
              ui.quietChoice(
                active: graphs.contains(mode),
                child: ui.graphLabel(mode),
                onTap: () => setState(() {
                  if (graphs.contains(mode)) {
                    if (graphs.length > 1) graphs.remove(mode);
                  } else {
                    graphs.add(mode);
                  }
                }),
              ),
          ],
        ),
        ui.marketCharts(row, expanded: true),
        if (daily != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${quantity(daily)} sold per day · ${readings.length} recorded days',
              style: ui.small,
            ),
          ),
      ],
    );
  }
}
