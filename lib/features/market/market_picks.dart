part of 'market_workspace.dart';

List<InventoryPick> _quickMarketPicks(InventoryPickInputs input) =>
    calculateInventoryPicks(input, refine: false);

enum _PickSection {
  craft('Worth crafting'),
  sell('Sell as is'),
  surplus('Sell surplus');

  const _PickSection(this.label);
  final String label;

  static _PickSection of(InventoryPick pick) {
    if (pick.crafts > 0) return craft;
    return pick.keptForCrafts > 0 ? surplus : sell;
  }
}

// A change of top tab affects request scheduling, not the quoted prices.
// Share the exact price dependencies with the list's own calculation cache.
Object _trialPriceInputs(_MarketWorkspaceState owner) {
  final app = owner.widget.app;
  final inventory = app.active.state.value.inventory;
  if (!mapEquals(owner._pricedInventory, inventory)) {
    owner._pricedInventory = inventory;
  }
  Object rules(CraftMode mode) {
    final controller = app.modes[mode];
    final state = controller?.state.value;
    return (
      state?.cookingMastery,
      state?.alchemyMastery,
      state?.processingMastery,
    );
  }

  return (
    owner,
    app.active,
    owner.region,
    app.marketTax.value,
    owner._pricedInventory,
    owner._catalogRevision,
    rules(CraftMode.alchemy),
    rules(CraftMode.cooking),
    rules(CraftMode.processing),
  );
}

class _MarketPicksView extends StatefulWidget {
  const _MarketPicksView({required this.owner, required this.active});
  final bool active;
  final _MarketWorkspaceState owner;
  @override
  State<_MarketPicksView> createState() => _MarketPicksViewState();
}

typedef _PickRecipeIndex = ({
  Map<String, List<PickFormula>> formulas,
  Map<String, Set<String>> consumers,
});

typedef _PickDecision = ({InventoryPickInputs inputs, bool verifiedForChanges});

typedef _PickBoard = ({
  _PickDecision? decision,
  List<InventoryPick> picks,
  Map<String, PickDemand> demand,
  Map<String, ({int? stock, int? orders})> tags,
  bool partial,
  bool moreListings,
  DateTime? dailyStamp,
  bool github,
  bool emptyInventory,
  bool unavailable,
  Map<String, double> inventory,
  double rate,
  List<Object?> rules,
});

class _MarketPicksViewState extends State<_MarketPicksView> {
  bool _recommendations = _showImperial;
  Object? _previewInputs;
  _IncomePreview? _preview;
  final _spiritMenu = MenuController();
  _MarketWorkspaceState get market => widget.owner;
  MarketCancellationController? _scan;
  String? scanRegion;
  Timer? _retryTimer;
  Timer? _resume;
  Timer? _progressPulse;
  DateTime? _waitingUntil;
  DateTime? _dailyStamp;
  final _dailyByRegion = <String, DailyMarketSnapshot>{};
  final _deadlines = <String, DateTime>{};
  final _checkedAt = <String, DateTime>{};
  final _retryAt = <String, DateTime>{};
  final _retryDelay = <String, Duration>{};

  void _scheduleRetry() {
    _retryTimer?.cancel();
    final region = market.region;
    final due = _retryAt[region];
    if (!mounted || busy || due == null) return;
    _retryTimer = Timer(due.difference(market.today), () {
      if (mounted && market.region == region) {
        setState(() => _queue(checkAll: true));
      }
    });
  }

  bool settled = false;
  bool _manualRecalculation = false;
  Map<String, double> _observedInventory = {};
  double _observedRate = 0;
  List<Object?> _observedRules = [];
  List<Object?> get _rules {
    final app = market.widget.app;
    return [
      app,
      app.plannerRules,
      for (final mode in app.modes.values)
        (
          mode.recipes,
          mode.state.value.cookingMastery,
          mode.state.value.alchemyMastery,
          Object.hashAllUnordered(mode.state.value.market.unlistedItemNames),
        ),
    ];
  }

  _PickDecision? _decision;
  final _session = <String, _PickBoard>{};
  _PickBoard? _displayed;
  String phase = 'Checking your inventory…';
  bool busy = true, partial = false, emptyInventory = false;
  bool marketUnavailable = false;
  bool moreListings = false;
  bool _usingGithub = false;
  int checked = 0, total = 0;
  List<InventoryPick> picks = [];
  Map<String, PickDemand> demand = {};
  @override
  void initState() {
    super.initState();
    _queue();
  }

  @override
  void didUpdateWidget(_MarketPicksView old) {
    super.didUpdateWidget(old);
    final app = market.widget.app;
    if (old.active != widget.active) {
      market.widget.market.updateRequestPriorities();
    }
    final changed =
        scanRegion != market.region ||
        _observedRate != marketNetRate(app.marketTax.value) ||
        !mapEquals(_observedInventory, app.active.state.value.inventory) ||
        !listEquals(_observedRules, _rules);
    if (changed) _queue();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _resume?.cancel();
    _progressPulse?.cancel();
    _scan?.cancel();
    super.dispose();
  }

