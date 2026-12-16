import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show compute, listEquals, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../app/state/planner_application_controller.dart';
import '../../data/catalog/catalog_repository.dart';
import '../../data/catalog/resource_map_vendor_prices.dart';
import '../../data/market/daily_market_snapshot.dart';
import '../../data/market/market_activity_archive.dart';
import '../../data/market/shared_market_repository.dart';
import '../../data/opportunities/market_eligibility.dart';
import '../../domain/catalog/temporarily_archived_items.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/market/market_calculations.dart';
import '../../domain/market/market_craft_route.dart';
import '../../domain/market/market_inventory_picks.dart';
import '../../domain/market/market_pick_search.dart';
import '../../domain/market/recipe_craft_comparison.dart';
import '../../domain/models/catalog_models.dart';
import '../../domain/models/craft_mode.dart';
import '../../domain/planner/ingredient_quality.dart';
import '../../domain/planner/planner_models.dart' show PlannerRules;
import '../../domain/state/planner_state.dart' show MarketLoadingSpirit;
import '../../visual/components/app_tooltip.dart';
import '../../visual/visual.dart';
import '../../visual/water/water_motion.dart';
import '../appearance/appearance_scene_backdrop.dart';
import '../opportunities/opportunities_visuals.dart';
import '../opportunities/opportunity_silver_amount.dart';
import '../planner/planner_contracts.dart';
import '../planner/planner_light_controls.dart';
import '../planner/planner_map_quick_lookup.dart';
import '../planner/planner_shared.dart' show ItemAcquisitionPopover;
import '../recipe_book/reviewed_gathering_wording.dart';
import '../shared/availability_game_icon.dart';
import '../shared/inventory_count_badge.dart';
import '../shared/market_count_badges.dart';
import '../shared/market_refresh_menu.dart';
import '../shared/market_region_selector.dart';
import '../shared/missing_count_badge.dart';
import '../shared/npc_source_marker.dart';
import '../shared/open_item_search.dart';
import '../shared/silver_amount_content.dart';
import 'market_history.dart';
import 'market_spirit_scene.dart';

export '../shared/open_item_search.dart';

part 'market_chart_stack.dart';
part 'market_feed.dart';
part 'market_layout.dart';
part 'market_picks.dart';
part 'market_recipe_detail.dart';
part 'market_treasure.dart';
part 'market_treasure_calculator.dart';
part 'market_treasure_tiles.dart';

enum _MarketSection { browse, craft, picks, treasure }

const categories = [
  'All items',
  'Gathering',
  'Hunting',
  'Food',
  'Elixirs & draughts',
];
const categoryIcons = [
  'assets/market-category/all-items.png',
  'assets/market-category/gathering.png',
  'assets/market-category/hunting.png',
  'assets/market-category/cooking.png',
  'assets/market-category/alchemy.png',
];
const methods = [
  'All',
  'Mining',
  'Lumbering',
  'Butchering',
  'Fluid collecting',
  'Hoe gathering',
  'Tanning',
];
const sortNames = {
  'growth': 'Sales growing',
  'sales': 'Most sold',
  'cover': 'Low stock, active sales',
  'orders': 'Most preorders',
  'priceUp': 'Price rises first',
  'priceDown': 'Price falls first',
  'volatility': 'Biggest price swings',
};
String compact(num? n) => n == null ? '—' : formatCompactOpportunitySilver(n);

class MarketWorkspace extends StatefulWidget {
  const MarketWorkspace({
    super.key,
    required this.app,
    required this.catalog,
    required this.market,
    required this.active,
    this.preparePicks = false,
    this.activityArchive,
    this.dailyFeed,
    this.itemActions,
  });
  final PlannerApplicationController app;
  final CatalogRepository catalog;
  final SharedMarketRepository market;
  final bool active;
  final bool preparePicks;

  final MarketActivityArchive? activityArchive;
  final DailyMarketFeed? dailyFeed;
  final PlannerExternalActions? itemActions;
  @override
  State<MarketWorkspace> createState() => _MarketWorkspaceState();
}

class _MarketWorkspaceState extends State<MarketWorkspace> {
  String category = 'All items',
      method = 'All',
      supply = 'any',
      sort = 'profit';
  _MarketSection section = _MarketSection.browse;
  bool get craftOrSell => section == _MarketSection.craft;
  bool suggested = true;
  bool _picksVisited = false;

  bool useInventory = false;
  String browseQuery = '';
  final browseSearchController = TextEditingController(),
      browseFocus = FocusNode();
  Timer? _searchDelay, _marketExpiry;
  final selectedGraphs = <String>{'price'};
  Set<String> get graphModes =>
      treasure.calculating ? treasure.calculatorGraphs : selectedGraphs;
  int get graphDays => section == _MarketSection.treasure
      ? treasure.historyDays ?? (treasure.calculating ? 30 : 7)
      : period;

  void _setTreasureHistoryDays(int? days) {
    if (days == null || days == graphDays) return;
    treasure.historyDays = days;
    views.clear();
    _refreshView(full: false);
  }

  final detailKey = GlobalKey();
  String? selected;
  MarketCraftRoute? _detailRoute;
  bool fromScratch = true, recipeOpen = true;
  final expandedBranches = <String>{};
  MarketCraftRoute detailRoute(String name) {
    if (_detailRoute?.root != name) {
      _detailRoute = MarketCraftRoute(name, (n) => recipes[n]?.materials);
    }
    return _detailRoute!;
  }

  void _updateDetail(VoidCallback update) {
    setState(update);
    _schedule();
  }

  void _filterTreasure(String value) {
    setState(() {
      treasure.query = value.trim().toLowerCase();
      if (treasure.open?.toLowerCase().contains(treasure.query) == false) {
        treasure.open = treasure.historyItem = null;
        treasure.showHistory = false;
        _resetChartRequest();
        _windowBooks?.cancel();
        _bookSignature = '';
      }
    });
  }

  Iterable<String> visibleRecipeItems(
    MarketCraftRoute plan,
    String name,
    String path,
    Set<String> parents,
  ) sync* {
    for (final child in plan.materials[name]?.keys ?? const <String>[]) {
      yield child;
      final next = '$path/$child';
      if (expandedBranches.contains(next) && !parents.contains(child)) {
        yield* visibleRecipeItems(plan, child, next, {...parents, child});
      }
    }
  }

