part of 'application_workspace.dart';

/// Local, read-only navigation. Only an explicit action leaves the finder.
enum _FindRoute {
  planner,
  target,
  inventory,
  recipe,
  market,
  sources,
  gather,
  fish,
  copy,
}

class _FindLink {
  const _FindLink(
    this.route, {
    required this.item,
    this.market,
    this.mode,
    this.fishId,
    this.map,
    this.target,
  });
  final _FindRoute route;
  final String item;
  final String? market;
  final CraftMode? mode;
  final int? fishId;
  final PlannerMapLookupRequest? map;
  final PlannerTargetRequest? target;
}

const _fishArt =
    'packages/bdo_fishing_core/assets/fish_companion/static/fishystuff.png';

final _separator = RegExp(r"[^\p{L}\p{N}]+", unicode: true);
String _fold(String s) => s
    .toLowerCase()
    .replaceAll("'", '')
    .replaceAll('’', '')
    .replaceAll(_separator, ' ')
    .trim();

bool _mealGuideQuery(String query) =>
    GukbapLab.enabled && const {'gukbap', 'cookbook'}.contains(query);

class _FinderHit {
  _FinderHit(this.title, {this.item, this.mode, this.fish})
    : assert(item != null || fish != null),
      key = _fold(title),
      keywords = _fold(
        [
          title,
          ?mode?.label,
          ?item?.name,
          ?item?.vendor,
          ?item?.searchKeywords,
          if (fish != null)
            'fish ${fish.name} ${fish.id} ${fish.methods} ${fish.grade}',
        ].join(' '),
      );

  final String title, key, keywords;
  final InventoryItemRecord? item;
  final CraftMode? mode;
  final FinderFish? fish;

  String get name => item?.name ?? fish!.name;

  _FindLink get primary {
    if (mode != null) {
      return _FindLink(_FindRoute.recipe, item: name, mode: mode);
    }
    if (fish case final species?) {
      return _FindLink(_FindRoute.fish, item: name, fishId: species.id);
    }
    return _FindLink(_FindRoute.inventory, item: name);
  }

  Widget icon(
    PlannerApplicationController app,
    CatalogRepository catalog,
    double size,
  ) {
    final species = fish;
    if (species == null) {
      return ModeItemIcon(
        controller: app.active,
        name: name,
        size: size,
        catalogRepository: catalog,
      );
    }
    return ItemIconFrame(
      size: size,
      grade: switch (species.grade) {
        'Prize' => 4,
        'Rare' => 3,
        'HighQuality' => 2,
        'General' => 1,
        _ => null,
      },
      child: Image.asset(species.art ?? _fishArt, fit: BoxFit.contain),
    );
  }
}

/// A link to a single output. A workshop reference has no personal craft route.
typedef _FinderUse = ({
  String name,
  CraftMode? mode,
  String method,
  double? quantity,
  RecipeBookUseRoute? route,
});

/// InventoryProjection already joins all three professions and deduplicates
/// variants. Keep the index outside the widget tree and refresh only on demand.
class _FinderIndex {
  final _recent = <String>[];
  // Match a saved catch to its map entry without duplicating inventory rows.
  static final _fishByName = {for (final f in finderFish) _fold(f.name): f};
  final comparable = <String>{};
  RecipeBookUsageIndex? _usage;
  final _workshops = <String, List<_FinderUse>>{};
  final items = <String, _FinderHit>{};
  List<ModeState>? _states;
  List<Object>? _catalogs;
  List<Object>? _plans;
  CraftMode? _preferredMode;

  List<_FinderUse> usesFor(
    PlannerApplicationController app,
    CatalogRepository catalog,
    String name,
  ) {
    // The full index depends on the recipe catalogs. A new search, market
    // update or inventory count must not rebuild it.
    final usage = _usage ??= RecipeBookUsageIndex.build(
      recipesByMode: {for (final m in app.modes.values) m.mode: m.recipes},
      rules: app.plannerRules,
    );
    final direct = <_FinderUse>[];
    final alternatives = <_FinderUse>[];
    final uses = RecipeBookController.displayUses(
      usage.snapshotFor(name, currentMode: app.active.mode),
      catalog,
    );
    for (final entry in uses.entries) {
      if (!items.containsKey(entry.name)) continue;
      final route = entry.preferredRoute(
        app.modes[entry.mode]!.selectedRecipeVariantId(entry.name),
      );
      if (route == null) continue;
      final required = route.matches.any(
        (match) => match.kind == RecipeBookUseKind.requiredIngredient,
      );
      // The exact same Simple Cooking conversion is present in two catalogs.
      // Keep the preferred mode and leave distinct recipes alone.
      if (!studioTrial &&
          required &&
          GukbapLab.find(entry.name)?.special == true &&
          direct.any(
            (use) =>
                use.name == entry.name &&
                use.method == route.method &&
                use.quantity == route.matches.singleOrNull?.sourceQuantity,
          )) {
        continue;
      }
      (required ? direct : alternatives).add((
        name: entry.name,
        mode: entry.mode,
        method: route.method ?? entry.mode.label,
        // Avoid implying that a substitute must fill several separate slots.
        quantity: route.matches.length == 1
            ? route.matches.single.sourceQuantity
            : null,
        route: route,
      ));
    }
    return [...direct, ...?_workshops[_fold(name)], ...alternatives];
  }

  void remember(String name) {
    _recent.remove(name);
    _recent.insert(0, name);
    if (_recent.length > 5) _recent.removeLast();
  }