  void _queue({
    MarketRefreshSource? source,
    bool checkAll = false,
    bool recalculate = false,
  }) {
    final manual = source != null && !checkAll;
    _retryTimer?.cancel();
    _resume?.cancel();
    _progressPulse?.cancel();
    _waitingUntil = null;
    _scan?.cancel();
    final request = _scan = MarketCancellationController();
    _manualRecalculation = recalculate;
    busy = true;
    if (source == MarketRefreshSource.live &&
        (picks.isEmpty || _dailyStamp != null)) {
      settled = false;
    }
    _usingGithub = source == MarketRefreshSource.github;
    final region = market.region;
    final app = market.widget.app;
    if (manual) {
      _retryAt.remove(region);
      _retryDelay.remove(region);
    }
    if (scanRegion != region ||
        !mapEquals(_observedInventory, app.active.state.value.inventory) ||
        _observedRate != marketNetRate(app.marketTax.value) ||
        !listEquals(_observedRules, _rules)) {
      _displayed = null;
      _decision = null;
      _dailyStamp = null;
      picks = [];
      demand = {};
    }
    _observedInventory = Map.of(app.active.state.value.inventory);
    _observedRate = marketNetRate(app.marketTax.value);
    _observedRules = _rules;
    if (scanRegion != region) {
      scanRegion = region;
      settled = false;
      emptyInventory = false;
      partial = false;
      picks = [];
      demand = {};
      selected = null;
      moreListings = false;
    }
    final previous = _session[region];
    final sameInputs =
        previous != null &&
        previous.rate == _observedRate &&
        listEquals(previous.rules, _observedRules) &&
        mapEquals(previous.inventory, _observedInventory);
    if (sameInputs) _displayed = previous;
    var readSource = source;
    DailyMarketSnapshot? savedFile;
    if (!manual &&
        !checkAll &&
        previous != null &&
        listEquals(previous.rules, _observedRules)) {
      if (sameInputs && !recalculate) {
        _decision = previous.decision;
        _dailyStamp = previous.dailyStamp;
        _usingGithub = previous.github;
        picks = previous.picks;
        demand = previous.demand;
        emptyInventory = previous.emptyInventory;
        partial = previous.partial;
        moreListings = previous.moreListings;
        marketUnavailable = previous.unavailable;
        settled = true;
        busy = false;
        if (moreListings && !marketUnavailable && !emptyInventory) {
          _queue(source: MarketRefreshSource.live, checkAll: true);
        } else {
          _scheduleRetry();
        }
        return;
      }
      final facts = previous.decision;
      final owned = {
        for (final e in _observedInventory.entries)
          if (e.value.isFinite && e.value >= 1) e.key: e.value.floorToDouble(),
      };
      // With the same ingredients the existing regional price list still applies.
      // Recalculate all quantities and purchases for the updated inventory.
      if (owned.keys.every(previous.inventory.containsKey)) {
        readSource = previous.github
            ? MarketRefreshSource.github
            : MarketRefreshSource.live;
        _usingGithub = previous.github;
      }
      final recent = _deadlines[region]?.isAfter(market.today) ?? false;
      final covered =
          facts != null &&
          (previous.github
              ? owned.keys.every(facts.inputs.owned.containsKey)
              : facts.verifiedForChanges &&
                    !previous.partial &&
                    !previous.moreListings &&
                    owned.entries.every(
                      (e) => e.value <= (facts.inputs.owned[e.key] ?? 0),
                    ));
      if (facts != null &&
          previous.rate == _observedRate &&
          ((recalculate && sameInputs) ||
              (recent && covered && owned.isNotEmpty))) {
        phase = recalculate
            ? 'Recalculating picks…'
            : 'Updating for your inventory…';
        _usingGithub = previous.github;
        _dailyStamp = previous.dailyStamp;
        final input = facts.inputs;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (request.isCancelled) return;
          // Let a fast manual run show a few frames. The search starts immediately.
          final sceneIntro =
              recalculate &&
                  widget.active &&
                  !MediaQuery.disableAnimationsOf(context)
              ? Future<void>.delayed(const Duration(milliseconds: 800))
              : null;
          try {
            final result = owned.isEmpty
                ? <InventoryPick>[]
                : await refineInventoryPicks((
                    owned: owned,
                    sales: input.sales,
                    demand: input.demand,
                    offers: input.offers,
                    recipes: input.recipes,
                    vendors: input.vendors,
                  ), request.token);
            if (sceneIntro != null &&
                mounted &&
                widget.active &&
                !request.isCancelled) {
              await sceneIntro;
            }
            if (!mounted || request.isCancelled) return;
            setState(() {
              picks = result;
              demand = input.demand;
              _decision = facts;
              moreListings = previous.moreListings;
              busy = false;
              settled = true;
              emptyInventory = owned.isEmpty;
              partial = previous.partial;
              marketUnavailable = previous.unavailable;
              _remember(region);
              _scheduleRetry();
            });
            if (recalculate && widget.active) {
              confirmMarketAction(context, 'Picks recalculated', region);
            }
          } catch (_) {
            if (mounted && !request.isCancelled) {
              setState(() {
                busy = false;
                partial = true;
                settled = true;
                _scheduleRetry();
              });
              if (recalculate && widget.active) {
                showMarketRefreshFeedback(
                  context,
                  'Couldn’t recalculate picks. Try again.',
                );
              }
            }
          }
        });
        return;
      }
      // The regional file includes items outside the old inventory's recipe chains.
      if (previous.github && recent && _dailyByRegion.containsKey(region)) {
        savedFile = _dailyByRegion[region];
        readSource = MarketRefreshSource.github;
      }
    }
    marketUnavailable = false;
    phase = checkAll
        ? 'Checking remaining recipes…'
        : 'Checking your inventory…';
    checked = total = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!request.isCancelled) {
        unawaited(
          _load(
            request.token,
            source: readSource,
            savedFile: savedFile,
            manual: manual,
            checkAll: checkAll,
          ),
        );
      }
    });
  }

  void _remember(String region) {
    final previous = _displayed;
    if (previous != null &&
        previous.picks.isNotEmpty &&
        marketUnavailable &&
        (picks.isEmpty || identical(previous.picks, picks))) {
      return;
    }
    final tags = <String, ({int? stock, int? orders})>{};
    final snapshot = _dailyStamp == null ? null : _dailyByRegion[region];
    for (final name in {
      for (final p in picks) ...[
        p.name,
        ...p.used.keys,
        ...p.marketBuy.keys,
        ...p.buy.keys,
      ],
    }) {
      if (!market.hasMarketSource(name)) continue;
      if (snapshot != null) {
        final item = snapshot.items[market.keyFor(name)?.itemId];
        tags[name] = (stock: item?.stock, orders: item?.preorderCount);
      } else {
        final item = market.quote(name);
        tags[name] = (
          stock: market.stockFor(name),
          orders: item?.bookIsFresh(market.today, market._displayAge) == true
              ? item!.preorderCount
              : null,
        );
      }
    }
    _displayed = _session[region] = (
      decision: _decision,
      tags: tags,
      picks: picks,
      dailyStamp: _dailyStamp,
      github: _usingGithub,
      demand: demand,
      partial: partial,
      moreListings: moreListings,
      emptyInventory: emptyInventory,
      unavailable: marketUnavailable,
      inventory: _observedInventory,
      rate: _observedRate,
      rules: _observedRules,
    );
  }

  List<Object?> _recipeInputs = [];
  _PickRecipeIndex? _recipeIndex;

  Future<_PickRecipeIndex> _formulas(MarketCancellationToken token) async {
    final app = market.widget.app;
    final rules = app.plannerRules;
    final modes = [
      for (final mode in app.modes.values)
        (type: mode.mode, recipes: mode.recipes, state: mode.state.value),
    ];
    final inputs = <Object?>[
      app,
      rules,
      for (final m in modes)
        (m.type, m.recipes, m.state.cookingMastery, m.state.alchemyMastery),
    ];
    final cached = _recipeIndex;
    if (cached != null && listEquals(inputs, _recipeInputs)) return cached;
    final result = <String, List<PickFormula>>{};
    var count = 0;
    for (final mode in modes) {
      final state = app.assembly.plannerState(mode.state);
      bool allowed(String n) =>
          !rules.legacyUnavailableItems.contains(n) &&
          !isTemporarilyArchivedItem(n, itemId: mode.recipes[n]?.marketId);
      for (final original in mode.recipes.values) {
        if (++count % 64 == 0) {
          await Future<void>.delayed(Duration.zero);
          token.throwIfCancelled();
        }
        if (!original.isCraftable || !allowed(original.name)) continue;
        final variants = original.variants.isEmpty
            ? [original]
            : [
                for (final v in original.variants)
                  original.resolveVariant(v.id),
              ];
        for (final r in variants) {
          if (!r.isCraftable) continue;
          final slots = <Map<String, double>>[];
          for (final ingredient in r.ingredients) {
            final options = <String, double>{};
            for (final item in {ingredient.name, ...ingredient.options}) {
              if (!allowed(item)) continue;
              final qty = ingredient.unitsPerCraft(item);
              if (qty <= 0) continue;
              options[item] = qty;
              if (mode.type == CraftMode.processing ||
                  recipeHasAuthoritativeQualityVariants(r.name)) {
                continue;
              }
              for (final alt in ingredientQualityAlternatives(
                rules: rules,
                ingredientName: item,
              )) {
                if (mode.recipes.containsKey(alt.name) && allowed(alt.name)) {
                  options[alt.name] = ingredient.unitsPerCraft(
                    item,
                    qualityName: alt.name,
                    qualityValue: alt.ratio,
                  );
                }
              }
            }
            slots.add(options);
          }
          final output = app.assembly.engine.outputPerCraft(
            recipe: r,
            state: state,
          );
          if (output.isFinite &&
              output > 0 &&
              slots.isNotEmpty &&
              slots.every((row) => row.isNotEmpty)) {
            (result[r.name] ??= []).add(PickFormula(output, slots));
          }
        }
      }
    }
    final consumers = <String, Set<String>>{};
    for (final recipe in result.entries) {
      for (final f in recipe.value) {
        for (final slot in f.ingredients) {
          for (final item in slot.keys) {
            (consumers[item] ??= {}).add(recipe.key);
          }
        }
      }
    }
    token.throwIfCancelled();
    _recipeInputs = inputs;
    return _recipeIndex = (formulas: result, consumers: consumers);
  }

  Future<void> _load(
    MarketCancellationToken token, {
    required MarketRefreshSource? source,
    DailyMarketSnapshot? savedFile,
    required bool manual,
    required bool checkAll,
  }) async {
    final scan = _scan!;
    final network = token;
    moreListings = false;
    final history = market.history;
    const historyBatchSize = 24;
    final connection = MarketActivityConnection(
      network,
      batchSize: historyBatchSize,
    );
    final readings = <String, PickDemand>{};
    var incomplete = false;
    DateTime? firstExpiry, retryAfter;
    var retryMissing = false, protected = false;
    void resumeAfter(DateTime due) {
      retryMissing = true;
      if (retryAfter == null || due.isAfter(retryAfter!)) retryAfter = due;
    }

    void noteFailure(SharedMarketBatch result) {
      final pause = result.pause;
      if (pause?.reason == MarketRequestPauseReason.protected) {
        protected = true;
        return;
      }
      if (pause == null && result.retryableFailures.isEmpty) return;
      // Ordinary transport failures are cached by the repository. A throttle
      // has its own expiry and can be shorter. Start the clock at the receipt
      // so checking other ingredients counts toward that wait.
      final due =
          pause?.retryAt ??
          market.today.add(SharedMarketRepository.failureFreshness);
      resumeAfter(due);
    }

    final region = market.region;
    void checkScope() {
      token.throwIfCancelled();
      if (region != market.region) throw const MarketFetchCancelledException();
    }

    final explicitGithub = source == MarketRefreshSource.github && manual;
    void showPhase(String label) {
      if (phase == label) return;
      phase = label;
      if (mounted && !token.isCancelled) {
        setState(() {});
      }
    }

    try {
      final owned = {
        for (final e in market.widget.app.active.state.value.inventory.entries)
          if (e.value.isFinite && e.value >= 1) e.key: e.value.floorToDouble(),
      };
      if (owned.isEmpty) {
        if (explicitGithub && mounted) {
          showMarketRefreshFeedback(context, 'No inventory to check');
        }
        picks = [];
        demand = {};
        emptyInventory = true;
        partial = false;
        return;
      }
      emptyInventory = false;
      final rate = marketNetRate(market.widget.app.marketTax.value);
      final (:formulas, :consumers) = await _formulas(token);
      checkScope();
      final reachable = {...owned.keys}, frontier = owned.keys.toList();
      // A finished item can be sold without pricing its recipe when nothing
      // consumes it and none of our holdings can be used to make it.
      final saleOnly = owned.keys
          .where((n) => !consumers.containsKey(n))
          .toSet();
      for (var i = 0; i < frontier.length; i++) {
        for (final n in consumers[frontier[i]] ?? const <String>{}) {
          saleOnly.remove(n);
          if (reachable.add(n)) frontier.add(n);
        }
      }
      final candidates = reachable.where(market.hasMarketSource).toSet();
      final priceNames = {...candidates}, needs = candidates.toList();
      for (var i = 0; i < needs.length; i++) {
        if (saleOnly.contains(needs[i])) continue;
        for (final f in formulas[needs[i]] ?? const <PickFormula>[]) {
          for (final row in f.ingredients) {
            for (final n in row.keys) {
              if (priceNames.add(n)) needs.add(n);
            }
          }
        }
      }
      final relevant = {
        for (final n in priceNames)
          if (!saleOnly.contains(n) && formulas.containsKey(n)) n: formulas[n]!,
      };
      if (candidates.isEmpty) {
        if (explicitGithub && mounted) {
          showMarketRefreshFeedback(context, 'No market items to check');
        }
        picks = [];
        demand = {};
        partial = false;
        return;
      }
      final keys = <String, SharedMarketKey>{
        for (final n in candidates) n: market.keyFor(n)!,
      };
      final listedKeys = {
        for (final n in priceNames)
          if (market.hasMarketSource(n)) n: market.keyFor(n)!,
      };
      final useGithub =
          source == MarketRefreshSource.github ||
          (source == null &&
              !checkAll &&
              preferSharedListings(listedKeys.values.toSet().length));
      _usingGithub = useGithub;
      DailyMarketSnapshot? file;
      final hosted =
          (savedFile != null
                  ? Future<DailyMarketSnapshot?>.value(savedFile)
                  : useGithub
                  ? market.dailyFeed.read(region, market.today, force: manual)
                  : Future<DailyMarketSnapshot?>.value(_dailyByRegion[region]))
              .then((value) => file = value);
      total = candidates.length;
      showPhase('Checking prices…');
      final repo = market.widget.market;
      final now = market.today;
      final yesterday = now.subtract(const Duration(days: 1));
      // Show results from saved readings first. Every candidate still gets a turn.
      final priority = {
        for (final n in candidates)
          n:
              (history.hasActivityArchive(keys[n]!, now) ? 2 : 0) +
              (owned.containsKey(n) ? 1 : 0),
      };
      final ordered = <String>[];
      for (final cached in [true, false]) {
        final group = candidates.where((n) => (priority[n]! >= 2) == cached);
        final materials = group.where(owned.containsKey).toList();
        final products = group.where((n) => !owned.containsKey(n)).toList();
        for (var i = 0; i < math.max(materials.length, products.length); i++) {
          if (i < materials.length) ordered.add(materials[i]);
          if (i < products.length) ordered.add(products[i]);
        }
      }
      Future<Map<SharedMarketKey, List<MarketActivitySample>>> readHistory(
        Set<SharedMarketKey> missing,
      ) => market.activityArchive.fetch(
        missing,
        network,
        connection: connection,
      );

      bool importHistory(
        Map<SharedMarketKey, List<MarketActivitySample>> samples,
      ) {
        checkScope();
        for (final entry in samples.entries) {
          history.importActivity(entry.key, entry.value, now);
        }
        if (samples.isNotEmpty) market._saveSoon();
        return samples.isNotEmpty;
      }

      // Start the independent sales-history requests while prices are in flight.
      // Keep the small first group for the first usable recommendations.
      final firstSize = math.min(8, ordered.length);
      final groups = [
        ordered.sublist(0, firstSize),
        for (var i = firstSize; i < ordered.length; i += historyBatchSize)
          ordered.sublist(i, math.min(i + historyBatchSize, ordered.length)),
      ];
      final histories = [for (final _ in groups) Completer<void>()];

      final firstFile = hosted.timeout(
        const Duration(milliseconds: 650),
        onTimeout: () => null,
      );
      bool hasFullSales(SharedMarketKey k) =>
          history.hasActivityArchive(k, now) ||
          (file?.sales(k.itemId, yesterday).every((v) => v != null) ?? false);
      var nextGroup = 0;
      Future<void> readGroups() async {
        if (ordered.any((n) => !history.hasActivityArchive(keys[n]!, now))) {
          await firstFile;
        }
        while (nextGroup < groups.length) {
          final index = nextGroup++;
          final done = histories[index];
          try {
            checkScope();
            final missing = {
              for (final name in groups[index])
                if (!hasFullSales(keys[name]!)) keys[name]!,
            };
            if (missing.isNotEmpty && !network.isCancelled) {
              importHistory(await readHistory(missing));
              final due = market.activityArchive.retryAfter;
              if (due != null &&
                  !due.isBefore(now) &&
                  missing.any((key) => !hasFullSales(key))) {
                resumeAfter(due);
              }
            }
            done.complete();
          } catch (error, stack) {
            done.completeError(error, stack);
          }
        }
      }

      for (final group in histories) {
        group.future.ignore();
      }

      final vendorsByName = <String, double>{
        for (final name in priceNames) name: ?market.vendorPrice(name),
      };
      final checkSignature = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                rate,
                for (final n in owned.keys.toList()..sort()) [n, owned[n]],
                for (final n in priceNames.toList()..sort())
                  [
                    n,
                    listedKeys[n]?.toString(),
                    vendorsByName[n],
                    for (final f in relevant[n] ?? const <PickFormula>[])
                      [f.output, f.ingredients],
                  ],
              ]),
            ),
          )
          .toString();
      // A paced publisher check can cross the shared cache lifetime. Keep
      // the readings accepted in this scan together for the final comparison.
      // Other screens continue to enforce their own freshness checks.
      final observed =
          <SharedMarketKey, ({OpportunityMarketItem item, DateTime at})>{};
      var supplyRevision = 0;
      PickCostFloor? minimumCosts;
      void observe(SharedMarketKey key) {
        final item = repo.cachedItem(key);
        if (item == null) return;
        final prior = observed[key], at = market.today;
        if (identical(prior?.item, item)) return;
        if (prior == null ||
            prior.item.unlisted != item.unlisted ||
            prior.item.stockFor(prior.at, sharedMarketFreshness) !=
                item.stockFor(at, sharedMarketFreshness)) {
          supplyRevision++;
        }
        minimumCosts = null;
        observed[key] = (item: item, at: at);
      }

      await repo.ready;
      checkScope();
      for (final key in listedKeys.values) {
        observe(key);
      }
      bool hasCurrentBook(SharedMarketKey key) {
        final reading = observed[key];
        if (reading == null ||
            !reading.item.bookIsFresh(reading.at, sharedMarketFreshness)) {
          return false;
        }
        return !manual ||
            !reading.item.bookFetchedAt!.isBefore(
              now.subtract(repo.minimumBookRefreshAge),
            );
      }

      // A held item's ID is already known before the regional quotes arrive.
      // Read its price tiers in parallel and validate them against those quotes.
      final initialBooks = {
        for (final n in owned.keys)
          if (listedKeys[n] case final k?)
            if (!hasCurrentBook(k) && repo.cachedItem(k)?.unlisted != true) k,
      };
      final earlyBooks = <SharedMarketKey, OpportunityMarketItem>{};
      final archiveReader = repo.pickListings;
      final openingReceipts = {
        if (archiveReader != null)
          for (final key in initialBooks) key: Completer<void>(),
      };
      final returnedPartner = <SharedMarketKey>{};
      void releaseHoldings(Iterable<SharedMarketKey> keys) {
        for (final key in keys) {
          openingReceipts.remove(key)?.complete();
        }
      }

      void acceptHoldings(Map<SharedMarketKey, OpportunityMarketItem> batch) {
        checkScope();
        earlyBooks.addAll(batch);
        returnedPartner.addAll(batch.keys);
        repo.sharePickListings(batch);
        for (final key in batch.keys) {
          observe(key);
        }
        releaseHoldings(batch.keys);
      }

      final holdings = initialBooks.toList();
      // Keep a missing item in one small opening group from holding the other
      // inventory receipts hostage. Larger inventories use the usual batches.
      final groupSize = holdings.length > 8 && holdings.length <= 32
          ? (holdings.length / 3).ceil()
          : math.max(1, holdings.length);
      _PickDecision? liveDecision, dailyDecision;
      Future<List<InventoryPick>> calculate({
        bool remember = false,
        bool scheduleOnly = false,
        bool checkedOnly = false,
        bool refine = false,
        Map<String, PickDemand>? demandOverride,
        Map<SharedMarketKey, ({OpportunityMarketItem item, DateTime at})>?
        dated,
      }) async {
        final prices = <String, double>{},
            vendors = <String, double>{},
            offers = <String, List<PickOffer>>{};
        for (final n in priceNames) {
          final shop = vendorsByName[n];
          if (shop != null) vendors[n] = shop;
          final key = listedKeys[n];
          final reading = (dated ?? observed)[key];
          final q = reading?.item;
          final asOf = reading?.at ?? now;
          final price = recipeMarketUnitPrice(q, asOf, sharedMarketFreshness);
          final reliable =
              q != null &&
              (q.bookIsFresh(asOf, sharedMarketFreshness) ||
                  (q.stockFor(asOf, sharedMarketFreshness) ?? 0) > 0);
          if (price != null &&
              (scheduleOnly || reliable) &&
              (!checkedOnly || (key != null && hasCurrentBook(key)))) {
            prices[n] = price * rate;
          } else if (shop != null && (key == null || q?.unlisted == true)) {
            prices[n] = shop;
          }
          final stock = q?.stockFor(asOf, sharedMarketFreshness) ?? 0;
          if (stock <= 0 || q == null) continue;
          if (q.bookIsFresh(asOf, sharedMarketFreshness) &&
              (!checkedOnly || (key != null && hasCurrentBook(key)))) {
            var left = stock;
            final levels = q.asks!.toList()
              ..sort((a, b) => a.price.compareTo(b.price));
            final available = <PickOffer>[];
            for (final level in levels) {
              if (left <= 0) break;
              if (level.price <= 0 || level.quantity <= 0) continue;
              final qty = math.min(left, level.quantity);
              available.add((price: level.price.toDouble(), stock: qty));
              left -= qty;
            }
            offers[n] = available;
          } else if (scheduleOnly && price != null) {
            // Used only to choose which real listings to request first.
            offers[n] = [(price: price, stock: stock)];
          }
        }
        final InventoryPickInputs input = (
          recipes: relevant,
          owned: owned,
          demand: {
            for (final e in (demandOverride ?? readings).entries)
              if (!checkedOnly || hasCurrentBook(keys[e.key]!)) e.key: e.value,
          },
          sales: prices,
          vendors: vendors,
          offers: offers,
        );
        final result = remember || refine
            ? await refineInventoryPicks(input, token)
            : await compute(_quickMarketPicks, input);

        checkScope();
        if (dated != null) {
          dailyDecision = (inputs: input, verifiedForChanges: false);
        } else if (remember) {
          final verified =
              owned.keys.every(
                (n) =>
                    listedKeys[n] == null ||
                    observed[listedKeys[n]]?.item.unlisted == true ||
                    hasCurrentBook(listedKeys[n]!),
              ) &&
              readings.entries.every(
                (e) => e.value.limit == 0 || hasCurrentBook(keys[e.key]!),
              );
          liveDecision = (inputs: input, verifiedForChanges: verified);
        }
        return result;
      }

      final dailySales = <String, List<num?>>{};
      PickDemand? demandFor(
        String n,
        List<num?> sales, [
        ({OpportunityMarketItem item, DateTime at})? source,
      ]) {
        final recorded = source ?? observed[keys[n]];
        final receivedAt = recorded?.at ?? now;
        final q = recorded?.item;
        final price = recipeMarketUnitPrice(
          q,
          receivedAt,
          sharedMarketFreshness,
        );
        final bids =
            q?.bookIsFresh(receivedAt, sharedMarketFreshness) == true &&
                price != null
            ? q!.bids!
                  .where((l) => l.price >= price)
                  .fold<int>(0, (v, l) => v + l.quantity)
            : 0;
        final reading = PickDemand.read(
          sales,
          q?.stockFor(receivedAt, sharedMarketFreshness),
          bids,
        );
        return price == null ? null : reading;
      }

      void readDemand(Iterable<String> names) {
        for (final n in names) {
          final reading = demandFor(n, dailySales[n]!);
          if (reading != null) {
            readings[n] = reading;
          } else {
            readings.remove(n);
          }
        }
      }

      var previewingFile = false, livePublished = false;
      Map<String, PickDemand>? lastDailyDemand;
      List<num?> salesFor(SharedMarketKey key) {
        final local = history.salesWindow(key, 7, yesterday);
        if (PickDemand.dailyAverage(local) != null) return local;
        final recorded = file?.sales(key.itemId, yesterday);
        return recorded != null && PickDemand.dailyAverage(recorded) != null
            ? recorded
            : local;
      }

      var lastDailyRefined = false;
      Future<void> showDaily() async {
        final refine = useGithub || marketUnavailable;
        final data = file;
        if (data == null ||
            previewingFile ||
            token.isCancelled ||
            !mounted ||
            livePublished ||
            (!useGithub &&
                _dailyStamp == null &&
                picks.isNotEmpty &&
                settled)) {
          return;
        }
        previewingFile = true;
        try {
          final dated =
              <SharedMarketKey, ({OpportunityMarketItem item, DateTime at})>{};
          for (final k in listedKeys.values) {
            final q = data.items[k.itemId];
            if (q != null && q.bookIsFresh(now, dailySnapshotAge)) {
              dated[k] = (item: q, at: q.bookFetchedAt!);
            }
          }
          final demandAtDate = <String, PickDemand>{};
          for (final n in ordered) {
            final k = keys[n]!, row = dated[k];
            if (row == null) continue;
            final sales = salesFor(k);
            final value = demandFor(n, sales, row);
            if (value != null) demandAtDate[n] = value;
          }
          if (!useGithub && !demandAtDate.values.any((d) => d.limit > 0)) {
            return;
          }
          final last = lastDailyDemand;
          if (last != null &&
              (!refine || lastDailyRefined) &&
              last.length == demandAtDate.length &&
              demandAtDate.entries.every((e) {
                final prior = last[e.key];
                return prior != null &&
                    prior.perDay == e.value.perDay &&
                    prior.limit == e.value.limit &&
                    prior.stock == e.value.stock;
              })) {
            return;
          }
          lastDailyDemand = demandAtDate;
          lastDailyRefined = refine;
          final stamps = [for (final row in dated.values) row.at];
          final stamp = stamps.isEmpty
              ? null
              : stamps.reduce((a, b) => a.isBefore(b) ? a : b);
          void present(List<InventoryPick> items) {
            if (!mounted ||
                token.isCancelled ||
                livePublished ||
                (items.isEmpty && !useGithub)) {
              return;
            }
            if (useGithub) {
              partial =
                  demandAtDate.length < keys.length ||
                  dated.length < listedKeys.values.toSet().length;
              marketUnavailable = dated.isEmpty;
              if (stamp != null) _checkedAt[region] = stamp;
            }
            setState(() {
              picks = items;
              _decision = dailyDecision;
              demand = demandAtDate;
              _dailyStamp = stamp;
              _dailyByRegion[region] = data;
            });
          }

          if (useGithub && refine) showPhase('Comparing recipes…');
          final items = await calculate(
            dated: dated,
            demandOverride: demandAtDate,
            refine: refine,
          );
          checkScope();
          present(items);
        } finally {
          previewingFile = false;
        }
      }

      void shareRecentBooks() {
        final data = file;
        if (data == null || token.isCancelled) return;
        repo.shareDailyListings({
          for (final k in listedKeys.values)
            if (data.items[k.itemId] case final q?
                when q.bookIsFresh(now, sharedMarketFreshness))
              k: q,
        });
        for (final k in listedKeys.values) {
          observe(k);
        }
      }

      if (useGithub) {
        final data = await hosted;
        checkScope();
        if (data == null || data.items.isEmpty) {
          if (explicitGithub && mounted) {
            confirmMarketSnapshot(context, region, null);
          }
          marketUnavailable = true;
          partial = true;
          return;
        }
        await showDaily();
        checkScope();
        if (explicitGithub && mounted) {
          confirmMarketSnapshot(
            context,
            region,
            marketUnavailable ? null : data,
          );
        }
        return;
      }

      for (var worker = 0; worker < math.min(groups.length, 4); worker++) {
        unawaited(readGroups());
      }
      if (archiveReader != null) {
        for (var offset = 0; offset < holdings.length; offset += groupSize) {
          final group = holdings.skip(offset).take(groupSize).toSet();
          archiveReader
              .fetch(
                group,
                network,
                onBatch: acceptHoldings,
                onMissing: releaseHoldings,
              )
              .whenComplete(() => releaseHoldings(group))
              .ignore();
        }
      }

      final firstDaily = hosted.then((value) async {
        if (!mounted || token.isCancelled) return;
        file = value;
        shareRecentBooks();
        await showDaily();
      });
      firstDaily.ignore();
      final quotes = await repo.fetch(
        quoteKeys: listedKeys.values.toSet(),
        onItem: (receipt) {
          final key = receipt.key;
          if (!initialBooks.contains(key)) return;
          if (earlyBooks[key] case final book?) {
            repo.sharePickListings({key: book});
          }
          observe(key);
        },
        inBackground: () => !mounted || !widget.active,
        forceRefresh: manual,
        cancellationToken: network,
      );
      checkScope();
      noteFailure(quotes);
      incomplete = quotes.failures.isNotEmpty || quotes.rateLimited;
      for (final item in quotes.items.values) {
        final at = item.quoteFetchedAt;
        if (at != null && (_checkedAt[region]?.isAfter(at) != true)) {
          _checkedAt[region] = at;
        }
      }

      // A transport failure for one bulk request must not turn into hundreds
      // of single-item attempts against the same unavailable service. Missing
      // rows in a successful bulk response still use the normal book fallback.
      final unavailable = {
        for (final e in quotes.failures.entries)
          if (quotes.retryableFailures.contains(e.key) ||
              e.value.startsWith('Market returned ') ||
              e.value == 'Market unavailable' ||
              e.value == 'Market busy' ||
              e.value == 'Market pause could not be read')
            e.key.key,
      };
      if (unavailable.isNotEmpty &&
          unavailable.length == listedKeys.values.toSet().length &&
          listedKeys.keys.every((name) => market.priceFor(name) == null)) {
        marketUnavailable = true;
        partial = true;
        await firstDaily;
        await Future.wait(histories.map((c) => c.future));
        await showDaily();
        return;
      }
      shareRecentBooks();
      for (final key in listedKeys.values) {
        observe(key);
      }
      final priorCheck = !checkAll && !manual
          ? history.pickCheck(region, checkSignature, now)
          : null;
      final freshStamps = {
        if (priorCheck != null)
          for (final k in listedKeys.values)
            if (hasCurrentBook(k))
              'book/$k':
                  observed[k]!.item.bookFetchedAt!.millisecondsSinceEpoch,
      };
      if (priorCheck != null &&
          priorCheck['partial'] != 1 &&
          !incomplete &&
          ordered.every((n) => hasFullSales(keys[n]!)) &&
          priorCheck.entries
              .where((e) => e.key.startsWith('book/'))
              .every((e) => freshStamps[e.key] == e.value)) {
        await Future.wait(histories.map((c) => c.future));
        for (final n in ordered) {
          dailySales[n] = salesFor(keys[n]!);
        }
        readDemand(ordered);
        final saved = await calculate(remember: true, checkedOnly: true);
        checkScope();
        if (saved.isNotEmpty) {
          livePublished = true;
          _dailyStamp = null;
          picks = saved;
          _decision = liveDecision;
          demand = Map.of(readings);
          partial =
              priorCheck['partial'] == 1 || readings.length < candidates.length;
          moreListings = priorCheck['more'] == 1;
          firstExpiry = DateTime.fromMillisecondsSinceEpoch(
            priorCheck['expiresAt']!.toInt(),
            isUtc: true,
          );
          return;
        }
      }
      // Reachability from a single owned material alone can include recipes
      // with a completely unavailable second ingredient. Unknown market
      // quantities stay possible until checked, including grade-specific stock.
      late Set<String> available, supported;
      late PickSupplyCeiling supply;
      late PickInventoryCoverage coverage;
      var lastSupplyRevision = -1;
      final feasible = <PickFormula, bool>{};
      final formulaInputs = <PickFormula, Set<String>>{};
      void refreshSupply() {
        if (lastSupplyRevision == supplyRevision) return;
        lastSupplyRevision = supplyRevision;
        feasible.clear();
        formulaInputs.clear();
        available = <String>{...owned.keys};
        for (final n in priceNames) {
          if (vendorsByName[n] != null ||
              (listedKeys.containsKey(n) && market.stockFor(n) != 0)) {
            available.add(n);
          }
        }
        supported = {...owned.keys};
        var changed = true;
        while (changed) {
          changed = false;
          for (final e in relevant.entries) {
            if (supported.contains(e.key)) continue;
            for (final f in e.value) {
              if (!f.ingredients.every(
                (row) => row.keys.any(available.contains),
              )) {
                continue;
              }
              if (available.add(e.key)) changed = true;
              if (f.ingredients.any(
                (row) => row.keys.any(supported.contains),
              )) {
                supported.add(e.key);
                changed = true;
                break;
              }
            }
          }
        }

        supply = PickSupplyCeiling(relevant, (name) {
          if (vendorsByName[name] != null) return double.infinity;
          final item = observed[listedKeys[name]];
          final stock = item?.item.stockFor(item.at, sharedMarketFreshness);
          if (stock == null &&
              listedKeys.containsKey(name) &&
              item?.item.unlisted != true) {
            return double.infinity;
          }
          return (owned[name] ?? 0) + (stock ?? 0);
        });
        coverage = PickInventoryCoverage(owned, relevant, supply: supply);
      }

      bool canMake(PickFormula f) =>
          feasible.putIfAbsent(f, () => supply.runs(f) >= 1 - 1e-8);
      bool canUseInventory(String name) =>
          owned.containsKey(name) ||
          (relevant[name] ?? const <PickFormula>[]).any(
            (f) => canMake(f) && coverage.runs(f) > 0,
          );
      bool quotedSale(OpportunityMarketItem? q, DateTime at) =>
          q != null &&
          (q.bookIsFresh(at, sharedMarketFreshness) ||
              (q.quoteIsFresh(at, sharedMarketFreshness) &&
                  (q.stockFor(at, sharedMarketFreshness) ?? 0) > 0));

      double leastDirectCost(String name) {
        var low = vendorsByName[name] ?? double.infinity;
        final key = listedKeys[name];
        final reading = observed[key];
        final q = reading?.item;
        final at = reading?.at ?? now;
        if (owned.containsKey(name)) {
          final sale = recipeMarketUnitPrice(q, at, sharedMarketFreshness);
          if (quotedSale(q, at) && sale != null) {
            low = math.min(low, sale * rate);
          } else if (key != null && q?.unlisted != true) {
            return 0;
          }
        }
        if (key == null || q?.unlisted == true) return low;
        if (q != null && hasCurrentBook(key)) {
          for (final ask in q.asks!) {
            if (ask.quantity > 0 && ask.price > 0) {
              low = math.min(low, ask.price.toDouble());
            }
          }
        } else if (q?.stockFor(at, sharedMarketFreshness) != 0) {
          // No positive listing can cost less than one silver. Do not assume
          // an order is priced at, or even close to, the market base price.
          low = math.min(low, 1);
        }
        return low;
      }

      final requested = <SharedMarketKey>{};
      final directReads = <Future<void>>[];
      var paused = quotes.rateLimited;
      Set<SharedMarketKey> missingPickBooks(List<InventoryPick> proposals) => {
        for (final p in proposals)
          for (final n in [p.name, ...p.used.keys, ...p.marketBuy.keys])
            if (listedKeys[n] case final key?)
              if (!hasCurrentBook(key) &&
                  repo.cachedItem(key)?.unlisted != true)
                key,
      };

      void publish(List<InventoryPick> next) {
        if (_dailyStamp != null &&
            (moreListings || (incomplete && next.length < picks.length))) {
          return;
        }
        if (incomplete && readings.isEmpty && picks.isNotEmpty) return;
        setState(() {
          livePublished = true;
          _dailyStamp = null;
          picks = next;
          _decision = liveDecision;
          demand = Map.of(readings);
          partial = incomplete;
        });
      }

      final listingClock = Stopwatch()..start();
      var receivedBooks = 0;
      void listingProgress() {
        if (!mounted ||
            token.isCancelled ||
            checked != total ||
            receivedBooks >= requested.length) {
          return;
        }
        _resume?.cancel();
        final wait = repo.activeDispatchWait(region: region);
        final waiting = wait > const Duration(seconds: 1);
        _waitingUntil = waiting ? market.today.add(wait) : null;
        final progress = '$receivedBooks checked';
        if (waiting) {
          final at = _waitingUntil!.toLocal();
          String two(int n) => n.toString().padLeft(2, '0');
          showPhase(
            'Waiting for market · $progress · resumes at ${two(at.hour)}:${two(at.minute)}:${two(at.second)}',
          );
          _resume = Timer(
            wait + const Duration(milliseconds: 50),
            listingProgress,
          );
        } else {
          showPhase('Checking listings · $progress');
        }
      }

      Future<void> checkDirect(Iterable<SharedMarketKey> keys) {
        if (paused || network.isCancelled) return Future.value();
        final missing = {
          for (final k in keys)
            if (!requested.contains(k) &&
                !unavailable.contains(k) &&
                observed[k]?.item.unlisted != true &&
                !hasCurrentBook(k))
              k,
        };
        if (missing.isEmpty) return Future.value();
        requested.addAll(missing);
        var lastDone = 0;
        final fetch = repo
            .fetch(
              bookKeys: missing,
              inBackground: () => !mounted || !widget.active,
              forceRefresh: manual,
              cancellationToken: network,
              onRateLimited: () => paused = true,
              onItem: (receipt) {
                observe(receipt.key);
              },
              onProgress: (done, count) {
                receivedBooks += done - lastDone;
                lastDone = done;
                if (checked != total ||
                    token.isCancelled ||
                    receivedBooks >= requested.length) {
                  return;
                }
                if (done == 0 || receivedBooks % 8 == 0) {
                  listingProgress();
                } else if (_progressPulse?.isActive != true) {
                  _progressPulse = Timer(
                    const Duration(milliseconds: 200),
                    listingProgress,
                  );
                }
              },
            )
            .then((result) {
              checkScope();
              noteFailure(result);
              incomplete |= result.rateLimited || result.failures.isNotEmpty;
            });
        fetch.ignore();
        directReads.add(fetch);
        return fetch;
      }

      final triedPartner = <SharedMarketKey>{
        if (archiveReader != null) ...initialBooks,
      };
      final pendingPartner = <SharedMarketKey, Completer<void>>{};
      Future<void> checkListings(
        Iterable<SharedMarketKey> needed, {
        bool checkMismatches = false,
        bool directAfter = false,
      }) async {
        final archive = repo.pickListings;
        final missing = {
          for (final key in needed)
            if (!requested.contains(key) && !hasCurrentBook(key)) key,
        };
        if (network.isCancelled || archive == null || missing.isEmpty) return;
        // A second recipe can arrive while the first one's batch is in flight.
        // Join that receipt before deciding whether an individual read is needed.
        final shared = <Future<void>>[];
        for (final key in missing) {
          final receipt = openingReceipts[key] ?? pendingPartner[key];
          if (receipt != null) {
            shared.add(
              directAfter
                  ? receipt.future.then((_) => checkDirect([key]))
                  : receipt.future,
            );
          }
        }
        final candidates = {
          for (final key in missing)
            if (repo
                        .cachedItem(key)
                        ?.quoteIsFresh(market.today, sharedMarketFreshness) ==
                    true &&
                triedPartner.add(key))
              key,
        };
        if (candidates.isEmpty) {
          await Future.wait(shared);
          return;
        }
        for (final key in candidates) {
          pendingPartner[key] = Completer<void>();
        }
        void fetchMissing(Iterable<SharedMarketKey> keys) {
          if (network.isCancelled) return;
          if (directAfter) {
            unawaited(checkDirect(keys));
            return;
          }
          if (!checkMismatches) return;
          final room = math.max(0, 72 - requested.length);
          if (room > 0) {
            unawaited(
              checkDirect(keys.where((k) => !hasCurrentBook(k)).take(room)),
            );
          }
        }

        try {
          await archive.fetch(
            candidates,
            network,
            onMissing: (keys) {
              for (final key in keys) {
                pendingPartner.remove(key)?.complete();
              }
              if (directAfter) fetchMissing(keys);
            },
            onBatch: (batch) {
              checkScope();
              returnedPartner.addAll(batch.keys);
              repo.sharePickListings(batch);
              for (final key in batch.keys) {
                observe(key);
                pendingPartner.remove(key)?.complete();
              }
              fetchMissing(batch.keys);
            },
          );
        } finally {
          for (final key in candidates) {
            pendingPartner.remove(key)?.complete();
          }
        }
        await Future.wait(shared);
        checkScope();
      }

      // Nested steps can lose silver individually and still be needed for a
      // profitable finish. Only apply the profit test to the final product.
      Set<String> inputsOf(PickFormula formula) {
        final todo = <String>[], names = <String>{};
        void visit(PickFormula f) {
          for (final slot in f.ingredients) {
            for (final alt in slot.entries) {
              if (!available.contains(alt.key) ||
                  supply.units(alt.key) + 1e-8 < alt.value) {
                continue;
              }
              if (names.add(alt.key)) todo.add(alt.key);
            }
          }
        }

        visit(formula);
        while (todo.isNotEmpty) {
          final ingredient = todo.removeLast();
          for (final f in relevant[ingredient] ?? const <PickFormula>[]) {
            if (canMake(f)) visit(f);
          }
        }
        return names;
      }

      final leading = <SharedMarketKey>{};
      List<SharedMarketKey> requiredListings(Iterable<String> names) {
        refreshSupply();
        final costs = minimumCosts ??= PickCostFloor(relevant, leastDirectCost);
        final weights = <SharedMarketKey, int>{};
        final bottlenecks = <SharedMarketKey>{};
        void consider(String name, int priority) {
          final key = listedKeys[name];
          if (key == null ||
              unavailable.contains(key) ||
              hasCurrentBook(key) ||
              repo.cachedItem(key)?.unlisted == true) {
            return;
          }
          weights.update(key, (v) => v + priority, ifAbsent: () => priority);
        }

        for (final name in names) {
          final daily = PickDemand.dailyAverage(dailySales[name]!);
          if (daily == null ||
              daily < 1 ||
              !supported.contains(name) ||
              !canUseInventory(name)) {
            continue;
          }
          final key = keys[name]!;
          final receipt = observed[key];
          final q = receipt?.item;
          final at = receipt?.at ?? now;
          final stock = q?.stockFor(at, sharedMarketFreshness);
          final sale = recipeMarketUnitPrice(q, at, sharedMarketFreshness);
          final maxReturn = quotedSale(q, at) && sale != null
              ? sale * rate
              : double.infinity;
          final viable = [
            for (final f in relevant[name] ?? const <PickFormula>[])
              if (canMake(f) &&
                  coverage.runs(f) > 0 &&
                  !costs.exceeds(f, maxReturn))
                f,
          ];
          if (viable.isEmpty && !owned.containsKey(name)) continue;
          if (stock == null ||
              stock == 0 ||
              !q!.quoteIsFresh(at, sharedMarketFreshness) ||
              !coverage.demandCoversSupply(name, daily.floor() - stock)) {
            // Check saturated outputs after shared costs. Receipt of an expensive
            // ingredient can rule them out without a preorder lookup.
            consider(name, stock == null || stock == 0 ? 3 : 0);
          }
          final demand = readings[name];
          if (demand == null) continue;
          final room = demand.roomToCraft(owned[name] ?? 0);
          if (room == 0 ||
              !viable.any((f) => (f.output + 1e-9).floor() <= room)) {
            continue;
          }
          final inputs = <String>{};
          for (final f in viable) {
            // Another pick can consume this product as an ingredient. Once a
            // first craft fits, keep routes that could fit after that use.
            if ((f.output + 1e-9).floor() > demand.limit) continue;
            inputs.addAll(formulaInputs.putIfAbsent(f, () => inputsOf(f)));
            for (final slot in f.ingredients) {
              if (slot.length == 1) {
                final ingredient = slot.entries.single;
                final k = listedKeys[ingredient.key];
                if (k != null &&
                    (market.priceFor(ingredient.key) ?? 0) * ingredient.value >=
                        (sale ?? double.infinity) * rate * f.output * .3) {
                  bottlenecks.add(k);
                }
              }
            }
          }
          for (final alt in inputs) {
            if (market.stockFor(alt) != 0 ||
                (owned.containsKey(alt) &&
                    !quotedSale(
                      observed[listedKeys[alt]]?.item,
                      observed[listedKeys[alt]]?.at ?? now,
                    ))) {
              consider(alt, 1);
            }
          }
        }
        final ranked = weights.keys.toList()
          ..sort((a, b) {
            final lead =
                (leading.contains(b) ? 1 : 0) - (leading.contains(a) ? 1 : 0);
            if (lead != 0) return lead;
            final critical =
                (bottlenecks.contains(b) ? 1 : 0) -
                (bottlenecks.contains(a) ? 1 : 0);
            return critical != 0
                ? critical
                : weights[b]!.compareTo(weights[a]!);
          });
        return ranked;
      }

      // These are the most useful first receipts. Owned items can be sold
      // directly, or consumed as inputs whose sale value must be deducted.
      final heldBooks = <SharedMarketKey>{
        for (final n in owned.keys)
          if (listedKeys[n] case final key?)
            if (!unavailable.contains(key) &&
                repo.cachedItem(key)?.unlisted != true &&
                !hasCurrentBook(key))
              key,
      };
      final heldRead = () async {
        final first = heldBooks;
        await checkListings(first, directAfter: true);
        await checkDirect(first);
      }();
      heldRead.ignore();

      final earlyBatches = <Future<void>>[];
      var nextBatchAt = firstSize;
      Future<void>? seedRead;
      final readyGroups = Stream.fromFutures([
        for (var index = 0; index < groups.length; index++)
          histories[index].future.then((_) => groups[index]),
      ]);
      var completedGroups = 0;
      await for (final group in readyGroups) {
        checkScope();
        completedGroups++;
        if (completedGroups == groups.length) showDaily().ignore();
        for (final name in group) {
          dailySales[name] = salesFor(keys[name]!);
        }
        checked += group.length;
        readDemand(group);
        if (completedGroups == 1 ||
            completedGroups % 4 == 0 ||
            checked == total) {
          showPhase('Checking demand · $checked / $total');
        }
        // Feed newly eligible books to the bulk reader as demand arrives.
        // All phases share the same worker limit and per-scan deduplication.
        if (repo.pickListings != null &&
            checked < total &&
            checked >= nextBatchAt) {
          nextBatchAt = checked + historyBatchSize * 2;
          final candidates = requiredListings(dailySales.keys)
              .where((k) => !heldBooks.contains(k) && !triedPartner.contains(k))
              .take(128);
          final read = checkListings(candidates, checkMismatches: true);
          read.ignore();
          earlyBatches.add(read);
        }
        if (!settled &&
            widget.active &&
            heldBooks.isNotEmpty &&
            seedRead == null &&
            readings.length >= 16 &&
            readings.keys.any(relevant.containsKey)) {
          final partialDemand = Map.of(readings);
          seedRead = () async {
            final forecast = await calculate(
              scheduleOnly: true,
              demandOverride: partialDemand,
            );
            checkScope();
            final craftCandidates = forecast.where((p) => p.crafts > 0).take(6);
            final firstKeys = {
              for (final p in craftCandidates)
                for (final n in [p.name, ...p.marketBuy.keys, ...p.used.keys])
                  if (listedKeys[n] case final k?)
                    if (!heldBooks.contains(k) && !unavailable.contains(k)) k,
            };
            await checkListings(firstKeys, directAfter: true);
            await checkDirect(firstKeys);
          }();
          seedRead.ignore();
        }
      }
      earlyBatches.add(heldRead);
      if (seedRead != null) earlyBatches.add(seedRead);
      // The remaining bulk requests can start while early groups finish.
      checkScope();

      final tried = <SharedMarketKey>{};
      final waves = <Future<void>>{};
      var pricedLeaders = false;
      void prioritize(List<InventoryPick> forecast) {
        for (final pick in forecast.take(12)) {
          for (final name in [
            pick.name,
            ...pick.marketBuy.keys,
            ...pick.used.keys,
          ]) {
            if (listedKeys[name] case final key?) leading.add(key);
          }
        }
        pricedLeaders = true;
      }

      var swept = false;
      late List<InventoryPick> next;
      var recoveries = 0;
      var retryBatchAt = const Duration(minutes: 1);
      DateTime? usedRetryDate;
      // The dated board already identifies likely winners. Use it only to
      // order lookups. The final allocation still reads the current prices.
      Future<List<InventoryPick>> forecastListings() async {
        if (_dailyStamp != null) {
          final dated = [
            for (final p in picks)
              if ((readings[p.name]?.limit ?? 0) > 0) p,
          ];
          if (dated.isNotEmpty) return dated;
        }
        return calculate(scheduleOnly: true);
      }

      while (true) {
        checkScope();
        readDemand(ordered);
        final necessary = requiredListings(ordered);
        final remaining = necessary
            .where((k) => !tried.contains(k) && !requested.contains(k))
            .toList();
        // When a batch service temporarily fails, hundreds of individual
        // reads can outlast its cooldown. Give the unresolved groups another
        // chance while the publisher queue continues. Never retry mismatched
        // rows or challenge an access denial.
        final partner = repo.pickListings;
        final retryDate = partner?.advertisedRetrySince(now);
        final serviceRetry = retryDate != null && retryDate != usedRetryDate;
        if (swept &&
            !paused &&
            partner != null &&
            recoveries < 2 &&
            (listingClock.elapsed >= retryBatchAt || serviceRetry) &&
            partner.canRetrySince(now)) {
          final retry = remaining
              .where(
                (key) =>
                    triedPartner.contains(key) &&
                    !pendingPartner.containsKey(key) &&
                    !returnedPartner.contains(key),
              )
              .toSet();
          if (retry.length >= 32) {
            recoveries++;
            usedRetryDate = retryDate;
            retryBatchAt = listingClock.elapsed + const Duration(minutes: 2);
            triedPartner.removeAll(retry);
            final recovery = checkListings(retry);
            recovery.ignore();
            earlyBatches.add(recovery);
          }
        }
        if (remaining.isEmpty || paused) {
          if (waves.isNotEmpty) {
            await Future.any(waves);
            continue;
          }
          if (earlyBatches.isNotEmpty) {
            await Future.wait(earlyBatches);
            earlyBatches.clear();
            await Future.wait(directReads);
            continue;
          }
          incomplete |= necessary.isNotEmpty;
          showPhase('Comparing recipes…');
          final proposals = await calculate(remember: true);
          checkScope();
          final unverified = missingPickBooks(proposals);
          if (unverified.isEmpty) {
            next = proposals;
          } else {
            final finalists = unverified
                .where(
                  (k) => !requested.contains(k) && !unavailable.contains(k),
                )
                .toSet();
            if (!paused && finalists.isNotEmpty) {
              await checkListings(finalists);
              await checkDirect(finalists);
              continue;
            }
            incomplete = true;
            next = await calculate(remember: true, checkedOnly: true);
          }
          break;
        }
        if (!pricedLeaders &&
            !settled &&
            remaining.length > 32 &&
            (swept || repo.pickListings == null)) {
          final estimate = await forecastListings();
          checkScope();
          prioritize(estimate);
          continue;
        }
        // The public feed can verify many books in one response. Keep its
        // workers occupied while the publisher checks priority mismatches.
        // On an outage the individual fallback still reassesses costs in waves.
        if (!swept && repo.pickListings != null && remaining.length > 48) {
          swept = true;
          showPhase('Checking listings…');
          final sweep = checkListings(remaining, checkMismatches: true);
          sweep.ignore();
          // A product can clear the demand test without a book, yet the
          // finished plan still needs its exact sale price. Get these tiers
          // alongside the ingredients. Only confirmed picks use the results.
          final forecast = await forecastListings();
          checkScope();
          prioritize(forecast);
          final finalists = missingPickBooks(
            forecast,
          ).where((key) => !triedPartner.contains(key)).take(32);
          final extra = checkListings(finalists);
          await Future.wait([sweep, extra]);
          await Future.wait(earlyBatches);
          earlyBatches.clear();
          if (directReads.isNotEmpty) await Future.wait(directReads);
          checkScope();
          continue;
        }
        if (earlyBatches.isNotEmpty) {
          await Future.wait(earlyBatches);
          earlyBatches.clear();
          await Future.wait(directReads);
          continue;
        }
        // Continue using available connections when one book has a long
        // response time. Keep the next decisions close to incoming prices:
        // at most two small groups can be awaiting receipts at a time.
        for (
          var offset = 0;
          offset < remaining.length && waves.length < 2;
          offset += 12
        ) {
          final wave = remaining.skip(offset).take(12).toSet();
          tried.addAll(wave);
          showPhase('Checking listings…');
          late final Future<void> run;
          run = () async {
            await checkListings(wave, directAfter: true);
            await checkDirect(wave);
            checkScope();
          }().whenComplete(() => waves.remove(run));
          run.ignore();
          waves.add(run);
        }
        // A publisher wave may be waiting a full minute for its next slot.
        // Wake at an explicit service retry time even if no book arrives.
        final delay = retryDate?.difference(DateTime.now().toUtc());
        if (swept &&
            recoveries < 2 &&
            serviceRetry &&
            remaining.length >= 32 &&
            delay != null &&
            delay > Duration.zero) {
          final wake = Completer<void>();
          final timer = Timer(delay, wake.complete);
          try {
            await Future.any([...waves, wake.future, network.whenCancelled]);
          } finally {
            timer.cancel();
          }
        } else {
          await Future.any(waves);
        }
      }
      _resume?.cancel();
      _progressPulse?.cancel();
      _waitingUntil = null;
      checkScope();
      incomplete |= readings.length < candidates.length;
      for (final reading in observed.values) {
        for (final stamp in [
          reading.item.quoteFetchedAt,
          reading.item.bookFetchedAt,
        ]) {
          if (stamp == null || stamp.isAfter(reading.at)) continue;
          final expires = stamp.add(
            sharedMarketFreshness + const Duration(milliseconds: 1),
          );
          if (expires.isAfter(reading.at) &&
              (firstExpiry == null || expires.isBefore(firstExpiry))) {
            firstExpiry = expires;
          }
        }
      }
      if (next.isNotEmpty &&
          firstExpiry != null &&
          !retryMissing &&
          !quotes.rateLimited &&
          quotes.failures.isEmpty &&
          ordered.every((n) => hasFullSales(keys[n]!))) {
        final usedBooks = <SharedMarketKey, DateTime>{
          for (final p in next)
            for (final n in [p.name, ...p.used.keys, ...p.marketBuy.keys])
              if (listedKeys[n] case final k?)
                if (hasCurrentBook(k)) k: observed[k]!.item.bookFetchedAt!,
        };
        if (usedBooks.isNotEmpty) {
          history.rememberPickCheck(
            region,
            checkSignature,
            now,
            firstExpiry,
            moreListings,
            usedBooks,
            partial: incomplete,
          );
        }
      }
      publish(next);
    } on MarketFetchCancelledException {
      return;
    } catch (_) {
      if (!token.isCancelled) {
        partial = true;
        moreListings = !_usingGithub && !checkAll;
        if (explicitGithub && mounted) {
          confirmMarketSnapshot(context, region, null);
        }
      }
    } finally {
      connection.close();
      unawaited(history.save());
      if (mounted && !token.isCancelled) {
        setState(() {
          _resume?.cancel();
          _progressPulse?.cancel();
          _waitingUntil = null;
          busy = false;
          settled = true;
          final now = market.today;
          if (retryMissing && !protected) {
            final delay = _retryDelay[region] ?? const Duration(seconds: 1);
            final due = now.add(delay);
            _retryAt[region] = retryAfter != null && retryAfter!.isAfter(due)
                ? retryAfter!
                : due;
            _retryDelay[region] = Duration(
              seconds: math.min(900, math.max(30, delay.inSeconds * 2)),
            );
          } else {
            _retryAt.remove(region);
            _retryDelay.remove(region);
          }
          final due = firstExpiry ?? now.add(sharedMarketFreshness);
          if (savedFile == null) {
            _deadlines[region] = due.isAfter(now)
                ? due
                : now.add(const Duration(seconds: 1));
          }
          if (!checkAll &&
              moreListings &&
              !marketUnavailable &&
              !emptyInventory) {
            _queue(source: MarketRefreshSource.live, checkAll: true);
          } else {
            _remember(region);
            _scheduleRetry();
          }
        });
      }
      scan.cancel();
    }
  }

  ({String name, bool craft})? selected;
  final folded = <_PickSection>{};
  bool helpOpen = false;

  Color accent(bool craft) => market._artworkAccent(craft);

  Widget _card(InventoryPick pick, bool open) {
    final craft = pick.crafts > 0;
    final colors = market.spec.palette;
    final tint = accent(craft);
    final key = (name: pick.name, craft: craft);
    final outline = BorderRadius.circular(10);
    final fill = Color.alphaBlend(
      tint.withAlpha(open ? 36 : 13),
      colors.surfaceInset,
    );
    final quantity = formatQuantity(pick.units.toDouble());
    final reading = _displayed!.demand[pick.name]!;
    return market.itemSources(
      pick.name,
      craft ? 'craft-pick' : 'sell-pick',
      Material(
        key: PageStorageKey('pick-${craft ? "craft" : "sell"}-${pick.name}'),
        color: fill,
        borderRadius: outline,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          expanded: open,
          button: true,
          child: InkWell(
            onTap: () => setState(() => selected = open ? null : key),
            hoverColor: tint.withAlpha(15),
            focusColor: tint.withAlpha(28),
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: outline,
                border: Border.all(color: tint.withAlpha(open ? 165 : 56)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    bottom: 0,
                    width: 72,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [tint.withAlpha(40), tint.withAlpha(12)],
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: Center(child: market.art(pick.name, 52)),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(13, 12, 11, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: market.itemLabel(
                                      pick.name,
                                      Text(
                                        pick.name,
                                        style: market.body.copyWith(
                                          fontSize: 16,
                                          height: 1.15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(
                                    open
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                    size: 16,
                                    color: open ? tint : colors.textMuted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Wrap(
                                spacing: 9,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    pick.keptForCrafts > 0
                                        ? 'Sell ×$quantity'
                                        : '×$quantity',
                                    style: market.meta.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${compact(reading.perDay)} sold a day',
                                    style: market.meta,
                                  ),
                                ],
                              ),
                              if (pick.keptForCrafts > 0)
                                Text(
                                  'Keep ${formatQuantity(pick.keptForCrafts)} for crafting',
                                  style: market.meta,
                                ),
                              const SizedBox(height: 8),
                              OpportunitySilverAmount(
                                value: pick.silver,
                                showIcon: true,
                                showPlus: craft,
                                style: market.body.copyWith(
                                  color: craft ? market.salesInk : colors.text,
                                  fontSize: 22,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (craft)
                                Text(
                                  'over selling your materials',
                                  style: market.meta,
                                ),
                              const SizedBox(height: 7),
                              _pickMarketTags(pick.name),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pickMarketTags(String name) {
    final item = _displayed?.tags[name];
    return MarketCountBadges(
      stock: item?.stock,
      preorders: item?.orders,
      showMarket: market.hasMarketSource(name),
      compactNumbers: true,
    );
  }

  List<Widget> _detailTags(String name) => [
    InventoryCountBadge(
      owned: (_displayed?.inventory ?? _observedInventory)[name] ?? 0,
      density: MarketBadgeDensity.compact,
    ),
    if (market.hasMarketSource(name)) _pickMarketTags(name),
  ];

  Widget _materials(String label, Map<String, double> amounts) {
    return Padding(
      padding: const EdgeInsets.only(top: 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: market.sectionTitle),
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              for (final e in amounts.entries)
                market.detailIngredient(
                  name: e.key,
                  quantity: formatQuantity(e.value),
                  surface: 'pick-material-$label',
                  icon: market.art(e.key, 42),
                  badges: _detailTags(e.key),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _details(InventoryPick pick) {
    final craft = pick.crafts > 0;
    final colors = market.spec.palette;
    final tint = accent(craft);
    TableRow amount(String label, double value, {bool gain = false}) {
      final padding = EdgeInsets.only(top: gain ? 11 : 5, bottom: 3);
      return TableRow(
        children: [
          Padding(
            padding: padding + const EdgeInsets.only(right: 20),
            child: Text(
              label,
              style: gain
                  ? market.body.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    )
                  : market.meta.copyWith(fontSize: 14),
            ),
          ),
          Padding(
            padding: padding,
            child: Align(
              alignment: Alignment.centerRight,
              child: OpportunitySilverAmount(
                value: value,
                showIcon: true,
                showPlus: gain,
                style: market.body.copyWith(
                  fontSize: gain ? 22 : 17,
                  fontWeight: FontWeight.w600,
                  color: gain ? market.salesInk : colors.text,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      key: const ValueKey('market-pick-details'),
      padding: const EdgeInsets.fromLTRB(19, 16, 19, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(tint.withAlpha(30), colors.surface),
            colors.surfaceInset,
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withAlpha(88)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              market.itemSources(
                pick.name,
                'pick-detail',
                market.art(pick.name, 64),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    market.itemLabel(
                      pick.name,
                      Text(pick.name, style: market.detailTitle),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      craft && pick.crafts != pick.units
                          ? '${formatQuantity(pick.crafts.toDouble())} ${pick.crafts == 1 ? "craft" : "crafts"} · ≈${formatQuantity(pick.units.toDouble())} to sell'
                          : '${craft ? "Craft" : "Sell"} ×${formatQuantity(pick.units.toDouble())}',
                      style: market.meta.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: _detailTags(pick.name),
                    ),
                  ],
                ),
              ),
              QuietIconButton(
                tooltip: 'Close details',
                onPressed: () => setState(() => selected = null),
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close, size: 17),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Table(
            columnWidths: const {
              0: IntrinsicColumnWidth(),
              1: IntrinsicColumnWidth(),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              amount(
                'Sale after tax',
                pick.silver + pick.cost + pick.materialValue,
              ),
              if (craft) ...[
                amount('Your materials', -pick.materialValue),
                amount('To buy', -pick.cost),
                amount('Extra silver', pick.silver, gain: true),
              ],
            ],
          ),
          if (craft) ...[
            _materials('Use', pick.used),
            if (pick.marketBuy.isNotEmpty)
              _materials('Buy on market', pick.marketBuy),
            if (pick.buy.isNotEmpty) _materials('Buy from NPC', pick.buy),
            if (pick.intermediates.isNotEmpty)
              ExpansionTile(
                key: PageStorageKey('pick-steps-${pick.name}'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 6),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: Text('Crafting steps', style: market.sectionTitle),
                children: [
                  for (final e in pick.intermediates.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: market.detailIngredient(
                        name: e.key,
                        quantity: formatQuantity(e.value.units.toDouble()),
                        surface: 'pick-step',
                        icon: market.art(e.key, 42),
                        badges: const [],
                      ),
                    ),
                  market.detailIngredient(
                    name: pick.name,
                    quantity: formatQuantity(pick.units.toDouble()),
                    surface: 'pick-step-result',
                    icon: market.art(pick.name, 42),
                    badges: const [],
                  ),
                  if (pick.saving case final saving?)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Making ${pick.intermediates.length == 1 && saving.name.endsWith('Reagent') ? 'the reagent' : saving.name} saves ${formatQuantity(saving.silver.roundToDouble())} silver compared with buying it.',
                        style: market.meta,
                      ),
                    ),
                ],
              ),
          ] else ...[
            _materials('In inventory', {
              pick.name:
                  _displayed?.inventory[pick.name] ??
                  market.ownedFor(pick.name),
            }),
            if (pick.keptForCrafts > 0)
              _materials('Keep for crafting', {pick.name: pick.keptForCrafts}),
          ],
        ],
      ),
    );
  }

  List<Widget> _section(
    _PickSection section,
    List<InventoryPick> rows,
    double width, {
    required bool inline,
  }) {
    final label = section.label;
    final craft = section == _PickSection.craft;
    final hide = folded.contains(section);
    final tint = accent(craft);
    final columns = math.min(
      rows.length,
      math.max(1, ((width + 12) / 320).floor()),
    );
    final cardWidth = math.min(414.0, (width - 12 * (columns - 1)) / columns);
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              expanded: !hide,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() {
                  if (!folded.remove(section)) folded.add(section);
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (craft)
                        AppVectorGlyph('processing', size: 21, color: tint)
                      else
                        AvailabilityGameIcon(
                          artwork: AvailabilityArtwork.stock,
                          size: 21,
                          color: tint,
                        ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          label,
                          style: market.sectionTitle.copyWith(
                            fontSize: 24,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        hide ? Icons.expand_more : Icons.expand_less,
                        size: 17,
                        color: market.spec.palette.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!hide && craft) const SizedBox(height: 10),
            if (!hide && !craft)
              Padding(
                padding: const EdgeInsets.only(top: 1, bottom: 13),
                child: Text('Sale after tax.', style: market.meta),
              ),
          ],
        ),
      ),
      if (!hide)
        SliverList.builder(
          itemCount: (rows.length + columns - 1) ~/ columns,
          itemBuilder: (context, row) {
            final start = row * columns;
            return Padding(
              padding: EdgeInsets.only(top: row == 0 ? 0 : 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (
                    var i = start;
                    i < math.min(start + columns, rows.length);
                    i++
                  ) ...[
                    if (i != start) const SizedBox(width: 12),
                    SizedBox(
                      width: cardWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _card(
                            rows[i],
                            selected == (name: rows[i].name, craft: craft),
                          ),
                          if (inline &&
                              selected == (name: rows[i].name, craft: craft))
                            Padding(
                              padding: const EdgeInsets.only(top: 7),
                              child: _details(rows[i]),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
    ];
  }

  Widget _animationSettings(MarketLoadingSpirit selectedSpirit) {
    final app = market.widget.app;
    final spec = market.spec;
    final motion = spec.isWater
        ? app.waterMotion.value.forTheme(spec.id)
        : null;
    final selected = motion == null
        ? selectedSpirit
        : MarketLoadingSpirit.fromName(motion.loader);
    return MenuAnchor(
      controller: _spiritMenu,
      alignmentOffset: const Offset(0, 5),
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 4),
        ),
        backgroundColor: WidgetStatePropertyAll(
          market.spec.palette.surfaceInset,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(color: market.spec.palette.trim),
          ),
        ),
      ),
      builder: (_, controller, _) => QuietIconButton(
        tooltip: 'Loading animation',
        icon: const Icon(Icons.settings_outlined, size: 19),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text('Loading animation', style: market.small),
        ),
        for (final spirit in <MarketLoadingSpirit?>[
          if (motion != null) null,
          ...MarketLoadingSpirit.values,
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: motion == null ? 145 : 183,
                child: Semantics(
                  selected: spirit == selected,
                  child: MenuItemButton(
                    leadingIcon: SizedBox.square(
                      dimension: 18,
                      child: spirit == selected
                          ? const Icon(Icons.check_rounded, size: 17)
                          : null,
                    ),
                    onPressed: () {
                      if (spirit == selected) return;
                      if (motion != null) {
                        app.setWaterMotion(
                          spec.id,
                          motion.copyWith(loader: spirit?.name ?? 'theme'),
                        );
                        return;
                      }
                      if (spirit == null) return;
                      app.updateDocument(
                        (document) =>
                            document.copyWith(marketLoadingSpirit: spirit),
                        immediate: true,
                      );
                    },
                    child: Text(
                      spirit?.label ?? spec.displayName,
                      style: market.body,
                    ),
                  ),
                ),
              ),
              QuietIconButton(
                tooltip: 'Preview ${spirit?.label ?? spec.displayName}',
                icon: const Icon(Icons.play_arrow_rounded, size: 19),
                onPressed: () {
                  _spiritMenu.close();
                  _previewSpirit(spirit);
                },
              ),
            ],
          ),
      ],
    );
  }

  void _previewSpirit(MarketLoadingSpirit? spirit) {
    final spec = market.spec;
    final titleStyle = market.sectionTitle;
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: spec.palette.surfaceInset,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: spec.palette.trim),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        spirit?.label ?? spec.displayName,
                        style: titleStyle,
                      ),
                    ),
                    QuietIconButton(
                      tooltip: 'Close preview',
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: AspectRatio(
                  aspectRatio: MarketSpiritScene.size.aspectRatio,
                  child: MarketSpiritScene(
                    spirit: spirit ?? MarketLoadingSpirit.defaultValue,
                    preview: true,
                    waterPreview: spirit == null ? spec : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loadingPlan() {
    return LayoutBuilder(
      key: const ValueKey('market-picks-loading'),
      builder: (context, box) {
        final aspect = MarketSpiritScene.size.aspectRatio;
        final width = math.min(
          box.maxWidth,
          math.max(0.0, box.maxHeight - 60) * aspect,
        );
        return Align(
          alignment: const Alignment(0, -.22),
          child: Semantics(
            liveRegion: true,
            label: phase,
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (width > 0)
                      SizedBox(
                        width: width,
                        height: width / aspect,
                        child: ValueListenableBuilder<MarketLoadingSpirit>(
                          valueListenable:
                              market.widget.app.marketLoadingSpirit,
                          builder: (_, spirit, _) => MarketSpiritScene(
                            spirit: spirit,
                            openingFrame: spirit == MarketLoadingSpirit.smoke
                                ? const AssetImage(
                                    'assets/scenes/market-smoke-opening.webp',
                                  )
                                : null,
                          ),
                        ),
                      ),
                    const SizedBox(height: 15),
                    Text(
                      phase,
                      style: market.body.copyWith(
                        color: market.spec.palette.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active && !(_trial && _recommendations)) {
      return const SizedBox.shrink();
    }
    if (_recommendations) {
      final inputs = _trial ? (_trialPriceInputs(market), widget.active) : null;
      if (_trial && _preview != null && inputs == _previewInputs) {
        return _preview!;
      }
      _previewInputs = inputs;
      return _preview = _IncomePreview(
        active: widget.active,
        market: market,
        art: market.trialArt,
        showInventory: () => setState(() => _recommendations = false),
      );
    }
    final sections = {
      for (final section in _PickSection.values) section: <InventoryPick>[],
    };
    final visible = _displayed?.picks ?? const <InventoryPick>[];
    final loading = busy && (_manualRecalculation || visible.isEmpty);
    for (final pick in visible) {
      sections[_PickSection.of(pick)]!.add(pick);
    }
    sections.removeWhere((_, rows) => rows.isEmpty);
    final active = visible.where((p) {
      final crafting = p.crafts > 0;
      return !folded.contains(_PickSection.of(p)) &&
          selected == (name: p.name, craft: crafting);
    }).firstOrNull;
    final stamp = _dailyStamp?.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final retry = _retryAt[market.region]?.toLocal();
    final retryText = !busy && retry != null
        ? 'Retry at ${two(retry.hour)}:${two(retry.minute)}'
        : null;
    final emptyMessage = visible.isNotEmpty || busy
        ? null
        : emptyInventory
        ? 'Add items to your inventory to see picks.'
        : marketUnavailable
        ? (_usingGithub
              ? 'Shared prices unavailable · Check live market'
              : 'Market unavailable. Try refreshing in a moment.')
        : partial
        ? 'No confirmed picks yet. Some market data is missing.'
        : 'No picks with enough demand today.';
    final status = busy
        ? phase
        : _usingGithub && marketUnavailable
        ? 'Shared prices unavailable · Check live market'
        : _usingGithub && stamp != null
        ? 'GitHub prices · ${two(stamp.day)}.${two(stamp.month)}. ${two(stamp.hour)}:${two(stamp.minute)}${partial ? ' · Partial coverage' : ''}'
        : stamp != null
        ? 'GitHub prices · ${two(stamp.day)}.${two(stamp.month)}. ${two(stamp.hour)}:${two(stamp.minute)} · ${busy ? 'checking live' : retryText ?? 'live data incomplete'}'
        : retryText != null
        ? 'Missing listings · $retryText'
        : emptyMessage != null
        ? null
        : marketUnavailable
        ? 'Market unavailable. Showing your last picks.'
        : partial
        ? 'Some items have too little market data.'
        : null;
    return LayoutBuilder(
      builder: (_, box) {
        final inset = box.maxWidth < 650 ? 18.0 : 30.0;
        final width = math.min(1550.0, box.maxWidth - 2 * inset);
        final dock = active != null && width >= 940;
        final detailWidth = (width * .35).clamp(355.0, 470.0);
        final listWidth = width - (dock ? detailWidth + 22 : 0.0);
        final controls = Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            ValueListenableBuilder<MarketLoadingSpirit>(
              valueListenable: market.widget.app.marketLoadingSpirit,
              builder: (_, spirit, _) => market.spec.isWater
                  ? ListenableBuilder(
                      listenable: market.widget.app.waterMotion,
                      builder: (_, _) => _animationSettings(spirit),
                    )
                  : _animationSettings(spirit),
            ),
            market.regionSwitch,
            MarketRefreshMenu(
              key: const ValueKey('market-picks-refresh'),
              onRecalculate: () {
                if (mounted && !busy && _displayed?.decision != null) {
                  setState(() => _queue(recalculate: true));
                }
              },
              recalculateEnabled:
                  !busy && _displayed?.decision != null && !emptyInventory,
              snapshotTime: () => market.dailyFeed.snapshotTime(
                market.region,
                inUse: _usingGithub && _dailyStamp != null
                    ? _dailyByRegion[market.region]
                    : null,
              ),
              tooltip: [
                marketReadingTooltip(
                  busy
                      ? (_waitingUntil == null
                            ? 'Checking picks'
                            : 'Waiting for market')
                      : 'Refresh picks',
                  _checkedAt[market.region],
                ),
                ?status,
              ].join('\n'),
              onSelected: (source) => setState(() => _queue(source: source)),
              icon: busy && _waitingUntil != null
                  ? const Icon(Icons.schedule_rounded, size: 20)
                  : busy
                  ? RepaintBoundary(
                      child: SizedBox.square(
                        dimension: 17,
                        child: CircularProgressIndicator(
                          key: const ValueKey('market-picks-busy'),
                          semanticsLabel: phase,
                          strokeWidth: 2,
                          strokeCap: StrokeCap.round,
                          color: market.spec.palette.primary.withAlpha(195),
                          backgroundColor: market.spec.palette.trim.withAlpha(
                            65,
                          ),
                          value: MediaQuery.disableAnimationsOf(context)
                              ? .72
                              : null,
                        ),
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, size: 20),
            ),
          ],
        );
        final title = Text(
          'Market picks',
          style: market.spec.typography.section.smallCapsHeading.copyWith(
            fontSize: 42,
            height: 1.1,
          ),
        );
        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_showImperial)
              _Desk(market.spec, market._itemArtwork).action(
                Icons.arrow_back,
                'Recommendations',
                () => setState(() => _recommendations = true),
              ),
            if (width >= 670)
              Row(
                children: [
                  Expanded(child: title),
                  controls,
                ],
              )
            else
              Wrap(
                spacing: 16,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [title, controls],
              ),
            const SizedBox(height: 16),
          ],
        );
        final footer = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!emptyInventory) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => setState(() => helpOpen = !helpOpen),
                icon: Icon(
                  helpOpen ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                ),
                label: const Text('How picks work'),
              ),
            ],
            if (helpOpen && !emptyInventory)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 530),
                  child: Text(
                    'Picks share your inventory and aim for one day of sales. Refresh to check new prices. Crafting gains include market tax and the cost of missing supplies. NPC-only items use their shop price. Listings from Arsha can be up to 30 minutes old. Conflicting stock is checked against the Central Market. Yields and prices are estimates. Crafting time is excluded.',
                    style: market.body,
                  ),
                ),
              ),
          ],
        );
        // Only the cards scroll on wide windows, so a pick further down still
        // opens its breakdown in view. Short windows can scroll the header too.
        final pinHeader = box.maxHeight >= 510 && width >= 510;
        final page = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: listWidth,
              child: CustomScrollView(
                key: const PageStorageKey('market-picks-grid'),
                primary: false,
                slivers: [
                  if (!pinHeader) SliverToBoxAdapter(child: header),
                  if (emptyMessage != null)
                    SliverToBoxAdapter(
                      child: Text(emptyMessage, style: market.body),
                    ),
                  for (final entry in sections.entries) ...[
                    if (entry.key != sections.keys.first)
                      const SliverToBoxAdapter(child: SizedBox(height: 23)),
                    ..._section(
                      entry.key,
                      entry.value,
                      listWidth,
                      inline: !dock,
                    ),
                  ],
                  SliverToBoxAdapter(child: footer),
                  const SliverToBoxAdapter(child: SizedBox(height: 28)),
                ],
              ),
            ),
            if (dock) ...[
              const SizedBox(width: 22),
              SizedBox(
                width: detailWidth,
                child: SingleChildScrollView(
                  key: ValueKey(('market-pick-detail-scroll', selected)),
                  primary: false,
                  padding: const EdgeInsets.only(bottom: 28),
                  child: _details(active),
                ),
              ),
            ],
          ],
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            box.maxHeight < 510 ? 12 : 36,
            inset,
            0,
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (pinHeader || loading) header,
                  Expanded(child: loading ? _loadingPlan() : page),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