  int period = 30;
  final feedController = ScrollController(keepScrollOffset: false);
  final treasure = _TreasureState();
  bool _moving = false, _pendingRefresh = false;
  MarketCancellationController? _windowBooks;
  final _changedIds = <String>{};
  bool _fullRefreshPending = false;
  String _bookSignature = '';

  void _top() {
    if (feedController.hasClients) feedController.jumpTo(0);
  }

  void _scrollMotion(bool value) {
    _moving = value;
    if (!value && _pendingRefresh) _refreshView(full: _fullRefreshPending);
  }

  final _sharedFiles = <String, DailyMarketSnapshot>{};
  ({String region, _MarketSection section})? _sharedScope;
  bool get _sharedPrices => _sharedScope == (region: region, section: section);
  Duration get _displayAge =>
      _sharedPrices ? dailySnapshotAge : sharedMarketFreshness;

  void _readBooks(Iterable<String> names) {
    if (_sharedPrices) return;
    final keys = names.map(keyFor).whereType<SharedMarketKey>().toSet();
    final signature = '${section.name}|${keys.join(",")}';
    if (_bookSignature == signature) return;
    _bookSignature = signature;
    _windowBooks?.cancel();
    final missing = keys
        .where(
          (k) =>
              widget.market
                  .cachedItem(k)
                  ?.bookIsFresh(today, sharedMarketFreshness) !=
              true,
        )
        .toSet();
    if (missing.isEmpty) return;
    final request = _windowBooks = MarketCancellationController();
    unawaited(() async {
      try {
        await widget.market.fetch(
          bookKeys: missing,
          cancellationToken: request.token,
        );
      } on MarketFetchCancelledException {
        return;
      } catch (_) {
        // Missing readings retain the shared unknown badge.
      }
    }());
  }