  void refresh(PlannerApplicationController app, CatalogRepository catalog) {
    final modes = app.modes.values;
    final states = [for (final m in modes) m.state.value];
    final catalogs = <Object>[for (final m in modes) m.recipes];
    final plans = <Object>[for (final m in modes) m.plan.value];
    final before = _states;
    final sameItems =
        before != null &&
        listEquals(_catalogs, catalogs) &&
        states.asMap().entries.every((entry) {
          final old = before[entry.key];
          final current = entry.value;
          return identical(old, current) ||
              (mapEquals(old.inventory, current.inventory) &&
                  mapEquals(old.ingredientMeta, current.ingredientMeta) &&
                  mapEquals(old.recipeEdits, current.recipeEdits) &&
                  listEquals(old.customCategories, current.customCategories) &&
                  setEquals(old.hiddenItems, current.hiddenItems));
        });

    // A tab switch only changes the preferred recipe for names shared by
    // multiple professions. Preserve the normalized item and vendor index.
    if (!sameItems || _preferredMode != app.activeMode.value) {
      final recipes = <String, CraftMode>{
        for (final m in [...modes, app.active])
          for (final name in m.craftableNames) name: m.mode,
      };
      if (!sameItems) {
        items.clear();
        // Catalog precedence should stay stable as the active tab changes.
        final inventory = InventoryProjection.assemble(
          app.modes[CraftMode.alchemy]!,
        );
        final fish = Map.of(_fishByName);
        for (final item in inventory.items) {
          if (item.equipmentLike) continue;
          items[item.name] = _FinderHit(
            itemDisplayName(item.name),
            item: item,
            mode: recipes[item.name],
            fish: fish.remove(_fold(item.name)),
          );
        }
        for (final species in fish.values) {
          items[species.name] = _FinderHit(species.name, fish: species);
        }
      } else {
        for (final entry in items.entries) {
          final hit = entry.value;
          final next = recipes[entry.key];
          if (next != hit.mode) {
            items[entry.key] = _FinderHit(
              hit.title,
              item: hit.item,
              fish: hit.fish,
              mode: next,
            );
          }
        }
      }
      _preferredMode = app.activeMode.value;
    }

    if (!listEquals(_catalogs, catalogs)) {
      _usage = null;
      _workshops.clear();
      // The Recipe Book intentionally excludes worker-only references from
      // targets. Keep these browsable without making them craftable.
      for (final recipe in app.modes[CraftMode.processing]!.recipes.values) {
        if (!recipe.isManualConversion ||
            recipe.method?.endsWith('Workshop') != true ||
            !items.containsKey(recipe.name)) {
          continue;
        }
        for (final input in recipe.ingredients) {
          (_workshops[_fold(input.name)] ??= []).add((
            name: recipe.name,
            mode: null,
            method: recipe.method!,
            quantity: input.quantity,
            route: null,
          ));
        }
      }
    }
    _states = states;
    _catalogs = catalogs;
    if (sameItems &&
        listEquals(_plans, plans) &&
        states.asMap().entries.every((e) {
          final old = before[e.key];
          return identical(old, e.value) ||
              (identical(old.market, e.value.market) &&
                  mapEquals(
                    old.recipeVariantChoices,
                    e.value.recipeVariantChoices,
                  ));
        })) {
      return;
    }
    _plans = plans;
    comparable.clear();
    for (final m in app.modes.values) {
      final all = m.recipes;
      for (final name in m.craftableNames) {
        final definition = all[name];
        final recipe = definition != null && definition.hasRecipeVariants
            ? definition.resolveVariant(m.selectedRecipeVariantId(name))
            : definition;
        if (recipe == null) continue;
        if (recipe.ingredients.length == 1 &&
            int.tryParse(
                  catalog.bundledMarketId(name) ?? recipe.marketId ?? '',
                ) !=
                null) {
          comparable.add(recipe.ingredients.single.name);
        }
      }
    }
  }

  List<_FinderHit> search(String query, String current) {
    final q = _fold(query);
    if (q.isEmpty) {
      final recent = [
        for (final name in {..._recent, current}) ?items[name],
      ];
      if (recent.isNotEmpty) return recent;
      // A new profile can have neither history nor a selected recipe.
      return items.values.where((hit) => hit.mode != null).take(5).toList();
    }
    final terms = q.split(' ');
    final groups = List.generate(5, (_) => <_FinderHit>[]);
    for (final hit in items.values) {
      if (!terms.every(hit.keywords.contains)) continue;
      final k = hit.key;
      final rank = k == q
          ? 0
          : k.startsWith(q)
          ? 1
          : k.contains(q)
          ? 2
          : terms.every(k.contains)
          ? 3
          : 4;
      groups[rank].add(hit);
    }
    final hits = [for (final group in groups) ...group];
    if (!_mealGuideQuery(q)) return hits;
    // Keep actual hits for all actions, including keyboard navigation. Leave
    // any custom matches in the normal list if the catalog differs.
    final meals = [for (final meal in GukbapLab.meals) ?items[meal.name]];
    return [...meals, ...hits.where((hit) => !meals.contains(hit))];
  }
}

/// Fixed-size hit targets keep all three icons anchored as tabs change.
class _TitleTools extends StatelessWidget {
  const _TitleTools({
    required this.controller,
    required this.onFailstacks,
    required this.plannerMaximum,
    required this.onOpenPlannerSize,
    required this.onFind,
    required this.onTool,
    required this.view,
  });
  final String view;
  final PlannerApplicationController controller;
  final ValueListenable<double> plannerMaximum;
  final VoidCallback onOpenPlannerSize;
  final VoidCallback onFind;
  final VoidCallback onFailstacks;
  final ValueChanged<ShellDestination> onTool;

