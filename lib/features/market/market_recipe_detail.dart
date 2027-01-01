part of 'market_workspace.dart';

extension _MarketRecipeDetail on _MarketWorkspaceState {
  Widget routeTags(String name, {OpportunityMarketItem? dated}) {
    final item = dated ?? quote(name);
    return MarketCountBadges(
      showMarket: hasMarketSource(name),
      stock: dated?.stock ?? stockFor(name),
      preorders: dated != null || item?.bookIsFresh(today, _displayAge) == true
          ? item!.preorderCount
          : null,
      compactNumbers: true,
    );
  }

  Widget craftingStops(String name) {
    final plan = detailRoute(name);
    final prices = <String, double?>{};
    double? unit(String item) => prices.putIfAbsent(item, () => priceFor(item));
    final rate = marketNetRate(widget.app.marketTax.value);
    CraftStopComparison? compare(bool scratch) => plan.compare(
      fromScratch: scratch,
      yieldFor: _yieldFor,
      owned: (n) => useInventory ? ownedFor(n) : 0,
      buy: ingredientPrice,
      netSale: (n) => unit(n) == null ? null : unit(n)! * rate,
      marketable: (n) => ids.containsKey(n) && quote(n)?.unlisted != true,
    );
    final routes = {true: compare(true), false: compare(false)};
    final comparison = routes[fromScratch];
    final gaps = {
      for (final entry in routes.entries)
        if (studioTrial && entry.value != null)
          entry.key: entry.value!.supplyGaps(stockFor: stockFor, isNpc: isNpc),
    };
    final showSupply = gaps.values.any((items) => items.isNotEmpty);
    final selectedGaps = gaps[fromScratch] ?? const <MarketSupplyGap>[];
    final best = selectedGaps.isEmpty ? comparison?.best : null;
    String finishProfit(bool scratch) {
      final gain = routes[scratch]?.stops.last.gain?.round();
      return gain == null ? '—' : '${gain > 0 ? '+' : ''}${compact(gain)}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text('Profit at finish', style: sectionTitle),
        const SizedBox(height: 8),
        inset(
          Row(
            crossAxisAlignment: showSupply
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              for (final scratch in [true, false])
                Expanded(
                  child: Semantics(
                    selected: scratch == fromScratch,
                    child: quietChoice(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(scratch ? 'From scratch' : 'Final step'),
                          const SizedBox(height: 2),
                          Text(
                            finishProfit(scratch),
                            key: ValueKey('route-finish-$scratch'),
                            style: body.copyWith(fontWeight: FontWeight.w600),
                          ),
                          if (gaps[scratch]?.isNotEmpty == true)
                            Text(
                              gaps[scratch]!.first.stock == null
                                  ? 'Stock unknown'
                                  : 'Not enough stock',
                              key: ValueKey('route-stock-$scratch'),
                              textAlign: TextAlign.center,
                              style: small.copyWith(
                                color: gaps[scratch]!.first.stock == null
                                    ? spec.palette.textMuted
                                    : stockInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      active: fromScratch == scratch,
                      onTap: () => _updateDetail(() => fromScratch = scratch),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (selectedGaps.isNotEmpty) ...[
          for (final gap in selectedGaps.take(2)) _supplyRow(gap),
          if (selectedGaps.length > 2)
            ExpansionTile(
              key: ValueKey('route-more-stock-$name-$fromScratch'),
              title: Text(
                'Other ingredients to check (${selectedGaps.length - 2})',
                style: small,
              ),
              dense: true,
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              children: [
                for (final gap in selectedGaps.skip(2)) _supplyRow(gap),
              ],
            ),
        ],
        const SizedBox(height: 18),
        if (comparison == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('This route can’t be priced.', style: small),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    children: [
                      Text(
                        comparison.best == '' && comparison.sellIngredients == 0
                            ? 'Skip crafting'
                            : 'Sell ingredients',
                        style: body,
                      ),
                      if (best == '') stopBestTag(),
                    ],
                  ),
                ),
                OpportunitySilverAmount(
                  key: ValueKey('baseline-$name-$fromScratch'),
                  value: comparison.sellIngredients,
                  style: body,
                  wholeSilver: true,
                  silverSuffix: true,
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, box) {
              final iconSize = box.maxWidth < 410 ? 36.0 : 42.0;
              final numberWidth = (box.maxWidth * .17)
                  .clamp(52.0, 94.0)
                  .toDouble();
              Widget numeric(Widget child) => SizedBox(
                width: numberWidth,
                child: Align(alignment: Alignment.centerRight, child: child),
              );
              Widget amount(double? value, String column, String item) {
                final rounded = value?.round();
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: OpportunitySilverAmount(
                    key: ValueKey('route-$column-$item-$fromScratch'),
                    value: rounded,
                    showPlus: true,
                    wholeSilver: true,
                    style: body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: rounded == null || rounded == 0
                          ? spec.palette.textMuted
                          : rounded > 0
                          ? salesInk
                          : stockInk,
                    ),
                  ),
                );
              }

              return Column(
                children: [
                  Divider(height: 1, color: rule),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 6,
                    ),
                    child: Row(
                      children: [
                        Expanded(child: Text('Stop after', style: small)),
                        numeric(
                          Text(
                            'This step',
                            style: small,
                            textAlign: TextAlign.right,
                          ),
                        ),
                        const SizedBox(width: 6),
                        numeric(
                          Text(
                            'From start',
                            style: small,
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final stop in comparison.stops)
                    Container(
                      decoration: BoxDecoration(
                        color: best == stop.name
                            ? salesInk.withAlpha(25)
                            : null,
                        border: Border(top: BorderSide(color: rule)),
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: 9,
                        horizontal: 6,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: itemSources(
                              stop.name,
                              'stop',
                              Row(
                                children: [
                                  art(stop.name, iconSize),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 5,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            itemLabel(
                                              stop.name,
                                              Text(
                                                stop.name,
                                                style: body.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            if (best == stop.name)
                                              stopBestTag(),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        routeTags(stop.name),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          numeric(amount(stop.change, 'step', stop.name)),
                          const SizedBox(width: 6),
                          numeric(amount(stop.gain, 'total', stop.name)),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        Divider(height: 12, color: rule),
        Semantics(
          expanded: recipeOpen,
          child: InkWell(
            onTap: () => _updateDetail(() => recipeOpen = !recipeOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(
                    recipeOpen ? Icons.expand_more : Icons.chevron_right,
                    size: 19,
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Recipe', style: sectionTitle)),
                  if (useInventory) Text('For 1 craft', style: small),
                ],
              ),
            ),
          ),
        ),
        if (recipeOpen)
          ...routeIngredients(
            plan,
            name,
            name,
            {name},
            1,
            comparison?.maxBuyPrices ?? const {},
          ),
        ExpansionTile(
          key: ValueKey('craft-notes-$name'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          dense: true,
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            '${region.toUpperCase()} market · After tax',
            style: small,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'From scratch makes the ingredients. Final step starts with them. Both totals include leftovers and subtract purchases and the sale value of ingredients you use. Max buy is the most you can pay per purchased unit and still earn silver at the estimated sale price, with all other prices held fixed. Time and byproducts are excluded.',
                style: small,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _supplyRow(MarketSupplyGap gap) => Padding(
    key: ValueKey('route-supply-${gap.name}'),
    padding: const EdgeInsets.only(top: 9),
    child: itemSources(
      gap.name,
      'route-supply',
      Row(
        children: [
          art(gap.name, 34),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(gap.name, style: body),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    BuyCountBadge(quantity: gap.quantity),
                    MarketCountBadges(stock: gap.stock, preorders: null),
                    if (gap.missing case final missing?)
                      MissingCountBadge(missing: missing, emphasized: true),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      quantity: gap.quantity.ceil(),
    ),
  );

  Widget stopBestTag() => Container(
    decoration: BoxDecoration(
      color: salesInk.withAlpha(24),
      border: Border.all(color: salesInk.withAlpha(115)),
      borderRadius: BorderRadius.circular(3),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    child: Text(
      'Best stop',
      style: small.copyWith(fontWeight: FontWeight.w700, color: salesInk),
    ),
  );

  Iterable<Widget> routeIngredients(
    MarketCraftRoute plan,
    String parent,
    String path,
    Set<String> parents,
    double crafts,
    Map<String, int> maxBuyPrices,
  ) sync* {
    for (final entry in plan.materials[parent]!.entries) {
      final name = entry.key,
          required = entry.value * crafts,
          key = '$path/$name';
      final outputPerCraft = plan.materials.containsKey(name)
          ? _yieldFor(name)
          : 0.0;
      final canExpand =
          outputPerCraft.isFinite &&
          outputPerCraft > 0 &&
          !parents.contains(name);
      final limit = hasMarketSource(name) ? maxBuyPrices[name] : null;
      final expanded = canExpand && expandedBranches.contains(key);
      final line = Padding(
        padding: EdgeInsets.fromLTRB(
          (parents.length - 1).clamp(0, 3) * 8.0,
          8,
          0,
          8,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: canExpand
                  ? Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 18,
                    )
                  : null,
            ),
            art(name, 40),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      itemLabel(
                        name,
                        Text(
                          name,
                          style: body.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text('×${formatQuantity(required)}', style: small),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      InventoryCountBadge(owned: ownedFor(name)),
                      routeTags(name),
                      if (useInventory &&
                          parents.length == 1 &&
                          (!fromScratch || !plan.materials.containsKey(name)))
                        BuyCountBadge(quantity: quantityToBuy(name, required)),
                    ],
                  ),
                  if (limit != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Wrap(
                        key: ValueKey('max-buy-$key'),
                        spacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            limit > 0
                                ? 'Max buy / unit'
                                : 'No profitable buy price',
                            style: small,
                          ),
                          if (limit > 0)
                            SilverAmountContent(
                              child: Text(
                                formatQuantity(limit.toDouble()),
                                style: body,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
      yield Divider(height: 1, color: rule);
      yield itemSources(
        name,
        'recipe-$path',
        canExpand
            ? Semantics(
                expanded: expanded,
                child: InkWell(
                  key: ValueKey('market-branch-$key'),
                  onTap: () => _updateDetail(() {
                    if (expanded) {
                      expandedBranches.remove(key);
                    } else {
                      expandedBranches.add(key);
                    }
                  }),
                  child: line,
                ),
              )
            : line,
      );
      if (expanded) {
        yield* routeIngredients(
          plan,
          name,
          key,
          {...parents, name},
          math.max(1.0, (required / outputPerCraft - 1e-9).ceilToDouble()),
          fromScratch ? maxBuyPrices : const {},
        );
      }
    }
  }
}
