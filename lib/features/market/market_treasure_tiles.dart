part of 'market_workspace.dart';

extension _TreasureTiles on _MarketWorkspaceState {
  Widget _bowlButton() {
    final db = treasure.catalog!;
    return Column(
      children: [
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _showBowlGuide(db.bowl),
          style: OutlinedButton.styleFrom(
            foregroundColor: spec.palette.text,
            minimumSize: const Size(double.infinity, 64),
            backgroundColor: spec.palette.surfaceRaised.withAlpha(185),
            side: BorderSide(color: spec.palette.trim.withAlpha(155)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          icon: _treasureArt(db.bowl['name'], 48, openInfo: false),
          label: Text(
            'Bowl recipe',
            style: body.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _treasurePage() {
    final db = treasure.catalog;
    if (db == null) {
      return Center(
        child: treasure.failed
            ? TextButton(
                onPressed: _openTreasure,
                child: const Text('Retry treasure recipes'),
              )
            : const CircularProgressIndicator(),
      );
    }
    final titleStyle = spec.typography.section.smallCapsHeading.copyWith(
      fontSize: 37.5,
      height: 1.12,
    );
    final plans = treasure.plans(
      ownedFor,
      _treasureSupply,
      vendorPrice,
      _treasureSortValue,
      _treasureMatchesFilters,
    );
    final groups = <String, List<_CraftCapacity>>{
      for (final skill in ['Cooking', 'Alchemy'])
        if (treasure.skills.isEmpty || treasure.skills.contains(skill))
          skill: [
            for (final p in plans)
              if (p.recipe.skill == skill &&
                  p.recipe.name.toLowerCase().contains(treasure.query))
                p,
          ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showImperial)
          _treasureHeading()
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: LayoutBuilder(
              builder: (_, area) {
                final title = Text('Treasure crafts', style: titleStyle);
                final controls = DecoratedBox(
                  decoration: BoxDecoration(
                    color: spec.palette.surfaceRaised.withAlpha(104),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _treasureControls(),
                        regionSwitch,
                        _priceRefreshMenu(),
                      ],
                    ),
                  ),
                );
                if (area.maxWidth < 800) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 14), controls],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 20),
                    Transform.translate(
                      offset: const Offset(0, -6),
                      child: controls,
                    ),
                  ],
                );
              },
            ),
          ),
        LayoutBuilder(
          builder: (_, bounds) {
            final search = Container(
              width: 300,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: spec.palette.trimBright.withAlpha(105),
                  ),
                ),
              ),
              child: OpenItemSearch(
                key: const ValueKey('treasure-search'),
                controller: treasure.search,
                focusNode: treasure.focus,
                hint: 'Find a recipe',
                fontSize: 18,
                fontWeight: FontWeight.w500,
                onChanged: _filterTreasure,
                submit: () => _filterTreasure(treasure.search.text),
                onClear: treasure.search.text.isEmpty
                    ? null
                    : () {
                        treasure.search.clear();
                        _filterTreasure('');
                        treasure.focus.requestFocus();
                      },
              ),
            );
            final filters = Wrap(
              spacing: 18,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Sort', style: small),
                    const SizedBox(width: 8),
                    Flexible(
                      child: AppSelect<_TreasureSort>(
                        key: const ValueKey('treasure-sort'),
                        semanticLabel: 'Sort recipes',
                        inline: true,
                        value: treasure.sort,
                        items: [
                          for (final choice in _TreasureSort.values)
                            if (treasure.active || choice != _TreasureSort.cost)
                              choice,
                        ],
                        labelFor: (v) =>
                            !treasure.active && v == _TreasureSort.crafts
                            ? 'Name'
                            : v.label,
                        onChanged: (v) {
                          if (v != null && v != treasure.sort) {
                            _treasureFilter(() => treasure.sort = v);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                _treasureFilterMenu(),
              ],
            );
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 20,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [search, filters],
            );
          },
        ),
        const SizedBox(height: 22),
        Expanded(
          child: LayoutBuilder(
            builder: (_, space) {
              final vertical = space.maxWidth < 720;
              final panes = <Widget>[
                for (final e in groups.entries)
                  Expanded(
                    child: _TreasureSkillPane(
                      key: ValueKey(e.key),
                      owner: this,
                      skill: e.key,
                      plans: e.value,
                      sourceKey: (
                        treasure.inventory,
                        treasure.market,
                        region,
                        treasure.query,
                        treasure.craftable,
                        treasure.ordersOnly,
                        treasure.profitOnly,
                        treasure.sort,
                      ),
                    ),
                  ),
              ];
              final gap = SizedBox(
                width: vertical ? 0 : 28,
                height: vertical ? 20 : 0,
              );
              return Flex(
                direction: vertical ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < panes.length; i++) ...[
                    if (i != 0) gap,
                    panes[i],
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  String _capacityText(_CraftCapacity p) {
    if (p.available.isInfinite) return '∞';
    return !p.exact && p.available == 0
        ? '—'
        : formatQuantity(p.available.toDouble());
  }

  Widget _treasureFilterMenu() {
    final active = treasure.active;
    final count = [
      active && treasure.craftable,
      treasure.ordersOnly,
      active && treasure.profitOnly,
    ].where((v) => v).length;
    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(spec.palette.surfaceRaised),
      ),
      builder: (context, menu, _) => TextButton.icon(
        key: const ValueKey('treasure-filters'),
        icon: const Icon(Icons.filter_list_rounded, size: 18),
        label: Text(count == 0 ? 'Filters' : 'Filters · $count', style: body),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
      menuChildren: [
        CheckboxMenuButton(
          key: const ValueKey('treasure-available'),
          closeOnActivate: false,
          value: active && treasure.craftable,
          onChanged: active
              ? (v) => _treasureFilter(() => treasure.craftable = v == true)
              : null,
          child: const Text('Ingredients available'),
        ),
        CheckboxMenuButton(
          key: const ValueKey('treasure-orders'),
          closeOnActivate: false,
          value: treasure.ordersOnly,
          onChanged: (v) =>
              _treasureFilter(() => treasure.ordersOnly = v == true),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AvailabilityGameIcon(
                artwork: AvailabilityArtwork.preorders,
                color: spec.palette.text,
                size: 15,
              ),
              const SizedBox(width: 6),
              const Text('Preorders'),
            ],
          ),
        ),
        CheckboxMenuButton(
          key: const ValueKey('treasure-profit'),
          closeOnActivate: false,
          value: active && treasure.profitOnly,
          onChanged: active
              ? (v) => _treasureFilter(() => treasure.profitOnly = v == true)
              : null,
          child: const SilverAmountContent(child: Text('Profit')),
        ),
      ],
    );
  }

  Widget? _treasureBadges(
    String name, {
    List<Widget> amounts = const [],
    bool? useInventory,
  }) {
    final inventory = useInventory ?? treasure.inventory;
    final marketItem = hasMarketSource(name);
    if (!inventory && !marketItem && amounts.isEmpty) return null;
    final q = marketItem ? quote(name) : null;
    return Wrap(
      spacing: 6,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (inventory)
          InventoryCountBadge(
            owned: ownedFor(name),
            density: MarketBadgeDensity.compact,
          ),
        if (marketItem)
          MarketCountBadges(
            density: MarketBadgeDensity.compact,
            stock: stockFor(name),
            preorders: q?.bookIsFresh(today, _displayAge) == true
                ? q!.preorderCount
                : null,
            compactNumbers: true,
          ),
        ...amounts,
      ],
    );
  }

  Widget _craftCount(_CraftCapacity p) {
    final text = _capacityText(p);
    return AppTooltip(
      message: p.available.isInfinite
          ? 'All ingredients are sold by NPCs'
          : p.exact
          ? '$text crafts'
          : p.available == 0
          ? 'Ingredient stock unknown'
          : '$text confirmed crafts. Some stock is unknown.',
      child: Text(
        text,
        style: body.copyWith(
          fontSize: 16.5,
          height: 1.12,
          fontWeight: FontWeight.w700,
          color: p.available > 0
              ? (spec.brightness == Brightness.light
                    ? spec.palette.text
                    : Color.lerp(spec.palette.warning, spec.palette.text, .55))
              : spec.palette.textMuted,
        ),
      ),
    );
  }

  Color _artworkAccent(bool cooking) {
    final palette = spec.palette;
    return cooking
        ? Color.lerp(palette.warning, palette.textMuted, .18)!
        : Color.lerp(palette.primary, palette.textMuted, .42)!;
  }

  Widget _recipeTile(_CraftCapacity p, VoidCallback onTap) {
    final name = p.recipe.name, selected = treasure.open == name;
    if (_showImperial) return _treasurePreviewRow(p, onTap);
    final mode = p.recipe.skill == 'Cooking'
        ? CraftMode.cooking
        : CraftMode.alchemy;
    final title = itemLabel(
      name,
      Text(
        name,
        style: body.copyWith(
          fontSize: 15.5,
          height: 1.18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final art = _treasureArt(
      name,
      49,
      shortageHint: p.missingForOneCraft.isEmpty
          ? null
          : 'Missing for one craft: ${p.missingForOneCraft.join(', ')}',
    );
    final count = _craftCount(p);
    final badges = _treasureBadges(name, amounts: _craftMoneyTags(p));
    final meta = small.copyWith(fontSize: 12.5, height: 1.15);
    final capacity = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Crafts', style: meta),
        const SizedBox(width: 7),
        count,
      ],
    );
    final accent = _artworkAccent(mode == CraftMode.cooking);
    final palette = spec.palette;
    final surface = Material(
      color: selected
          ? Color.alphaBlend(accent.withAlpha(37), palette.surfaceRaised)
          : palette.surfaceRaised.withAlpha(150),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(
          color: selected ? accent.withAlpha(125) : palette.trim.withAlpha(78),
        ),
      ),
      child: InkWell(
        key: ValueKey('skill-recipe-$name'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 126),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned(
                left: 1,
                top: 1,
                bottom: 1,
                width: 69,
                child: Ink(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [accent.withAlpha(70), accent.withAlpha(23)],
                    ),
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(8),
                    ),
                  ),
                  child: Center(child: art),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(83, 12, 10, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    if (treasure.active) ...[
                      const SizedBox(height: 7),
                      capacity,
                    ],
                    if (badges != null) ...[const SizedBox(height: 12), badges],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return itemSources(
      name,
      'treasure',
      surface,
      recipeMode: mode,
      openRecipeCalculator: () => _openRecipeCalculator(p.recipe),
    );
  }

  List<Widget> _craftMoneyTags(_CraftCapacity p, {bool detail = false}) {
    if (!treasure.active) return const [];
    final cost = _treasurePurchaseCost(p, 1);
    final margin = _treasureSaleMargin(
      p,
      1,
      cost?.silver,
      inventory: treasure.inventory,
    );
    final surface = detail ? 'detail' : 'tile';
    return [
      if (cost != null) _craftCostTag(p, cost, detail: detail),
      if (margin != null || detail)
        _saleMarginTag(
          margin,
          ValueKey('treasure-margin-$surface-${p.recipe.name}'),
        ),
    ];
  }

  Widget _saleMarginTag(double? margin, Key amountKey, {bool batch = false}) {
    final rounded = margin?.round();
    final color = rounded == null || rounded == 0
        ? spec.palette.textMuted
        : rounded > 0
        ? salesInk
        : stockInk;
    return AppTooltip(
      message:
          'Estimated after-tax sale of the main output per ${batch ? 'batch' : 'craft'}, less purchases and the value of ingredients used from inventory. NPC-only supplies use their shop price.',
      child: Wrap(
        spacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            rounded == null || rounded >= 0 ? 'Est. profit' : 'Est. loss',
            style: small.copyWith(color: color),
          ),
          OpportunitySilverAmount(
            key: amountKey,
            value: margin,
            showPlus: true,
            showIcon: true,
            style: body.copyWith(
              fontSize: batch ? 16 : 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _craftCostTag(
    _CraftCapacity p,
    ({double silver, bool estimated}) cost, {
    required bool detail,
  }) {
    final paint = spec.palette;
    return AppTooltip(
      message: cost.estimated
          ? 'Cost per craft estimated from available prices or preorders'
          : 'Cost per craft',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: paint.surfaceRaised,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: paint.trim.withAlpha(105)),
        ),
        child: OpportunitySilverAmount(
          key: ValueKey(
            'treasure-${detail ? 'detail-cost' : 'unit-cost'}-${p.recipe.name}',
          ),
          value: cost.silver,
          estimated: cost.estimated,
          showIcon: true,
          style: body.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _TreasureSkillPane extends StatefulWidget {
  const _TreasureSkillPane({
    super.key,
    required this.owner,
    required this.skill,
    required this.plans,
    required this.sourceKey,
  });
  final _MarketWorkspaceState owner;
  final String skill;
  final List<_CraftCapacity> plans;
  final (bool, bool, String, String, bool, bool, bool, _TreasureSort) sourceKey;
  @override
  State<_TreasureSkillPane> createState() => _TreasureSkillPaneState();
}

class _TreasureSkillPaneState extends State<_TreasureSkillPane> {
  final scroll = ScrollController(keepScrollOffset: false);
  @override
  void didUpdateWidget(_TreasureSkillPane old) {
    super.didUpdateWidget(old);
    if (widget.sourceKey != old.sourceKey && scroll.hasClients) {
      scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = widget.owner, cook = widget.skill == 'Cooking';
    final accent = ui._artworkAccent(cook);
    final ink = Color.lerp(accent, ui.spec.palette.text, .48)!;
    return LayoutBuilder(
      builder: (_, space) {
        final selected = widget.plans
            .where((p) => p.recipe.name == ui.treasure.open)
            .firstOrNull;
        final docked = space.maxWidth >= 880 && selected != null;
        final detailWidth = (space.maxWidth * .41).clamp(365.0, 490.0);
        final gridWidth = space.maxWidth - (docked ? detailWidth + 18 : 0);
        final columns = math.max(
          1,
          (gridWidth / (_showImperial ? 500 : 266)).floor(),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withAlpha(34),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: AppVectorGlyph(
                      cook ? 'pot' : 'flask',
                      size: 22,
                      color: ink,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      widget.skill,
                      style: ui.sectionTitle.copyWith(
                        fontSize: studioTrial ? 29 : 24,
                        height: 1.18,
                        shadows:
                            studioTrial && ui.spec.brightness == Brightness.dark
                            ? [
                                Shadow(
                                  color: ui.spec.palette.canvasDeep.withAlpha(
                                    174,
                                  ),
                                  blurRadius: 5,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                  if (_showImperial)
                    Padding(
                      padding: const EdgeInsets.only(right: 18),
                      child: Text(
                        ui.treasure.active
                            ? 'Crafts'
                            : '${widget.plans.length} recipes',
                        style: ui.meta.copyWith(
                          fontSize: studioTrial ? 16 : 15,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: widget.plans.isEmpty
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: Text('No matching recipes', style: ui.small),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (docked && widget.plans.length < columns)
                          SizedBox(
                            width: math.min(
                              gridWidth,
                              320.0 * widget.plans.length,
                            ),
                            child: _tiles(
                              widget.plans.length,
                              inlineDetails: false,
                            ),
                          )
                        else
                          Expanded(
                            child: _tiles(columns, inlineDetails: !docked),
                          ),
                        if (docked) ...[
                          const SizedBox(width: 18),
                          SizedBox(
                            key: const ValueKey('treasure-detail-rail'),
                            width: detailWidth,
                            child: SingleChildScrollView(
                              key: ValueKey(selected.recipe.name),
                              primary: false,
                              child: ui._treasureDetails(selected),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _tiles(int columns, {required bool inlineDetails}) {
    final ui = widget.owner;
    final count = (widget.plans.length / columns).ceil();
    return Scrollbar(
      controller: scroll,
      thumbVisibility: true,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.builder(
          key: ValueKey('skill-scroll-${widget.skill}'),
          primary: false,
          controller: scroll,
          padding: const EdgeInsets.only(right: 6),
          itemCount: count,
          itemBuilder: (_, index) {
            final start = index * columns;
            final here = widget.plans
                .getRange(start, math.min(start + columns, widget.plans.length))
                .toList();
            final open = here
                .where((p) => p.recipe.name == ui.treasure.open)
                .firstOrNull;
            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var j = 0; j < columns; j++) ...[
                      if (j > 0) const SizedBox(width: 12),
                      Expanded(
                        child: j >= here.length
                            ? const SizedBox.shrink()
                            : ui._recipeTile(here[j], () {
                                final recipe = here[j].recipe;
                                ui._updateDetail(() {
                                  ui.treasure.open =
                                      ui.treasure.open == recipe.name
                                      ? null
                                      : recipe.name;
                                  ui.treasure.showHistory = false;
                                  ui.treasure.showIngredients = true;
                                  ui.treasure.historyItem = null;
                                });
                              }),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                if (inlineDetails && open != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 540),
                        child: ui._treasureDetails(open),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