  @override
  Widget build(BuildContext context) {
    final p = context.visualTheme.palette;
    Widget tool(
      String key,
      String label,
      IconData icon,
      VoidCallback action, {
      bool selected = false,
      ({String label, VoidCallback action})? shortcut,
      FocusNode? focus,
      bool? expanded,
    }) {
      final accent = p.primaryBright;
      return Semantics(
        label: label,
        button: true,
        selected: selected,
        expanded: expanded,
        customSemanticsActions: shortcut == null
            ? null
            : {CustomSemanticsAction(label: shortcut.label): shortcut.action},
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('lantern-$key'),
            onTap: action,
            focusNode: focus,
            onSecondaryTap: shortcut?.action,
            mouseCursor: SystemMouseCursors.click,
            hoverColor: p.text.withAlpha(19),
            focusColor: accent.withAlpha(45),
            borderRadius: BorderRadius.circular(7),
            child: AnimatedContainer(
              width: 38,
              height: 34,
              duration: motionAllowed(context)
                  ? const Duration(milliseconds: 170)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: accent.withAlpha(selected ? 30 : 0),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: accent.withAlpha(selected ? 95 : 0)),
              ),
              child: Icon(icon, size: 22, color: selected ? accent : p.text),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tool(
            'open',
            'Find items, recipes and fish, Control K',
            Icons.search_rounded,
            onFind,
          ),
          const SizedBox(width: 2),
          PlannerSizeTitleAction(
            controller: controller,
            maximum: plannerMaximum,
            plannerVisible: view == 'plan',
            onOpen: onOpenPlannerSize,
            shortcutBuilder: (focus, toggle, showing) => tool(
              'appearance',
              'Appearance',
              Icons.palette_outlined,
              () {
                if (showing) toggle();
                onTool(ShellDestination.appearance);
              },
              selected: view == 'appearance' || showing,
              shortcut: (label: 'Planner size', action: toggle),
              focus: focus,
              expanded: showing,
            ),
          ),
          const SizedBox(width: 2),
          tool(
            'profile',
            'Craft Profile',
            Icons.person_outline,
            () => onTool(ShellDestination.data),
            selected: view == 'data',
            shortcut: (label: 'Failstacks', action: onFailstacks),
          ),
          const SizedBox(width: 9),
          SizedBox(
            width: 1,
            height: 18,
            child: ColoredBox(color: p.trimBright.withAlpha(84)),
          ),
        ],
      ),
    );
  }
}

typedef _FindPosition = ({
  TextEditingValue query,
  String? selected,
  double scroll,
  _FinderUse? via,
});

typedef _FindBookmark = ({
  _FindPosition position,
  List<_FindPosition> back,
  PageStorageBucket details,
  String? hover,
  bool hero,
});

typedef _FindSelection = ({_FindLink link, _FindBookmark bookmark});

class _FindPanel extends StatefulWidget {
  const _FindPanel({
    this.resume,
    required this.app,
    required this.index,
    required this.catalog,
    required this.lookup,
  });
  final PlannerApplicationController app;
  final _FinderIndex index;
  final CatalogRepository catalog;
  final ResolvePlannerMapLookup lookup;

  @override
  State<_FindPanel> createState() => _FindPanelState();
  final _FindBookmark? resume;
}

class _FindPanelState extends State<_FindPanel> {
  final _text = TextEditingController();
  final _input = FocusNode();
  late final _scroll = ScrollController(
    initialScrollOffset: widget.resume?.position.scroll ?? 0,
    keepScrollOffset: false,
  );
  late final _details = widget.resume?.details ?? PageStorageBucket();
  final _resumeAnchor = GlobalKey();

  _FindPosition get _position => (
    query: _text.value,
    selected: _hit?.name,
    scroll: _scroll.hasClients ? _scroll.offset : 0.0,
    via: _via,
  );
  _FindBookmark bookmark([BuildContext? source]) => (
    position: _position,
    back: List.of(_back),
    details: _details,
    hover: source?.findAncestorWidgetOfExactType<ItemReferenceCard>()?.name,
    hero: source?.findAncestorStateOfType<_FindPreviewState>() != null,
  );
  final _back = <_FindPosition>[];
  _FinderUse? _via;
  late List<_FinderHit> _hits;
  int _cursor = 0;
  double _extent = 56;
  String get _current => widget.app.active.state.value.target;
  _FinderHit? get _hit => _hits.elementAtOrNull(_cursor);
  final _selectedCell = GlobalKey();
  GukbapActions? _bowls;

  GukbapActions _bowlActions() {
    if (_bowls case final actions?) return actions;
    final cooking = widget.app.modes[CraftMode.cooking]!;
    final book = RecipeBookController(
      modeController: cooking,
      catalogRepository: widget.catalog,
      callingContext: RecipeBookCallingContext.planner,
      allowedTargets: cooking.craftableNames,
    );
    void target(PlannerTargetRequest request) {
      _open(
        _FindLink(_FindRoute.target, item: request.exactName, target: request),
      );
    }

    return _bowls = GukbapActions(
      controller: book,
      anchorKey: (name, hero) =>
          widget.resume?.hover == name && widget.resume?.hero == hero
          ? _resumeAnchor
          : null,
      onTarget: (name, mode) =>
          target(PlannerTargetRequest(exactName: name, mode: mode)),
      onUseFormula: (formula) => target(
        PlannerTargetRequest(
          exactName: formula.outputName,
          mode: formula.mode!,
          variantId: formula.variantId,
          ingredientSelections: book.ingredientSelectionsForFormula(formula),
        ),
      ),
    );
  }