  String inputName = '', route = '';
  final searchController = TextEditingController(), focus = FocusNode();
  late final MarketHistory history;
  late final dailyFeed =
      widget.dailyFeed ??
      DailyMarketFeed(
        cacheDirectory: switch (widget.market.cacheStore?.path) {
          final path? => Directory(
            '${File(path).parent.path}/market-snapshots',
          ),
          null => null,
        },
      );
  late final activityArchive =
      widget.activityArchive ?? MarketActivityArchive();
  final artCache = <String, Uint8List?>{};
  final ids = <String, String>{};
  final recipes =
      <
        String,
        ({
          Recipe recipe,
          ModeFeatureController owner,
          Map<String, double> materials,
        })
      >{};
  final consumers = <String, List<String>>{};
  final _dependentRecipes = <String, List<String>>{};
  final routeOutputs = <String, double>{};
  final labels = <String, List<String>>{};
  final gatheredMethods = <String, Set<String>>{};
  final huntedNames = <String>{};
  bool _browseSourcesLoaded = false;
  final _suggestionReasons = <String, String>{};
  final _profits = <String, double?>{};
  final _yields = <String, double>{};
  final views = <String, Map<String, dynamic>>{};
  List<String> names = [];
  Map<String, Map<String, dynamic>> rows = {};
  List<Map<String, dynamic>>? _visible;
  String _signature = '', status = '';
  MarketCancellationController? _request;
  final _chartRequests = <String, MarketCancellationController>{};
  final _chartSignatures = <String, String>{};
  bool _retryChart = false;
  Listenable? _signals;
  Timer? _invalidate, _saveTimer;
  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      if (_moving) {
        _saveSoon();
      } else {
        unawaited(history.save());
      }
    });
  }

  final _indexSources = <Object?>[];
  StreamSubscription<SharedMarketReceipt>? _receipts;
  bool _ready = false;
  ThemeSpec get spec => context.visualTheme;
  Color get salesInk => graphInk('sales', spec);
  Color get stockInk => graphInk('stock', spec);
  String get region =>
      widget.app.active.state.value.market.region.toLowerCase();
  double ownedFor(String name) =>
      widget.app.active.state.value.inventory[name] ?? 0;
  static const _exampleQuantity = 100;
  bool get usesExample => ownedFor(inputName) <= 0;
  List<String> get routeNames => routeOutputs.keys.toList(growable: false);

  @override
  void initState() {
    super.initState();
    focus.addListener(_restoreSearch);
    final path = widget.market.cacheStore?.path;
    history = MarketHistory(
      path == null
          ? null
          : File('${File(path).parent.path}/market-daily-history.json'),
    );
    _signals = Listenable.merge([
      for (final mode in widget.app.modes.values) mode.state,
      widget.app.activeMode,
      widget.app.marketTax,
    ])..addListener(_stateChanged);
    _receipts = widget.market.receipts.listen((receipt) {
      if (!_ready ||
          receipt.key.region != region ||
          (!widget.active && !widget.preparePicks && !_picksVisited)) {
        return;
      }
      history.observe(receipt.key, receipt.item);
      if (!widget.active || section == _MarketSection.picks) return;
      _changedIds.add(receipt.key.itemId);
      _invalidate ??= Timer(const Duration(milliseconds: 180), () {
        _invalidate = null;
        if (mounted && widget.active) {
          _refreshView(full: false);
          if (_request == null && section != _MarketSection.picks) {
            _saveSoon();
          }
        }
      });
    });
    unawaited(_open());
  }

  Future<void> _open() async {
    final (_, _, categories) = await (
      widget.market.ready,
      history.load(),
      rootBundle.loadString('assets/market-category/categories.json'),
    ).wait;
    final raw = jsonDecode(categories) as Map;
    if (!mounted) return;
    for (final e in raw.entries) {
      labels[e.key as String] = List<String>.from(e.value as List);
    }
    _ready = true;
    _stateChanged();
  }

  @override
  void didUpdateWidget(MarketWorkspace old) {
    super.didUpdateWidget(old);
    if (widget.preparePicks && !old.preparePicks && !widget.active && _ready) {
      _stateChanged();
    }
    if (old.active != widget.active) {
      if (!widget.active) {
        _moving = false;
        _bookSignature = '';
        _windowBooks?.cancel();
        _searchDelay?.cancel();
        browseFocus.unfocus();
      }
      if (widget.active && section == _MarketSection.browse) {
        browseQuery = browseSearchController.text.trim().toLowerCase();
      }
      if (widget.active && craftOrSell) _clearItem();
      _resetChartRequest();
      _request?.cancel();
      _request = null;
      _signature = '';
      if (widget.active && _ready) _stateChanged();
    }
  }

  void _clearItem() {
    inputName = '';
    route = '';
    routeOutputs.clear();
    searchController.clear();
    status = '';
  }

  void _restoreSearch() {
    if (!focus.hasFocus && searchController.text != inputName) {
      searchController.text = inputName;
    }
  }

  @override
  void dispose() {
    if (widget.dailyFeed == null) dailyFeed.close();
    _marketExpiry?.cancel();
    _signals?.removeListener(_stateChanged);
    _receipts?.cancel();
    _resetChartRequest();
    _request?.cancel();
    _invalidate?.cancel();
    _windowBooks?.cancel();
    feedController.dispose();
    _saveTimer?.cancel();
    unawaited(history.save());
    _searchDelay?.cancel();
    browseSearchController.dispose();
    browseFocus.dispose();
    treasure.search.dispose();
    treasure.focus.dispose();
    treasure.calculatorRevision.dispose();
    searchController.dispose();
    focus.dispose();
    super.dispose();
  }

  String? _displayRegion;

  void _stateChanged() {
    if (!mounted ||
        !_ready ||
        (!widget.active && !widget.preparePicks && !_picksVisited)) {
      return;
    }
    if (_displayRegion != region) {
      _displayRegion = region;
      _moving = false;
      _windowBooks?.cancel();
      _bookSignature = '';
      _resetChartRequest();
      _changedIds.clear();
      status = '';
    }
    final sources = [
      for (final m in widget.app.modes.values) ...[
        m.recipes,
        m.state.value.recipeVariantChoices,
      ],
    ];
    if (_indexSources.length != sources.length ||
        List.generate(
          sources.length,
          (i) => !identical(sources[i], _indexSources[i]),
        ).contains(true)) {
      _indexSources
        ..clear()
        ..addAll(sources);
      _index();
    }
    // Planner UI changes also notify these listeners. Only a change to the
    // inputs used for picks should start another demand scan.
    _yields.clear();
    if (!widget.active) {
      setState(() {});
      return;
    }
    if (section == _MarketSection.browse && !_browseSourcesLoaded) {
      unawaited(_loadBrowseSources());
    }
    _routes();
    _refreshView();
    _schedule();
  }

  Future<void> _loadBrowseSources() async {
    if (_browseSourcesLoaded) return;
    _browseSourcesLoaded = true;
    final data =
        jsonDecode(
              await rootBundle.loadString(
                'packages/bdo_gathering_companion/assets/data/spots.json',
              ),
            )
            as Map;
    if (!mounted) return;
    final tools = {
      for (final m in (data['methods'] as List).whereType<Map>()) m['id']: m,
    };
    for (final spot in (data['spots'] as List).whereType<Map>()) {
      for (final item in (spot['materials'] as List).whereType<Map>()) {
        final name = item['name'] as String;
        for (final id in (item['methodIds'] ?? spot['methodIds']) as List) {
          final tool = tools[id];
          if (tool?['activity'] == 'gathering') {
            (gatheredMethods[name] ??= {}).add(tool!['label'] as String);
          } else if (tool?['activity'] == 'hunting' ||
              tool?['activity'] == 'sniper') {
            huntedNames.add(name);
          }
        }
      }
    }
    _index();
    _routes();
    _refreshView();
    _schedule();
  }

  void _index() {
    _detailRoute = null;
    ids.clear();
    recipes.clear();
    consumers.clear();
    _dependentRecipes.clear();
    rows = {};
    final acquisition =
        widget.app.catalog.supportingData['acquisitionInfo'] as Map? ?? {};
    final catalogNames = <String>{
      ...labels.keys,
      ...gatheredMethods.keys,
      ...huntedNames,
    };
    for (final mode in widget.app.modes.values) {
      for (final entry in mode.recipes.entries) {
        catalogNames.add(entry.key);
        final r = entry.value.resolveVariant(
          mode.selectedRecipeVariantId(entry.key),
        );
        if (!r.isCraftable) continue;
        catalogNames.addAll(r.ingredients.map((i) => i.name));
        recipes.putIfAbsent(entry.key, () {
          final materials = <String, double>{};
          for (final ingredient in r.ingredients) {
            materials[ingredient.name] =
                (materials[ingredient.name] ?? 0) +
                ingredient.unitsPerCraft(ingredient.name);
          }
          return (recipe: r, owner: mode, materials: materials);
        });
      }
    }
    catalogNames.addAll(
      (widget.app.catalog.supportingData['marketIds'] as Map? ?? {}).keys
          .whereType<String>(),
    );
    for (final name in catalogNames) {
      final id =
          widget.catalog.bundledMarketId(name) ??
          recipes[name]?.recipe.marketId;
      if (id == null || int.tryParse(id) == null) continue;
      ids[name] = id;
      final entry = recipes[name];
      final tags = labels[name];
      final routes = (acquisition[name] as Map?)?['routes'] as List? ?? [];
      final kinds = <String>{};
      String? toolMethod;
      for (final route in routes.whereType<Map>()) {
        final kind = route['kind'];
        if (kind is! String) continue;
        final wording = reviewedGatheringWording[name]?[route['summary']];
        // Some original hunting descriptions refer to gathering from an
        // ordinary defeated animal. Use the same reviewed source as item info.
        if (kind == 'hunting' &&
            wording != null &&
            wording.startsWith('Defeat ')) {
          toolMethod = wording.contains('(Fluid Collector)')
              ? 'Fluid collecting'
              : wording.contains('(Tanning Knife)')
              ? 'Tanning'
              : wording.contains('(Butcher Knife)')
              ? 'Butchering'
              : null;
          if (toolMethod != null) {
            kinds.add('gathering');
            continue;
          }
        }
        kinds.add(kind);
      }
      // The rare Parched Poison Net Desert Scorpion is also a hunting source.
      if (name == 'Scorpion Meat') kinds.add('hunting');
      final cat =
          tags?.first ??
          (entry?.owner.mode == CraftMode.cooking
              ? 'Food'
              : entry?.owner.mode == CraftMode.alchemy
              ? 'Elixirs & draughts'
              : (kinds.contains('manual_gathering') ||
                    kinds.contains('gathering') ||
                    kinds.contains('mine_or_node'))
              ? 'Gathering'
              : kinds.contains('hunting')
              ? 'Hunting'
              : 'Other');
      rows[name] = {
        'id': id,
        'name': name,
        'category': cat,
        'method': tags?.elementAtOrNull(1) ?? toolMethod ?? '',
        'alsoIn': [
          ...?tags?.skip(2),
          if (gatheredMethods.containsKey(name)) 'Gathering',
          if (huntedNames.contains(name)) 'Hunting',
          if (kinds.contains('hunting')) 'Hunting',
          if ((kinds.contains('manual_gathering') ||
              kinds.contains('gathering') ||
              kinds.contains('mine_or_node')))
            'Gathering',
        ],
      };
    }
    for (final e in recipes.entries) {
      for (final name in e.value.materials.keys) {
        (_dependentRecipes[name] ??= []).add(e.key);
      }
      final ingredients = e.value.recipe.ingredients;
      if (ingredients.length == 1 && ingredients.single.quantity > 0) {
        (consumers[ingredients.single.name] ??= []).add(e.key);
      }
    }
    names = ids.keys.toList()..sort();
  }

  void _routes() {
    routeOutputs.clear();
    if (inputName.isEmpty) return;
    routeOutputs[inputName] = usesExample
        ? _exampleQuantity.toDouble()
        : ownedFor(inputName);
    final queue = [inputName];
    for (var idx = 0; idx < queue.length; idx++) {
      final material = queue[idx];
      for (final name in consumers[material] ?? const <String>[]) {
        if (routeOutputs.containsKey(name)) continue;
        final r = recipes[name]!.recipe;
        final count = (routeOutputs[material]! / r.ingredients.single.quantity)
            .floor();
        routeOutputs[name] = count * _yieldFor(name);
        queue.add(name);
      }
    }
    routeOutputs.removeWhere(
      (name, _) => name != inputName && !ids.containsKey(name),
    );
    if (!routeOutputs.containsKey(route)) {
      route = routeNames.elementAtOrNull(1) ?? inputName;
    }
  }

  double _yieldFor(String name) =>
      _yields.putIfAbsent(name, () => _calculateYield(name));
  double _calculateYield(String name) {
    final def = recipes[name]!;
    return widget.app.assembly.engine.outputPerCraft(
      recipe: def.recipe,
      state: widget.app.assembly.plannerState(def.owner.state.value),
    );
  }

  double outputFor(String name) => routeOutputs[name] ?? 0;
  String methodFor(String name) =>
      recipes[name]?.recipe.method ?? recipes[name]?.owner.mode.label ?? 'Sell';
  Map<String, dynamic>? recipeFor(String name) {
    final rec = recipes[name]?.recipe;
    if (rec == null) return null;
    return {
      'method': methodFor(name),
      'ingredients': [
        for (final i in rec.ingredients)
          {'name': i.name, 'quantity': formatQuantity(i.quantity)},
      ],
    };
  }

  double? vendorPrice(String name) {
    final price =
        widget.catalog.npcPurchasePrices[name.trim().toLowerCase()] ??
        widget.app.plannerRules.vendorInfo[name]?.price;
    return price != null && price > 0
        ? price.toDouble()
        : resourceMapVendorPrices[ids[name]];
  }

  double? ingredientPrice(String name) {
    final vendor = vendorPrice(name);
    final market = priceFor(name);
    if (vendor == null) return market;
    return market != null && (stockFor(name) ?? 0) > 0
        ? math.min(vendor, market)
        : vendor;
  }

  Widget itemLabel(String name, Widget child) =>
      itemNameWithVendor(widget.app.active, name, child);

  bool hasMarketSource(String name) {
    final id = ids[name] ?? treasure.catalog?.ids[name];
    return id != null &&
        isOpportunityMarketRequestEligible(id) &&
        !widget.app.modes.values.any(
          (mode) => mode.state.value.market.isItemUnlisted(name),
        );
  }

  bool isNpc(String name) => vendorPrice(name) != null;
  SharedMarketKey? keyFor(String name) {
    final id = ids[name] ?? treasure.catalog?.ids[name];
    return id == null ? null : SharedMarketKey(region: region, itemId: id);
  }

  OpportunityMarketItem? quote(String name) {
    final key = keyFor(name);
    if (key == null) return null;
    if (_sharedPrices) return _sharedFiles[region]?.items[key.itemId];
    final live = widget.market.cachedItem(key);
    final supplement = treasure.bookFile;
    if (section == _MarketSection.treasure &&
        supplement?.region == key.region &&
        live?.unlisted != true &&
        live?.bookIsFresh(today, sharedMarketFreshness) != true) {
      final item = supplement!.file.items[key.itemId];
      if (item != null && item.bookIsFresh(today, sharedMarketFreshness)) {
        return live?.mergeFrom(item) ?? item;
      }
    }
    return live;
  }

  double? priceFor(String name) =>
      recipeMarketUnitPrice(quote(name), today, _displayAge);
  int? stockFor(String name) => quote(name)?.stockFor(today, _displayAge);
  double? saleFor(String name) {
    final price = priceFor(name);
    return price == null
        ? null
        : marketNetProceeds(
            outputFor(name) * price,
            widget.app.marketTax.value,
          );
  }

  String saleText(String name) =>
      saleFor(name) == null ? '—' : formatQuantity(saleFor(name)!);
  String? get bestRoute {
    String? best;
    double high = 0;
    for (final name in routeOutputs.keys) {
      final sale = saleFor(name);
      if (sale == null) return null;
      if (sale > high) {
        high = sale;
        best = name;
      }
    }
    return best;
  }

  double quantityToBuy(String name, double required) => useInventory
      ? math.max(0, required - math.max(0, ownedFor(name)))
      : required;

  void setUseInventory(bool value) {
    final openItem = detailKey.currentContext == null ? null : selected;
    setState(() {
      useInventory = value;
      _profits.clear();
      _visible = null;
      final index = openItem == null
          ? -1
          : filtered.indexWhere((row) => row['id'] == openItem);
      selected = index < 0 ? null : openItem;
      if (index < 0) _top();
    });
    _schedule();
  }

  double? profit(Map<String, dynamic> row) =>
      _profits.putIfAbsent(row["name"] as String, () => _calculateProfit(row));
  double? _calculateProfit(Map<String, dynamic> row) {
    final name = row['name'] as String,
        materials = recipes[name]?.materials,
        price = priceFor(name);
    if (materials == null || price == null) return null;
    double cost = 0;
    for (final ingredient in materials.entries) {
      final buy = quantityToBuy(ingredient.key, ingredient.value);
      if (buy == 0) continue;
      final unitPrice = ingredientPrice(ingredient.key);
      if (unitPrice == null) return null;
      cost += buy * unitPrice;
    }
    final yieldCount = _yieldFor(name);
    return yieldCount <= 0
        ? null
        : marketNetProceeds(price, widget.app.marketTax.value) -
              cost / yieldCount;
  }

  void _refreshView({bool full = true}) {
    if (_moving && widget.active) {
      _pendingRefresh = true;
      _fullRefreshPending |= full;
      return;
    }
    _pendingRefresh = false;
    final reset = full || _fullRefreshPending;
    _fullRefreshPending = false;
    if (reset || _changedIds.isNotEmpty) {
      treasure.sorted = null;
      if (reset) {
        _profits.clear();
        views.clear();
      } else {
        // A quote changes the item's chart and the margins of recipes that consume it.
        for (final e in ids.entries) {
          if (!_changedIds.contains(e.value)) continue;
          views.remove(e.key);
          _profits.remove(e.key);
          for (final product in _dependentRecipes[e.key] ?? const <String>[]) {
            _profits.remove(product);
          }
        }
        final extra = treasure.calculatorItem ?? treasure.historyItem;
        if (extra != null && _changedIds.contains(keyFor(extra)?.itemId)) {
          views.remove(extra);
        }
      }
      _changedIds.clear();
      _visible = null;
    }
    setState(() {});
    if (treasure.calculating) treasure.calculatorRevision.value++;
  }

  void change(VoidCallback action) {
    final previous = section;
    setState(action);
    if (previous != section) {
      if (section == _MarketSection.picks) _picksVisited = true;
      _moving = false;
      _pendingRefresh = false;
      _request?.cancel();
      _request = null;
      _signature = '';
      _windowBooks?.cancel();
      _bookSignature = '';
      _resetChartRequest();
      if (section == _MarketSection.treasure) {
        treasure.sorted = null;
        treasure.search.clear();
        treasure.query = '';
        unawaited(_openTreasure());
      }
    }
    _profits.clear();
    views.clear();
    _visible = null;
    if (_ready) {
      if (section == _MarketSection.browse) unawaited(_loadBrowseSources());
      _schedule();
    }
  }

  void _resetChartRequest() {
    for (final request in _chartRequests.values) {
      request.cancel();
    }
    _chartRequests.clear();
    _chartSignatures.clear();
  }

  void _showChartHistory(Iterable<Map<String, dynamic>> visible) {
    if (!_ready ||
        !widget.active ||
        (section != _MarketSection.browse &&
            section != _MarketSection.treasure)) {
      _resetChartRequest();
      return;
    }
    final keys = visible
        .map((row) => keyFor(row['name'] as String))
        .whereType<SharedMarketKey>()
        .toSet();
    final date = today;
    final signature =
        '${MarketHistory.day(date)}|$graphDays|${graphModes.join(",")}|${(keys.map((k) => k.toString()).toList()..sort()).join(",")}';
    for (final source in ['price', 'activity']) {
      final needed = source == 'price'
          ? graphModes.contains('price')
          : graphModes.contains('sales') || graphModes.contains('stock');
      if (!needed) {
        _chartRequests.remove(source)?.cancel();
        _chartSignatures.remove(source);
        continue;
      }
      if (_chartSignatures[source] == signature) continue;
      _chartRequests.remove(source)?.cancel();
      _chartSignatures[source] = signature;
      final missing = keys
          .where(
            (key) => source == 'price'
                ? !history.hasDailyPrices(key, date) ||
                      (graphModes.length == 1 &&
                          !history.archivePricesChecked(key, date) &&
                          history.needsPriceBackfill(key, graphDays, date))
                : !history.hasActivityArchive(key, date) ||
                      (graphModes.contains('price') &&
                          !history.archivePricesChecked(key, date)),
          )
          .toSet();
      if (missing.isNotEmpty) {
        _fetchChartHistory(source, missing, date, _retryChart);
      }
    }
    _retryChart = false;
  }

  void _fetchChartHistory(
    String source,
    Set<SharedMarketKey> keys,
    DateTime date,
    bool retry,
  ) {
    final request = _chartRequests[source] = MarketCancellationController();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || request.isCancelled) return;
      try {
        if (source == 'activity') {
          final received = await activityArchive.fetch(keys, request.token);
          if (!mounted || request.isCancelled) return;
          for (final entry in received.entries) {
            history.importActivity(entry.key, entry.value, date);
            _changedIds.add(entry.key.itemId);
          }
          if (received.isNotEmpty) _saveSoon();
          return;
        }
        final batch = await widget.market.fetch(
          historyKeys: keys.where((k) => !history.hasDailyPrices(k, date)),
          forceRefresh: retry,
          userInitiated: retry,
          cancellationToken: request.token,
        );
        if (!mounted || request.isCancelled) return;
        for (final entry in batch.histories.entries) {
          history.importDailyPrices(entry.key, entry.value);
          _changedIds.add(entry.key.itemId);
        }
        if (batch.histories.isNotEmpty) _saveSoon();
        if (graphModes.length == 1) {
          final gaps = keys
              .where(
                (k) =>
                    !history.archivePricesChecked(k, date) &&
                    history.needsPriceBackfill(k, graphDays, date),
              )
              .toSet();
          if (gaps.isNotEmpty) {
            final backup = await activityArchive.fetch(gaps, request.token);
            if (!mounted || request.isCancelled) return;
            for (final e in backup.entries) {
              history.importActivity(e.key, e.value, date);
              _changedIds.add(e.key.itemId);
            }
            if (backup.isNotEmpty) _saveSoon();
          }
        }
      } on MarketFetchCancelledException {
        return;
      } finally {
        if (mounted && identical(_chartRequests[source], request)) {
          _chartRequests.remove(source);
          _refreshView(full: false);
        }
      }
    });
  }

  void _toggleGraph(String value) {
    if (selectedGraphs.length == 1 && selectedGraphs.contains(value)) return;
    setState(() {
      if (!selectedGraphs.remove(value)) selectedGraphs.add(value);
    });
  }

  void _selectCard(String id) {
    _updateDetail(() {
      selected = selected == id ? null : id;
      fromScratch = true;
      recipeOpen = true;
      expandedBranches.clear();
    });
    if (selected == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final panel = detailKey.currentContext;
      if (!mounted || selected != id || panel == null) return;
      final box = panel.findRenderObject() as RenderBox?;
      final viewport =
          Scrollable.maybeOf(panel)?.context.findRenderObject() as RenderBox?;
      if (box == null || viewport == null) return;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top >= 0 &&
          top + math.min(160, box.size.height) <= viewport.size.height) {
        return;
      }
      Scrollable.ensureVisible(
        panel,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _schedule({bool force = false, MarketRefreshSource? source}) {
    if (!widget.active || !_ready) return;
    if (section == _MarketSection.picks) {
      _request?.cancel();
      _request = null;
      _signature = '';
      _resetChartRequest();
      return;
    }
    if (force) _bookSignature = '';
    if (craftOrSell || force) _resetChartRequest();
    if (force && !craftOrSell) _retryChart = true;
    final current = region;
    final quoteNames = <String>{},
        bookNames = <String>{},
        stockNames = <String>{};
    if (section == _MarketSection.treasure) {
      final catalog = treasure.catalog;
      if (catalog == null) return;
      for (final recipe in catalog.recipes) {
        quoteNames.add(recipe.name);
        if (treasure.ordersOnly || treasure.sort == _TreasureSort.orders) {
          bookNames.add(recipe.name);
        } else if (treasure.sort == _TreasureSort.stock) {
          stockNames.add(recipe.name);
        }
      }
      if (treasure.market || (treasure.inventory && treasure.profitOnly)) {
        quoteNames.addAll(catalog.marketCandidates);
      }
      for (final name in {treasure.open, treasure.calculatorItem}.nonNulls) {
        final recipe = catalog.byName[name];
        if (recipe != null) quoteNames.addAll(recipe.candidates);
      }
      if (!treasure.calculating &&
          (!treasure.showHistory || treasure.open == null)) {
        _resetChartRequest();
      }
    } else if (craftOrSell) {
      quoteNames.addAll(routeNames);
      for (final n in routeNames) {
        quoteNames.addAll(
          recipes[n]?.recipe.ingredients.map((e) => e.name) ?? [],
        );
      }
      bookNames.addAll(quoteNames);
    } else {
      final matching = rows.values.where(_browseMatches);
      quoteNames.addAll(matching.map((e) => e['name'] as String));
      if (suggested || sort == "profit") {
        for (final row in matching) {
          final name = row["name"] as String;
          quoteNames.addAll(
            recipes[name]?.recipe.ingredients.map((i) => i.name) ?? [],
          );
        }
      }
      final displayed = selected == null
          ? const <Map<String, dynamic>>[]
          : rows.values.where((row) => row['id'] == selected);
      for (final row in displayed) {
        final n = row['name'] as String;
        bookNames.add(n);
        if (row['id'] == selected) {
          final plan = detailRoute(n);
          // Both finish estimates are visible. Request full order books only
          // for visible rows or when a missing price needs one.
          for (final step in plan.order) {
            if (fromScratch || step == n) bookNames.add(step);
            for (final ingredient
                in plan.materials[step]?.keys ?? const <String>[]) {
              quoteNames.add(ingredient);
              if (!isNpc(ingredient) && priceFor(ingredient) == null) {
                bookNames.add(ingredient);
              }
            }
          }
          if (recipeOpen) bookNames.addAll(visibleRecipeItems(plan, n, n, {n}));
        }
        quoteNames.addAll(
          recipes[n]?.recipe.ingredients.map((i) => i.name) ?? [],
        );
      }
      // Suggestions need observations even before a first recommendation exists.
      if (suggested && bookNames.isEmpty) {
        bookNames.addAll(quoteNames.take(6));
      }
    }
    final quotes = quoteNames.map(keyFor).whereType<SharedMarketKey>().toSet();
    final books = bookNames.map(keyFor).whereType<SharedMarketKey>().toSet();
    final stockKeys = stockNames
        .map(keyFor)
        .whereType<SharedMarketKey>()
        .toSet();
    final signature =
        '$current|${quotes.map((k) => k.itemId).join(",")}|${books.map((k) => k.itemId).join(",")}|${stockKeys.map((k) => k.itemId).join(",")}';
    if (!force && _signature == signature) return;
    _signature = signature;
    _request?.cancel();
    if (craftOrSell &&
        quotes.isEmpty &&
        books.isEmpty &&
        source != MarketRefreshSource.github) {
      _request = null;
      status = '';
      return;
    }
    final request = _request = MarketCancellationController();
    var useShared =
        source == MarketRefreshSource.github ||
        (source == null && preferSharedListings(books.length));
    void selectSource() {
      final scope = useShared ? (region: current, section: section) : null;
      if (_sharedScope == scope) return;
      _sharedScope = scope;
      _windowBooks?.cancel();
      treasure.sorted = null;
      views.clear();
      _profits.clear();
      _visible = null;
    }

    Future<void> readShared() async {
      final data = await dailyFeed.read(current, today, force: force);
      if (!mounted || request.isCancelled) return;
      if (data != null) {
        _sharedFiles[current] = data;
        status = 'GitHub prices';
      } else {
        status = 'Shared prices unavailable';
      }
      if (source == MarketRefreshSource.github) {
        confirmMarketSnapshot(context, current, data);
      }
    }

    if (source != null && section == _MarketSection.treasure) {
      treasure.bookFile = null;
      treasure.sorted = null;
    }
    selectSource();
    status = 'Checking prices…';
    unawaited(() async {
      try {
        if (useShared) {
          await readShared();
        } else {
          final batch = await widget.market.fetch(
            quoteKeys: quotes,
            bookKeys: books,
            cancellationToken: request.token,
            forceRefresh: force,
            userInitiated: force,
          );
          if (!mounted || request.isCancelled) return;
          void observe(SharedMarketBatch result) {
            for (final e in result.items.entries) {
              history.observe(e.key, e.value);
              _changedIds.add(e.key.itemId);
            }
          }

          observe(batch);
          var partial = batch.failures.isNotEmpty;
          var paused = batch.rateLimited;
          if (section == _MarketSection.treasure && treasure.market) {
            final gaps = _treasureMissingBooks();
            if (source == null && preferSharedListings(gaps.length)) {
              final file = await dailyFeed.read(current, today);
              if (!mounted || request.isCancelled) return;
              if (file != null) {
                treasure.bookFile = (region: current, file: file);
                _changedIds.addAll(gaps.map((key) => key.itemId));
              }
            } else if (gaps.isNotEmpty && !paused) {
              final detail = await widget.market.fetch(
                bookKeys: gaps,
                cancellationToken: request.token,
                forceRefresh: force,
                userInitiated: force,
              );
              if (!mounted || request.isCancelled) return;
              observe(detail);
              partial |= detail.failures.isNotEmpty;
              paused |= detail.rateLimited;
            }
          }
          if (stockKeys.isNotEmpty && !paused) {
            // Only ambiguous or absent stock needs an individual market book.
            final unknown = widget.market.keysMissingStock(
              stockKeys,
              maxAge: sharedMarketFreshness,
            );
            if (source == null && preferSharedListings(unknown.length)) {
              useShared = true;
              selectSource();
              await readShared();
            } else if (unknown.isNotEmpty) {
              final detail = await widget.market.fetch(
                bookKeys: unknown,
                cancellationToken: request.token,
                forceRefresh: force,
                userInitiated: force,
              );
              if (!mounted || request.isCancelled) return;
              observe(detail);
              partial |= detail.failures.isNotEmpty;
              paused |= detail.rateLimited;
            }
          }
          if (!useShared) {
            status = !partial && !paused
                ? 'Prices checked'
                : paused
                ? 'Prices paused'
                : 'Some prices unavailable';
          }
          _saveSoon();
        }
      } on MarketFetchCancelledException {
        return;
      } catch (_) {
        if (!request.isCancelled) status = 'Prices unavailable';
      }
      if (mounted && !request.isCancelled) {
        _marketExpiry?.cancel();
        _marketExpiry = Timer(
          sharedMarketFreshness + const Duration(milliseconds: 1),
          () {
            _signature = _bookSignature = '';
            if (mounted && widget.active && section != _MarketSection.picks) {
              setState(_schedule);
            }
          },
        );
        _request = null;
        _refreshView(full: useShared);
      }
    }());
  }

  bool _categoryMatch(Map<String, dynamic> r) =>
      (category == 'All items' ||
          r['category'] == category ||
          (r['alsoIn'] as List).contains(category)) &&
      (method == 'All' ||
          r['method'] == method ||
          (gatheredMethods[r['name']]?.contains(method) ?? false));
  DateTime get today => widget.market.now.toUtc();
  String dateLabel(DateTime d) =>
      '${d.day} ${const ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.month - 1]}';
  String get startDate => dateLabel(today.subtract(Duration(days: period)));
  String get endDate => dateLabel(today);
  Map<String, dynamic> window(Map<String, dynamic> r) =>
      views.putIfAbsent(r['name'] as String, () {
        final name = r['name'] as String;
        final q = quote(name);
        final w = history.window(keyFor(name), graphDays, today, quote: q);
        final a = w['analysis'] as Map<String, dynamic>;
        final stock = stockFor(name), sales = a['sales'] as num?;
        a.addAll({
          'latest': <String, dynamic>{'bestBid': priceFor(name)},
          'stock': stock,
          'returned': a['returned'] == true && stock != null && stock > 0,
          'cover': stock != null && sales != null && sales > 0
              ? stock / sales
              : null,
          'orders': q?.bookIsFresh(today, _displayAge) == true
              ? q!.preorderCount
              : null,
        });
        return w;
      });
  Map<String, dynamic> analysis(Map<String, dynamic> row) =>
      window(row)['analysis'] as Map<String, dynamic>;
  bool inputsAvailable(String name) =>
      recipes[name]?.materials.entries.every(
        (i) =>
            isNpc(i.key) ||
            quantityToBuy(i.key, i.value) <= (stockFor(i.key) ?? 0),
      ) ??
      false;

  List<Map<String, dynamic>> get filtered => _visible ??= filterRows();

  Widget itemInfoArt(String name, double size, Widget artwork) =>
      ItemAcquisitionPopover(
        key: ValueKey(name),
        name: name,
        stableId: 'market-${section.name}-$name',
        overlayScope: 'market',
        controller: recipes[name]?.owner ?? widget.app.active,
        size: size,
        artwork: artwork,
      );

  Widget art(String name, double size) =>
      itemInfoArt(name, size, _itemArtwork(name, size));

  Widget _itemArtwork(String name, double size) {
    final bytes = artCache.putIfAbsent(name, () {
      final uri = widget.catalog.iconDataUriAcrossModes(
        widget.app.activeMode.value,
        name,
      );
      if (uri == null || !uri.contains(',')) return null;
      return base64Decode(uri.split(',').last);
    });
    return ItemIconFrame(
      size: size,
      child: bytes == null
          ? const SizedBox.shrink()
          : Image.memory(
              bytes,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
    );
  }

  Widget itemArt(Map<String, dynamic> row, {double size = 44}) =>
      art(row['name'] as String, size);
  Widget categoryArt(int i) => Image.asset(
    categoryIcons[i],
    width: 22,
    height: 22,
    color: spec.palette.text,
    colorBlendMode: BlendMode.srcIn,
    filterQuality: FilterQuality.high,
  );
  Widget get regionSwitch => ModeMarketRegionSelector(widget.app.active);

  Widget priceStatus() => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 10,
    children: [
      regionSwitch,
      if (status.isNotEmpty) Text(status, style: small.copyWith(fontSize: 13)),
      _priceRefreshMenu(),
    ],
  );
  Widget _priceRefreshMenu() => MarketRefreshMenu(
    snapshotTime: () => dailyFeed.snapshotTime(
      region,
      inUse: _sharedPrices ? _sharedFiles[region] : null,
    ),
    tooltip: marketReadingTooltip(
      'Refresh market prices',
      _sharedPrices
          ? _sharedFiles[region]?.latestReading
          : widget.market.lastReading(region),
    ),
    onSelected: (source) =>
        setState(() => _schedule(force: true, source: source)),
  );
  bool _browseMatches(Map<String, dynamic> row) =>
      _categoryMatch(row) &&
      (browseQuery.isEmpty ||
          (row['name'] as String).toLowerCase().contains(browseQuery));

  void _editBrowseSearch(String text, {bool picked = false}) {
    _searchDelay?.cancel();
    final query = text.trim().toLowerCase();
    void apply() {
      if (!mounted || section != _MarketSection.browse || !widget.active) {
        return;
      }
      change(() {
        browseQuery = query;
        _top();
        selected = picked ? ids[text] : null;
        recipeOpen = true;
        fromScratch = true;
        expandedBranches.clear();
      });
    }

    if (picked || query.isEmpty) {
      apply();
    } else {
      _searchDelay = Timer(const Duration(milliseconds: 180), apply);
    }
  }

  Widget itemSearch(double width, bool browse) => RawAutocomplete<String>(
    textEditingController: browse ? browseSearchController : searchController,
    focusNode: browse ? browseFocus : focus,
    optionsBuilder: (value) {
      final query = value.text.trim().toLowerCase();
      if (query.isEmpty) return const <String>[];
      return names
          .where((n) {
            if (!n.toLowerCase().contains(query)) return false;
            final row = rows[n];
            return !browse ||
                row != null && _categoryMatch(row) && _stockMatches(row);
          })
          .take(30);
    },
    onSelected: (name) => browse
        ? _editBrowseSearch(name, picked: true)
        : change(() {
            inputName = name;
            route = '';
            _routes();
          }),
    fieldViewBuilder: (ctx, ctl, node, submit) => OpenItemSearch(
      controller: ctl,
      focusNode: node,
      submit: submit,
      onClear: browse && ctl.text.isNotEmpty
          ? () {
              ctl.clear();
              _editBrowseSearch('');
              node.requestFocus();
            }
          : null,
      onChanged: browse
          ? _editBrowseSearch
          : (value) {
              if (inputName.isNotEmpty && value != inputName) {
                change(() {
                  inputName = '';
                  route = '';
                  _routes();
                });
              }
            },
      fontSize: 18,
      fontWeight: FontWeight.w500,
    ),
    optionsViewBuilder: (ctx, pick, options) => Align(
      alignment: Alignment.topLeft,
      child: Material(
        color: spec.palette.surface,
        elevation: 8,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, maxHeight: 260),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final n in options)
                ListTile(dense: true, title: Text(n), onTap: () => pick(n)),
            ],
          ),
        ),
      ),
    ),
  );
  Widget browseHeader() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 18),
      Row(
        children: [
          Text(
            'Market',
            style: spec.typography.section.smallCapsHeading.copyWith(
              fontSize: 42,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          const Spacer(),
          priceStatus(),
        ],
      ),
      const SizedBox(height: 30),
      toolbar(),
    ],
  );
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      switch (spec.family) {
        RetainedVisualFamily.water => WaterScene(spec, active: widget.active),
        RetainedVisualFamily.sakuraNightGarden => const SakuraBackdrop(),
        RetainedVisualFamily.illuminatedLedger => const LedgerBackdrop(
          showCenterFold: false,
          showMarginalia: false,
        ),
        RetainedVisualFamily.standard => ValueListenableBuilder(
          valueListenable: widget.app.active.state,
          builder: (context, state, _) => appearanceSceneBackdrop(
            state.appearance,
            backgroundId: context.standardVisual.backgroundId,
            reducedMotion:
                !widget.active || MediaQuery.disableAnimationsOf(context),
          ),
        ),
      },
      Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 0, 18),
            child: SizedBox(
              width: 226,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (spec.isWater)
                    WaterScene.rail(
                      spec,
                      active: widget.active,
                      transparentStill: true,
                    ),
                  rail(),
                ],
              ),
            ),
          ),
          SizedBox(width: craftOrSell ? 14 : 10),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: spec.palette.surface.withAlpha(233),
                border: Border(
                  left: BorderSide(color: spec.palette.trim.withAlpha(45)),
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.active && section != _MarketSection.picks)
                    section == _MarketSection.treasure
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(30, 46, 30, 24),
                            child: _treasurePage(),
                          )
                        : craftOrSell
                        ? ThemeSpecScope(
                            spec: OpportunitiesVisualSpec.forAppearance(spec),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                30,
                                36,
                                32,
                                36,
                              ),
                              child: Align(
                                alignment: Alignment.topLeft,
                                child: SingleChildScrollView(
                                  key: const ValueKey('open-scroll'),
                                  child: pageContent(),
                                ),
                              ),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(24, 24, 26, 24),
                            child: browseContent(),
                          ),
                  if ((_picksVisited || widget.preparePicks) && _ready)
                    Offstage(
                      key: const ValueKey('market-picks-view'),
                      offstage: section != _MarketSection.picks,
                      child: TickerMode(
                        enabled:
                            widget.active && section == _MarketSection.picks,
                        child: Material(
                          type: MaterialType.transparency,
                          child: _MarketPicksView(
                            owner: this,
                            active:
                                widget.active &&
                                section == _MarketSection.picks,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ],
  );
}