  bool get _mealGuide =>
      GukbapLab.enabled &&
      _mealGuideQuery(_fold(_text.text)) &&
      _hits.length == GukbapLab.meals.length &&
      _hits.every((hit) => GukbapLab.find(hit.name) != null);

  @override
  void initState() {
    super.initState();
    widget.index.refresh(widget.app, widget.catalog);
    final resume = widget.resume;
    if (resume != null) {
      _text.value = resume.position.query;
      _via = resume.position.via;
      _back.addAll(resume.back);
    }
    _hits = widget.index.search(_text.text, _current);
    if (resume != null) {
      final selected = _hits.indexWhere(
        (h) => h.name == resume.position.selected,
      );
      if (selected >= 0) _cursor = selected;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _resumeAnchor.currentContext
            ?.findAncestorStateOfType<TooltipState>()
            ?.ensureTooltipVisible();
      });
    }
    _input.requestFocus();
  }

  @override
  void dispose() {
    _bowls?.controller.dispose();
    _text.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _update(String query, {int selected = 0, _FinderUse? via}) {
    setState(() {
      _hits = widget.index.search(query, _current);
      _cursor = selected < _hits.length ? selected : 0;
      _via = via;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_cursor > 0) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_mealGuide) {
        if (_selectedCell.currentContext case final cell?) {
          Scrollable.ensureVisible(cell, alignment: .5);
        }
        return;
      }
      final position = _scroll.position;
      final y = _cursor * _extent;
      if (y < position.pixels ||
          y + _extent > position.pixels + position.viewportDimension) {
        final target = y < position.pixels
            ? y
            : y + _extent - position.viewportDimension;
        _scroll.jumpTo(target.clamp(0, position.maxScrollExtent));
      }
    });
  }

  void _step(int delta) {
    if (_hits.isEmpty) return;
    setState(() {
      _cursor = (_cursor + delta) % _hits.length;
      _via = null;
    });
    _reveal();
  }

  void _open(_FindLink link) {
    if (!ModalRoute.of(context)!.isCurrent) return;
    Navigator.of(context).pop((link: link, bookmark: bookmark()));
  }

  void _enter() {
    if (_hit case final hit?) _open(hit.primary);
  }

  void _selectText(String query, {int selected = 0, _FinderUse? via}) {
    _text.value = TextEditingValue(
      text: query,
      selection: TextSelection(baseOffset: 0, extentOffset: query.length),
    );
    _update(query, selected: selected, via: via);
    _input.requestFocus();
  }

  void _drill(String name, [_FinderUse? via]) {
    final previous = _back.indexWhere((e) => e.selected == name);
    if (previous >= 0) {
      final position = _back[previous];
      _back.removeRange(previous, _back.length);
      _restore(position);
      return;
    }
    if (_back.length == 16) _back.removeAt(0);
    _back.add(_position);
    final title = itemDisplayName(name);
    final hits = widget.index.search(title, _current);
    final index = hits.indexWhere((e) => e.name == name);
    _selectText(title, selected: index < 0 ? 0 : index, via: via);
  }

  void _goBack() {
    if (_back.isEmpty) return;
    _restore(_back.removeLast());
  }

  void _restore(_FindPosition position) {
    // Recent results can move when visiting a map or another workspace.
    // Resolve the original hit by name and restore both the caret and list.
    _text.value = position.query;
    final hits = widget.index.search(_text.text, _current);
    setState(() {
      _hits = hits;
      final index = hits.indexWhere((hit) => hit.name == position.selected);
      _cursor = index < 0 ? 0 : index;
      _via = index < 0 ? null : position.via;
    });
    _input.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || !identical(_hits, hits)) return;
      _scroll.jumpTo(
        position.scroll.clamp(0, _scroll.position.maxScrollExtent),
      );
    });
  }

  Widget _fitnessTable(
    BuildContext context,
    Widget Function(int, Widget) hitButton,
  ) {
    return SingleChildScrollView(
      key: const ValueKey('gukbap-fitness'),
      controller: _scroll,
      child: GukbapLevelTable(
        hitButton: hitButton,
        actions: _bowlActions(),
        selected: _cursor,
        selectedKey: _selectedCell,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final p = spec.palette;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    _extent = 54 + 26 * (scale - 1).clamp(0.0, 4.0);
    final hit = _hit;
    final guide = _mealGuide;
    Widget hitButton(int i, Widget child) {
      final h = _hits[i];
      final selected = i == _cursor;
      final button = Semantics(
        selected: selected,
        button: true,
        child: Padding(
          padding: guide
              ? const EdgeInsets.all(2)
              : const EdgeInsets.only(right: 10, bottom: 3),
          child: Material(
            color: selected
                ? p.primaryBright.withAlpha(35)
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
              side: BorderSide(
                color: selected
                    ? p.primaryBright.withAlpha(104)
                    : Colors.transparent,
              ),
            ),
            child: InkWell(
              key: ValueKey('lantern-hit-${h.title}'),
              borderRadius: BorderRadius.circular(9),
              onTap: () {
                if (selected) {
                  _open(h.primary);
                  return;
                }
                setState(() {
                  _cursor = i;
                  _via = null;
                });
                _input.requestFocus();
              },
              child: child,
            ),
          ),
        ),
      );
      if (!guide && GukbapLab.find(h.name) != null) {
        return _bowlActions().menu(h.name, button);
      }
      return button;
    }

    final list = Scrollbar(
      controller: _scroll,
      child: guide
          ? _fitnessTable(context, hitButton)
          : ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.zero,
              itemCount: _hits.length,
              itemExtent: _extent,
              itemBuilder: (context, i) {
                final h = _hits[i];
                final selected = i == _cursor;
                return hitButton(
                  i,
                  Row(
                    children: [
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 36,
                        child: GukbapLab.find(h.name) == null
                            ? h.icon(widget.app, widget.catalog, 34)
                            : _bowlActions().artwork(h.name, 34),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          h.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: spec.typography.body.copyWith(
                            color: selected ? p.primaryBright : p.text,
                            fontSize: 15,
                            height: 1.13,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        selected
                            ? Icons.subdirectory_arrow_left_rounded
                            : Icons.chevron_right,
                        color: selected
                            ? p.primaryBright
                            : p.textMuted.withAlpha(155),
                        size: 17,
                      ),
                      const SizedBox(width: 9),
                    ],
                  ),
                );
              },
            ),
    );
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 816 + (scale - 1).clamp(0.0, 1.0) * 204,
              maxHeight: 565 + (scale - 1).clamp(0.0, 1.0) * 174,
            ),
            child: _FinderHeight(
              resultCount: _hits.length,
              rowHeight: _extent,
              fishOnly: hit?.item == null && hit?.fish != null,
              child: Material(
                key: const ValueKey('lantern-search'),
                borderRadius: BorderRadius.circular(16),
                color: p.surface,
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                child: CustomPaint(
                  foregroundPainter: StudioRim(
                    spec,
                    radius: 16,
                    emphasis: true,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.alphaBlend(
                            p.primaryBright.withAlpha(21),
                            p.surface,
                          ),
                          p.surface,
                          p.surfaceInset,
                        ],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(17, 12, 17, 17),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              if (_back.isNotEmpty)
                                IconButton(
                                  onPressed: _goBack,
                                  icon: const Icon(
                                    Icons.arrow_back_rounded,
                                    semanticLabel: 'Previous result',
                                  ),
                                ),
                              Expanded(
                                child: Focus(
                                  canRequestFocus: false,
                                  onKeyEvent: (node, event) {
                                    if (event is KeyUpEvent ||
                                        _text.value.composing.isValid) {
                                      return KeyEventResult.ignored;
                                    }
                                    if (event.logicalKey ==
                                            LogicalKeyboardKey.enter ||
                                        event.logicalKey ==
                                            LogicalKeyboardKey.numpadEnter) {
                                      if (event is KeyDownEvent) _enter();
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                            LogicalKeyboardKey.arrowDown ||
                                        event.logicalKey ==
                                            LogicalKeyboardKey.arrowUp) {
                                      _step(
                                        event.logicalKey ==
                                                LogicalKeyboardKey.arrowDown
                                            ? 1
                                            : -1,
                                      );
                                      return KeyEventResult.handled;
                                    }
                                    if (event.logicalKey ==
                                            LogicalKeyboardKey.arrowLeft &&
                                        HardwareKeyboard
                                            .instance
                                            .isAltPressed &&
                                        _back.isNotEmpty) {
                                      _goBack();
                                      return KeyEventResult.handled;
                                    }
                                    return KeyEventResult.ignored;
                                  },
                                  child: OpenItemSearch(
                                    key: const ValueKey('lantern-input'),
                                    controller: _text,
                                    focusNode: _input,
                                    submit: _enter,
                                    hint: 'Find an item, recipe or fish',
                                    fontSize: 19,
                                    showFocusUnderline: false,
                                    onChanged: (q) {
                                      _back.clear();
                                      _update(q);
                                    },
                                    clearButton: _text.text.isEmpty
                                        ? null
                                        : IconButton(
                                            onPressed: () {
                                              _back.clear();
                                              _selectText('');
                                            },
                                            icon: Icon(
                                              Icons.backspace_outlined,
                                              color: p.textMuted,
                                              size: 18,
                                              semanticLabel: 'Clear search',
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () => Navigator.of(context).pop(),
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: p.textMuted,
                                  semanticLabel: 'Close search',
                                ),
                              ),
                            ],
                          ),
                          SizedBox(
                            height: 24,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Divider(
                                    color: p.trimBright.withAlpha(84),
                                  ),
                                ),
                                if (spec.isWater)
                                  SizedBox(
                                    width: 178,
                                    child: WaterOrnament(
                                      spec,
                                      'line',
                                      height: 23,
                                    ),
                                  )
                                else if (spec.family ==
                                    RetainedVisualFamily.sakuraNightGarden)
                                  const SizedBox(
                                    width: 188,
                                    height: 18,
                                    child: SakuraSectionRuleAsset(),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, box) {
                                if (hit == null) {
                                  return Center(
                                    child: Text(
                                      'No matches',
                                      style: spec.typography.section.copyWith(
                                        color: p.textMuted,
                                      ),
                                    ),
                                  );
                                }
                                final shortList =
                                    box.maxWidth >= 610 &&
                                    _hits.length <= 3 &&
                                    box.maxHeight - _extent * _hits.length >=
                                        230 * scale;
                                final detail = ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: ColoredBox(
                                    color: p.surfaceInset.withAlpha(140),
                                    child: PageStorage(
                                      bucket: _details,
                                      child: StudioEntrance(
                                        page: hit,
                                        distance: 7,
                                        child: _FindPreview(
                                          key: ObjectKey(hit),
                                          app: widget.app,
                                          hit: hit,
                                          bowlActions:
                                              GukbapLab.find(hit.name) == null
                                              ? null
                                              : _bowlActions(),
                                          catalog: widget.catalog,
                                          lookup: widget.lookup,
                                          canCompare: widget.index.comparable
                                              .contains(hit.name),
                                          index: widget.index,
                                          via: _via,
                                          onOpen: _open,
                                          onDrill: _drill,
                                          shortResults: shortList
                                              ? SizedBox(
                                                  height:
                                                      _extent * _hits.length,
                                                  child: list,
                                                )
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                                if (shortList) return detail;
                                if (box.maxWidth < (guide ? 704 : 610)) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        flex: guide ? 2 : 1,
                                        child: list,
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(flex: 2, child: detail),
                                    ],
                                  );
                                }
                                return Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(flex: guide ? 11 : 9, child: list),
                                    SizedBox(width: guide ? 12 : 3),
                                    Expanded(
                                      flex: guide ? 9 : 11,
                                      child: detail,
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep the input still as results change. Short fish cards and empty searches
/// can give space back to the workspace without moving the next click.
class _FinderHeight extends StatelessWidget {
  const _FinderHeight({
    required this.resultCount,
    required this.rowHeight,
    required this.fishOnly,
    required this.child,
  });

  final int resultCount;
  final double rowHeight;
  final bool fishOnly;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final height = switch (resultCount) {
        0 => 118 + 56 * scale,
        _ when fishOnly && box.maxWidth >= 644 =>
          104 +
              24 * (scale - 1) +
              (resultCount * rowHeight).clamp(
                110 + 86 * scale,
                double.infinity,
              ),
        _ => box.maxHeight,
      };
      return Align(
        alignment: Alignment.topCenter,
        child: AnimatedContainer(
          height: height.clamp(0, box.maxHeight),
          duration: motionAllowed(context)
              ? const Duration(milliseconds: 145)
              : Duration.zero,
          curve: Curves.easeOutCubic,
          child: child,
        ),
      );
    },
  );
}

class _FindPreview extends StatefulWidget {
  const _FindPreview({
    super.key,
    required this.app,
    required this.hit,
    required this.bowlActions,
    required this.catalog,
    required this.lookup,
    required this.canCompare,
    required this.index,
    required this.shortResults,
    required this.via,
    required this.onOpen,
    required this.onDrill,
  });
  final PlannerApplicationController app;
  final _FinderHit hit;
  final GukbapActions? bowlActions;
  final CatalogRepository catalog;
  final ResolvePlannerMapLookup lookup;
  final bool canCompare;
  final _FinderIndex index;
  final Widget? shortResults;
  final _FinderUse? via;
  final ValueChanged<_FindLink> onOpen;
  final void Function(String, [_FinderUse?]) onDrill;
  @override
  State<_FindPreview> createState() => _FindPreviewState();
}

class _FindPreviewState extends State<_FindPreview> {
  Timer? _timer;
  PlannerMapLookupAvailability? _sources;
  int _guideCount = 0;
  late final _uses = widget.hit.item == null
      ? const <_FinderUse>[]
      : widget.index.usesFor(widget.app, widget.catalog, widget.hit.item!.name);
  bool _mapError = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.hit.item case final item?) {
      _loading = true;
      _timer = Timer(
        const Duration(milliseconds: 110),
        () => _resolve(item.name),
      );
    }
  }

  Future<void> _resolve(String name) async {
    try {
      final result = await widget.lookup(name);
      _sources = result;
    } on Object {
      _mapError = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;
    try {
      final data = await gathering.Catalog.shared();
      final count = data.guidesForLoot(name).length;
      if (mounted && count > 0) setState(() => _guideCount = count);
    } on Object {
      // The guide is optional. The independent map links remain usable.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hit = widget.hit;
    final fish = hit.fish;
    final name = hit.name;
    final mode = widget.via?.mode ?? hit.mode;
    final spec = context.visualTheme;
    final p = spec.palette;
    final owner = widget.app.modes[mode];
    final route = widget.via?.route;
    final reference = hit.item?.recipe;
    final workshop =
        reference?.isManualConversion == true &&
        reference?.method?.endsWith('Workshop') == true;
    final recipe = owner == null
        ? (workshop ? reference : null)
        : owner.recipes[name]?.resolveVariant(
            route?.variantId ?? owner.selectedRecipeVariantId(name),
          );
    final need = widget.app.active.plan.value.missing
        .where((m) => m.name == name && m.missing > 0)
        .firstOrNull;
    // Workshop furniture can share its exact name with a different Pearl
    // item. Never use a name-only market match for a worker reference.
    final marketId = hit.item == null || (workshop && recipe?.marketId == null)
        ? null
        : int.tryParse(
            widget.catalog.bundledMarketId(name) ?? recipe?.marketId ?? '',
          );
    final cost = hit.item == null
        ? null
        : npcUnitPrice(
            widget.app,
            widget.catalog,
            name,
            marketId: marketId?.toString(),
          );
    final source = _sources;
    final subtitle = fish != null
        ? '${fish.grade == 'HighQuality' ? 'High Quality' : fish.grade} · ${fish.methods}'
        : workshop
        ? recipe?.sourceNote ?? recipe!.method!
        : recipe?.method ?? mode?.label ?? hit.item!.category;
    Widget itemIcon(String item, double size) => ModeItemIcon(
      controller: widget.app.active,
      name: item,
      size: size,
      catalogRepository: widget.catalog,
    );
    Widget action(
      String label,
      IconData icon,
      _FindLink link, {
      bool primary = false,
      AvailabilityArtwork? art,
      String? image,
    }) {
      final ink = primary ? p.primaryBright : p.text;
      return TextButton.icon(
        key: ValueKey('lantern-action-$label'),
        onPressed: () => widget.onOpen(link),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          minimumSize: const Size(0, 40),
          backgroundColor: primary
              ? p.primaryBright.withAlpha(29)
              : p.surfaceRaised.withAlpha(164),
          foregroundColor: ink,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(
              color: primary
                  ? p.primaryBright.withAlpha(160)
                  : p.trimBright.withAlpha(60),
            ),
          ),
        ),
        icon: image != null
            ? Image.asset(image, width: 20, height: 20)
            : art == null
            ? Icon(icon, size: 18, color: ink)
            : AvailabilityGameIcon(artwork: art, size: 18, color: ink),
        label: Text(
          label,
          style: spec.typography.button.copyWith(
            fontSize: 14,
            color: ink,
            height: 1.2,
          ),
        ),
      );
    }

    _FindLink map(PlannerMapLookupSource type) => _FindLink(
      _FindRoute.sources,
      item: name,
      map: PlannerMapLookupRequest(
        materialName: type == PlannerMapLookupSource.manualGathering
            ? source!.manualMaterialName ?? name
            : name,
        source: type,
        resourceId: source!.resourceIdFor(type),
      ),
    );
    final selection = Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (fish != null)
            action(
              'Fish Map',
              Icons.map_outlined,
              _FindLink(_FindRoute.fish, item: name, fishId: fish.id),
              primary: mode == null,
              image: _fishArt,
            ),
          if (hit.item != null) ...[
            if (mode != null)
              action(
                'Recipe Book',
                Icons.menu_book_rounded,
                _FindLink(_FindRoute.recipe, item: name, mode: mode),
                primary: true,
              ),
            action(
              'Inventory',
              Icons.inventory_2,
              _FindLink(_FindRoute.inventory, item: name),
              primary: mode == null && fish == null,
              art: AvailabilityArtwork.inventory,
            ),
            if (marketId != null)
              action(
                'Market',
                Icons.storefront,
                _FindLink(_FindRoute.market, market: 'browse', item: name),
                art: AvailabilityArtwork.stock,
              ),
            if (marketId != null && widget.canCompare)
              action(
                'Craft or sell',
                Icons.compare_arrows,
                _FindLink(_FindRoute.market, market: 'craft', item: name),
              ),
          ],
        ],
      ),
    );
    final inputs = [
      if (recipe != null)
        for (final ingredient in recipe.ingredients)
          (
            ingredient,
            route?.matches
                .where((match) => match.ingredientName == ingredient.name)
                .firstOrNull,
          ),
    ];
    final shortResults = widget.shortResults;
    final split = shortResults != null && _uses.isNotEmpty;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (widget.bowlActions case final bowls?)
              bowls.menu(
                hit.name,
                bowls.artwork(hit.name, 55, hero: true),
                key: ValueKey('gukbap-hero:${hit.name}'),
              )
            else
              hit.icon(widget.app, widget.catalog, 55),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (subtitle.isNotEmpty && subtitle != hit.title)
                    ProcessingMethodLabel(
                      subtitle,
                      style: spec.typography.label.copyWith(
                        color: p.primaryBright,
                        fontSize: 13,
                      ),
                    ),
                  Text(
                    hit.title,
                    style: spec.typography.section.copyWith(
                      fontSize: 21,
                      color: p.text,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () =>
                  widget.onOpen(_FindLink(_FindRoute.copy, item: name)),
              icon: Icon(
                Icons.copy_rounded,
                size: 17,
                color: p.textMuted,
                semanticLabel: 'Copy name',
              ),
            ),
          ],
        ),
        if (hit.item != null || fish?.price != null) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (fish?.price case final price?)
                SharedSilverAmount(
                  value: price,
                  prefix: 'Base price ',
                  style: spec.typography.body.copyWith(
                    color: p.text,
                    fontSize: 14,
                  ),
                ),
              if (hit.item case final item?)
                InventoryCountBadge(
                  key: const ValueKey('lantern-owned'),
                  owned: item.owned,
                  showLabel: true,
                  density: MarketBadgeDensity.comfortable,
                ),
              if (cost != null)
                _FinderStat(
                  AvailabilityArtwork.npc,
                  'NPC',
                  formatGroupedEditableQuantity(cost),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (need != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextButton.icon(
              onPressed: () =>
                  widget.onOpen(_FindLink(_FindRoute.planner, item: name)),
              icon: Icon(
                Icons.format_list_bulleted_rounded,
                size: 18,
                color: p.warning,
              ),
              label: Text(
                '${widget.app.active.state.value.target}  ·  Missing ${formatGroupedEditableQuantity(need.missing)}',
                style: spec.typography.button.copyWith(color: p.warning),
              ),
            ),
          ),
        selection,
        if (inputs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (ingredient, match) in inputs)
                Material(
                  color: match == null
                      ? Colors.transparent
                      : p.primaryBright.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: ValueKey(
                      'lantern-ingredient-${match?.sourceName ?? ingredient.name}',
                    ),
                    onTap: () =>
                        widget.onDrill(match?.sourceName ?? ingredient.name),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          itemIcon(match?.sourceName ?? ingredient.name, 28),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${itemDisplayName(match?.sourceName ?? ingredient.name)} ×${formatQuantity(match?.sourceQuantity ?? ingredient.quantity)}',
                              style: spec.typography.body.copyWith(
                                fontSize: 14,
                                color: p.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (_mapError ||
            _loading ||
            source?.hasAnySource == true ||
            _guideCount > 0) ...[
          Divider(height: 25, color: p.trim.withAlpha(120)),
          if (_loading)
            Text(
              'Checking map…',
              style: spec.typography.meta.copyWith(color: p.textMuted),
            )
          else if (_mapError)
            Text(
              'Map unavailable',
              style: spec.typography.meta.copyWith(color: p.textMuted),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (source != null && source.hasWorkerNodes)
                action(
                  '${source.workerNodeCount} worker node${source.workerNodeCount == 1 ? '' : 's'}',
                  Icons.hub_outlined,
                  map(PlannerMapLookupSource.workerNodes),
                ),
              if (source != null && source.hasManualGathering)
                action(
                  source.manualMaterialName == null
                      ? 'Gather'
                      : 'Gather ${source.manualMaterialName}',
                  Icons.grass_rounded,
                  map(PlannerMapLookupSource.manualGathering),
                ),
              if (source != null && source.hasNpcVendors)
                action(
                  'Find vendor',
                  Icons.place_outlined,
                  map(PlannerMapLookupSource.npcVendors),
                ),
              if (_guideCount > 0)
                action(
                  'Gathering guide',
                  Icons.eco_outlined,
                  _FindLink(_FindRoute.gather, item: name),
                ),
            ],
          ),
        ],
        if (_uses.isEmpty && fish == null && recipe == null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'No recipes found for this item',
              style: spec.typography.meta.copyWith(color: p.textMuted),
            ),
          ),
      ],
    );
    final usedHeading = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text(
          'Used in',
          style: spec.typography.body.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: p.text,
          ),
        ),
        Text(
          '${_uses.length}',
          key: const ValueKey('lantern-use-count'),
          style: spec.typography.label.copyWith(
            color: p.primaryBright,
            fontSize: 14,
          ),
        ),
      ],
    );
    // Only build artwork and controls as the user approaches them, even on
    // common materials with hundreds of recipes. Back restores the same row.
    final scroller = CustomScrollView(
      primary: false,
      key: PageStorageKey(('lantern-detail', hit.name, split)),
      slivers: [
        if (!split)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 12),
            sliver: SliverToBoxAdapter(child: details),
          ),
        if (!split && _uses.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(15, 4, 15, 6),
            sliver: SliverToBoxAdapter(child: usedHeading),
          ),
        if (_uses.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(11, 0, 11, 14),
            sliver: SliverList.builder(
              itemCount: _uses.length,
              itemBuilder: (context, index) {
                final use = _uses[index];
                final kind = use.route?.matches.firstOrNull?.kind;
                final alternative =
                    kind != null &&
                    kind != RecipeBookUseKind.requiredIngredient;
                final batch = use.route?.batchMultiplier ?? 1;
                return Material(
                  color: index.isEven
                      ? p.surfaceRaised.withAlpha(90)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: ValueKey('lantern-product-${use.name}'),
                    onTap: () => widget.onDrill(use.name, use),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          itemIcon(use.name, 36),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  itemDisplayName(use.name),
                                  style: spec.typography.body.copyWith(
                                    fontSize: 15,
                                    color: p.text,
                                    fontWeight: FontWeight.w700,
                                    height: 1.18,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ProcessingMethodLabel(
                                      batch > 1
                                          ? '${use.method} · $batch×'
                                          : use.method,
                                      style: spec.typography.meta.copyWith(
                                        color: p.textMuted,
                                        fontSize: 13,
                                      ),
                                    ),
                                    if (alternative)
                                      Text(
                                        kind.label,
                                        style: spec.typography.meta.copyWith(
                                          color: p.primaryBright,
                                          fontSize: 13,
                                        ),
                                      ),
                                    if (use.quantity case final quantity?)
                                      NeedCountBadge(need: quantity),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: p.primaryBright,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
    if (shortResults == null) return scroller;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 9,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              shortResults,
              if (split)
                Expanded(
                  child: SingleChildScrollView(
                    key: PageStorageKey(('lantern-info', hit.name)),
                    primary: false,
                    padding: const EdgeInsets.all(14),
                    child: details,
                  ),
                ),
            ],
          ),
        ),
        VerticalDivider(color: p.trim.withAlpha(100), width: 1),
        Expanded(
          flex: 11,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (split)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                  child: usedHeading,
                ),
              Expanded(child: scroller),
            ],
          ),
        ),
      ],
    );
  }
}

class _FinderStat extends StatelessWidget {
  const _FinderStat(this.art, this.label, this.value);
  final AvailabilityArtwork art;
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final p = context.visualTheme.palette;
    final ink = p.text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AvailabilityGameIcon(artwork: art, color: ink, size: 17),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              text: '$label  ',
              style: TextStyle(color: p.textMuted, fontSize: 14),
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(fontWeight: FontWeight.w800, color: ink),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
