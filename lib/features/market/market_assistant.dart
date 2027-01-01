part of 'market_workspace.dart';

extension _GuideSourceLabel on ProfitGuideSource {
  String get label => switch (this) {
    ProfitGuideSource.any => 'Any',
    ProfitGuideSource.buy => _Supply.stock.label,
    ProfitGuideSource.gather => 'Gather',
  };
  IconData get icon => switch (this) {
    ProfitGuideSource.any => Icons.auto_awesome_outlined,
    ProfitGuideSource.buy => _Supply.stock.icon,
    ProfitGuideSource.gather => Icons.grass_rounded,
  };
}

ProfitGuideInput _guideInput(
  _TrialPrices prices,
  Set<String> gatherable,
  Set<String> excluded,
  ProfitGuideSource source,
  String? startItem,
  int amount,
) {
  final m = prices.market;
  final catalog = <String, ProfitGuideRecipe>{};
  final materials = <String>{};
  for (final entry in m.recipes.entries) {
    final name = entry.key;
    final id = m.ids[name] ?? entry.value.recipe.marketId;
    final number = int.tryParse(id ?? '') ?? 0;
    if ((number >= 15801 && number <= 15818) ||
        m.widget.app.plannerRules.legacyUnavailableItems.contains(name) ||
        isTemporarilyArchivedItem(name, itemId: id)) {
      continue;
    }
    final yieldRate = prices.expected(name);
    if (!yieldRate.isFinite || yieldRate < 1) continue;
    final slots = prices.slots(name);
    if (slots.isEmpty || slots.any((s) => s.isEmpty)) continue;
    catalog[name] = ProfitGuideRecipe(
      slots: slots,
      yieldRate: yieldRate,
      method: m.methodFor(name),
    );
    for (final slot in slots) {
      materials.addAll(slot.keys);
    }
  }
  return ProfitGuideInput(
    catalog: catalog,
    ids: Map.of(m.ids),
    vendors: {
      for (final name in materials)
        if (m.vendorPrice(name) case final price?) name: price.ceil(),
    },
    books: prices.books,
    rate: prices.rate,
    gatherable: gatherable,
    excluded: excluded,
    source: source,
    depth: 4,
    startItem: startItem,
    amount: amount,
  );
}

// A frozen quote contains only the levels for the selected route. Even when
// the feed changes there is one consistent set of quantities, costs and bids.
class _GuideQuote {
  const _GuideQuote(
    this.plan,
    this.region,
    this.at,
    this.rate,
    this.depth,
    this.prices,
    this.buyerRisk,
  );
  factory _GuideQuote.of(
    ProfitGuidePlan p,
    ProfitGuideInput data,
    String region,
    DateTime at,
    GuideSalePrices prices,
  ) {
    final depth = <String, dynamic>{};
    void keep(String name, int amount, bool sale) {
      final book = data.books[data.ids[name]] as List?;
      if (book == null) return;
      final levels = book[sale ? 1 : 0] as List;
      final tiers = <List<int>>[];
      for (final List row in levels) {
        final qty = math.min(row[1] as int, amount);
        if (qty > 0) tiers.add([row[0] as int, qty]);
        amount -= qty;
        if (amount <= 0) break;
      }
      depth[name] = [_available(book[0]), _available(book[1]), tiers];
    }

    for (final b in p.buys) {
      if (!b.npc) keep(b.name, b.quantity, false);
    }
    keep(p.name, p.sold, true);
    if (p.holding case final h? when h.sold > 0) keep(h.name, h.sold, true);
    final book = data.books[data.ids[p.name]] as List?;
    final bids = book?[1] as List<List<int>>?;
    return _GuideQuote(
      p,
      region,
      at,
      data.rate,
      depth,
      prices,
      bids == null ? null : GuideBuyerRisk.replay(bids, p.sold),
    );
  }
  final ProfitGuidePlan plan;
  final String region;
  final DateTime at;
  final int rate;
  final Map<String, dynamic> depth;
  final GuideSalePrices prices;
  final GuideBuyerRisk? buyerRisk;
  // Only levels actually consumed by this plan, including restored quotes
  // whose lists were deserialized as List<dynamic>.
  List<({int price, int count})> get saleOrders {
    final book = depth[plan.name];
    if (book is! List || book.length < 3 || book[2] is! List) return const [];
    return [
      for (final level in book[2] as List)
        if (level case [
          final int price,
          final int count,
        ] when price > 0 && count > 0)
          (price: price, count: count),
    ];
  }

  Map<String, dynamic> toJson() => {
    'route': plan.toJson(),
    'region': region,
    'at': at.toIso8601String(),
    'rate': rate,
    'depth': depth,
    'salePrices': prices.toJson(),
    'buyerRisk': ?buyerRisk?.toJson(),
  };
  static _GuideQuote? read(Map<String, dynamic>? raw) {
    if (raw == null) return null;
    try {
      final p = ProfitGuidePlan.fromJson(raw['route']);
      if ((p.direct && p.holding == null) || p.sold < 1) return null;
      return _GuideQuote(
        p,
        raw['region'],
        DateTime.parse(raw['at']),
        raw['rate'],
        raw['depth'],
        GuideSalePrices.fromJson(raw['salePrices']),
        GuideBuyerRisk.fromJson(raw['buyerRisk'], p.sold),
      );
    } catch (_) {
      return null;
    }
  }

  String get stamp {
    final t = at.toLocal();
    String f(int n) => n.toString().padLeft(2, '0');
    return '${region.toUpperCase()}  ·  ${f(t.day)}.${f(t.month)}.${t.year}  ${f(t.hour)}:${f(t.minute)}';
  }

  List<_Instruction> instructions() => [
    for (final g in plan.gathers)
      _Instruction('Gather', g.name, g.quantity, gather: g),
    for (final b in plan.buys)
      _Instruction(b.npc ? 'NPC' : 'Buy', b.name, b.quantity, buy: b),
    for (final s in plan.steps)
      _Instruction(s.method, s.name, s.produced, craft: s),
    _Instruction('Sell', plan.name, plan.sold, sell: true),
    if (plan.holding case final h? when h.sold > 0)
      _Instruction('Sell', h.name, h.sold, sell: true),
  ];
}

class _Instruction {
  const _Instruction(
    this.action,
    this.name,
    this.qty, {
    this.buy,
    this.craft,
    this.gather,
    this.sell = false,
  });
  final String action, name;
  final int qty;
  final ProfitGuideBuy? buy;
  final ProfitGuideStep? craft;
  final ProfitGuideGather? gather;
  final bool sell;

  // Match single-input actions in the checklist to the active instruction.
  bool get singleInput => craft?.inputs.length == 1;
  String get checklistItem => singleInput ? craft!.inputs.keys.single : name;
  int get checklistQty => singleInput ? craft!.inputs.values.single : qty;
}

class _ProfitAssistant extends StatefulWidget {
  const _ProfitAssistant({required this.market, required this.active});
  final _MarketWorkspaceState market;
  final bool active;
  @override
  State<_ProfitAssistant> createState() => _ProfitAssistantState();
}

class _ProfitAssistantState extends State<_ProfitAssistant> {
  _MarketWorkspaceState get m => widget.market;
  _Desk get ui => _Desk(m.spec, m._itemArtwork);
  late final progress = ProfitGuideProgress(m.widget.app);
  late final lookup = ProfitGuideSources.load(
    m.widget.loadGuideMap,
    acquisition: m.widget.app.plannerRules.acquisitionInfo,
  );
  ProfitGuideSources? sources;
  Object? inputs;
  int epoch = 0;
  bool busy = false;
  bool failed = false;
  (_GuideQuote, int)? pricesShown;
  ({GuideSalePrices prices, int rate})? unbid;
  String? selected;
  final search = TextEditingController(), qty = TextEditingController();
  final focus = FocusNode();
  String? starting;
  int get amount {
    final value = qty.text;
    if (!RegExp(r'^(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)$').hasMatch(value)) {
      return 0;
    }
    final n = int.tryParse(value.replaceAll('.', '')) ?? 0;
    return n <= 99999999 ? n : 0;
  }

  MarketDestination? request;
  Timer? debounce;
  double owned(String name) {
    final inventory = m.widget.app.active.state.value.inventory;
    return m.ownedFor(
      batchInventoryAliases(m.ids, inventory)[m.ids[name]] ?? name,
    );
  }

  void fromMarket() {
    request = m._guideRequest;
    final pending = request;
    if (pending?.item case final name?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || pending != m._guideRequest) return;
        m._guideRequest = null;
        request = null;
        if (pinned != null) {
          if (pinned!.plan.holding?.name == name) return;
          progress.reset();
          pinned = null;
        }
        search.text = name;
        startFrom(name);
      });
    }
  }

  void startFrom(String name) {
    debounce?.cancel();
    if (name.isEmpty && starting == null) {
      setState(() {});
      return;
    }
    starting = name.isEmpty ? null : name;
    qty.text = starting == null ? '' : _num(math.max(1, owned(name).floor()));
    if (!progress.hasPreference && starting != null) {
      progress.setSource(ProfitGuideSource.any);
    }
    top();
    unawaited(load());
  }

  void amountChanged(String value) {
    epoch++;
    debounce?.cancel();
    setState(() {
      busy = true;
      quotes = const [];
    });
    debounce = Timer(const Duration(milliseconds: 260), () {
      if (mounted && pinned == null) unawaited(load());
    });
  }

  Widget lookupBar(double w) => Wrap(
    spacing: 10,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (starting case final name?) item(name, 'held', 34),
      SizedBox(
        width: math.min(w, 282.0),
        key: const ValueKey('assistant-search'),
        child: m.itemSearch(
          math.min(w, 282.0),
          false,
          itemController: search,
          itemFocus: focus,
          useItem: startFrom,
        ),
      ),
      if (starting case final name?) ...[
        InventoryCountBadge(owned: owned(name)),
        SizedBox(
          width: 116,
          child: TextField(
            key: const ValueKey('assistant-amount'),
            controller: qty,
            onTap: () => qty.selection = TextSelection(
              baseOffset: 0,
              extentOffset: qty.text.length,
            ),
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Amount',
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [
              TextInputFormatter.withFunction((previous, next) {
                if (next.text.contains(RegExp(r'\s'))) return next;
                final grouped = const GroupedNumberInputFormatter()
                    .formatEditUpdate(previous, next);
                return grouped.text.contains(',') ? next : grouped;
              }),
            ],
            onChanged: amountChanged,
            style: ui.txt(16),
          ),
        ),
      ],
      IconButton(
        key: const ValueKey('page-craft'),
        tooltip: 'Compare uses',
        icon: const Icon(Icons.balance_rounded),
        onPressed: () =>
            m._openMarketPage(_MarketSection.craft, item: starting),
      ),
    ],
  );
  List<_GuideQuote> allQuotes = const [], quotes = const [];
  final shortcuts = <String, _GuideQuote>{};
  final preferFewer = <(String, String, int)>{};
  final saleDrafts = <(String, String, int, String?, int?), _GuideSaleDraft>{};

  Widget alternate(_GuideQuote current, _GuideQuote shorter) {
    final name = current.plan.name;
    final best = allQuotes.firstWhere((q) => q.plan.name == name);
    final key = (current.region, name, current.plan.sold);
    void choose(bool fewer) {
      if (pinned != null) return;
      setState(() {
        if (fewer) {
          preferFewer.add(key);
        } else {
          preferFewer.remove(key);
        }
        filterRecipes();
        pricesShown = null;
      });
    }

    final saved = best.plan.totalCrafts - shorter.plan.totalCrafts;
    final diff = best.plan.gainOverOrders - shorter.plan.gainOverOrders;
    return Wrap(
      spacing: 9,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ui.choice(
          'Most profit',
          current == best,
          () => choose(false),
          compact: true,
        ),
        ui.choice(
          'Fewer steps',
          current == shorter,
          () => choose(true),
          compact: true,
        ),
        ui.caption('${_num(saved)} fewer crafts'),
        if (diff > 0)
          SilverAmountContent(
            child: Text(
              '${_num(diff)} less profit',
              style: ui.txt(15, color: ui.gold),
            ),
          )
        else
          ui.caption('Same profit'),
      ],
    );
  }

  String? lastIgnored;

  // Ignoring a result only affects the list. Keep the underlying recipe
  // available for other routes, and keep the original price snapshot.
  void filterRecipes() {
    final ignored = progress.ignoredRecipes;
    quotes = [
      for (final q in allQuotes)
        if (q.plan.direct || !ignored.contains(q.plan.name))
          preferFewer.contains((q.region, q.plan.name, q.plan.sold))
              ? shortcuts[q.plan.name] ?? q
              : q,
    ];
    if (preferFewer.isNotEmpty) {
      quotes.sort((a, b) {
        final order = b.plan.gainOverOrders.compareTo(a.plan.gainOverOrders);
        return order == 0 ? a.plan.name.compareTo(b.plan.name) : order;
      });
    }
  }

  void ignoreRecipe(String name, bool ignore) {
    if (pinned != null || busy) return;
    final index = quotes.indexWhere((q) => q.plan.name == name);
    progress.setIgnoredRecipe(name, ignore);
    top();
    setState(() {
      lastIgnored = ignore ? name : null;
      filterRecipes();
      if (ignore) {
        selected = quotes.isEmpty
            ? null
            : quotes[index.clamp(0, quotes.length - 1)].plan.name;
      } else if (quotes.any((q) => q.plan.name == name)) {
        selected = name;
      }
    });
  }

  final detailScroll = ScrollController();
  final listScroll = ScrollController();
  _GuideQuote? pinned;
  @override
  void initState() {
    super.initState();
    pinned = _GuideQuote.read(progress.plan);
    inputs = _trialPriceInputs(m);
    lookup.then((s) {
      if (mounted) setState(() => sources = s);
    });
    if (m._guideRequest != null) {
      fromMarket();
    } else if (progress.hasPreference && pinned == null) {
      unawaited(load());
    }
    if (pinned?.plan.holding case final h?) {
      starting = h.name;
      search.text = h.name;
      qty.text = _num(h.amount);
    }
  }

  @override
  void didUpdateWidget(_ProfitAssistant old) {
    super.didUpdateWidget(old);
    if (request != m._guideRequest) fromMarket();
    final next = _trialPriceInputs(m);
    if (next != inputs) {
      inputs = next;
      if (pinned == null && progress.hasPreference) unawaited(load());
    }
  }

  @override
  void dispose() {
    epoch++;
    debounce?.cancel();
    search.dispose();
    qty.dispose();
    focus.dispose();
    detailScroll.dispose();
    listScroll.dispose();
    progress.dispose();
    super.dispose();
  }

  void top() {
    pricesShown = null;
    if (detailScroll.hasClients) detailScroll.jumpTo(0);
  }

  Future<void> load({bool force = false}) async {
    final request = ++epoch;
    allQuotes = const [];
    shortcuts.clear();
    unbid = null;
    lastIgnored = null;
    if (starting != null && amount <= 0) {
      setState(() {
        quotes = const [];
        busy = false;
        failed = false;
      });
      return;
    }
    final region = m.region;
    final now = m.today;
    bool valid() =>
        mounted && epoch == request && region == m.region && pinned == null;
    setState(() {
      busy = true;
      failed = false;
      quotes = const [];
    });
    try {
      final file = await m.dailyFeed.read(region, now, force: force);
      if (!valid()) return;
      final data = file == null
          ? null
          : await compute(_pickOrderBooks, (file, now));
      if (!valid()) return;
      if (data == null) {
        setState(() {
          failed = true;
          busy = false;
        });
        return;
      }
      final source = progress.source;
      final names = source == ProfitGuideSource.buy
          ? <String>{}
          : (await lookup).gatherableNames;
      if (!valid()) return;
      final input = _guideInput(
        _TrialPrices(m, data.books, _Supply.stock),
        names,
        progress.exclusions,
        source,
        starting,
        amount,
      );
      final plans = await compute(
        verifiedGuideChoices,
        input,
        debugLabel: 'Rank buyer-backed crafts',
      );
      if (!valid()) return;
      GuideSalePrices salePrices(String name) {
        final id = input.ids[name];
        final book = data.books[id];
        if (book == null) return const GuideSalePrices();
        final asks = book[0] as List<List<int>>,
            bids = book[1] as List<List<int>>;
        return GuideSalePrices(
          base: file?.items[id]?.basePrice,
          lowestAsk:
              asks.isEmpty ||
                  asks.first[0] <= 0 ||
                  asks.first[0] > maxSilverPrice
              ? null
              : asks.first[0],
          lowestBid: bids.isEmpty ? null : bids.last[0],
        );
      }

      setState(() {
        allQuotes = [
          for (final choice in plans)
            _GuideQuote.of(
              choice.best,
              input,
              region,
              data.at,
              salePrices(choice.best.name),
            ),
        ];
        for (final choice in plans) {
          if (choice.fewer case final p?) {
            shortcuts[p.name] = _GuideQuote.of(
              p,
              input,
              region,
              data.at,
              salePrices(p.name),
            );
          }
        }
        if (starting case final name?
            when plans.isEmpty && source != ProfitGuideSource.gather) {
          final prices = salePrices(name);
          if (prices.lowestBid == null &&
              (prices.base != null || prices.lowestAsk != null)) {
            unbid = (prices: prices, rate: input.rate);
          }
        }
        filterRecipes();
        if (!quotes.any((q) => q.plan.name == selected)) {
          selected = quotes.firstOrNull?.plan.name;
        }
        busy = false;
      });
    } catch (e, stack) {
      if (!valid()) return;
      debugPrint('Profit guides unavailable: $e\n$stack');
      setState(() {
        failed = true;
        busy = false;
      });
    }
  }

  void change({ProfitGuideSource? source, Set<String>? skip}) {
    if (source != null && progress.hasPreference && progress.source == source) {
      return;
    }
    if (pinned != null) {
      progress.reset();
      pinned = null;
    }
    if (source != null) progress.setSource(source);
    if (skip != null) progress.setExclusions(skip);
    top();
    unawaited(load());
  }

  void undo() {
    if (lastIgnored case final name?) {
      ignoreRecipe(name, false);
      return;
    }
    progress.undo();
    top();
    setState(() {
      pinned = _GuideQuote.read(progress.plan);
      if (pinned != null) {
        final h = pinned!.plan.holding;
        starting = h?.name;
        search.text = starting ?? '';
        qty.text = h == null ? '' : _num(h.amount);
        debounce?.cancel();
        epoch++;
        busy = false;
      }
    });
  }

  void reset() {
    progress.reset();
    preferFewer.clear();
    selected = null;
    pinned = null;
    top();
    unawaited(load());
  }

  void done(_GuideQuote q, int index) {
    lastIgnored = null;
    if (pinned == null) {
      progress.start(q.toJson(), firstStep: '$index');
      pinned = q;
    } else {
      progress.setCompleted('$index', true);
    }
    top();
    setState(() {});
  }

  Widget button(
    String id,
    String label,
    IconData icon,
    VoidCallback press, {
    bool primary = false,
  }) => AppButton(
    key: ValueKey('assistant-$id'),
    role: primary ? AppButtonRole.primary : AppButtonRole.secondary,
    minimumSize: const Size(0, 44),
    onPressed: press,
    padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 19),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
      ],
    ),
  );
  Widget options() => Wrap(
    spacing: 6,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final source in ProfitGuideSource.values)
        ui.choice(
          source.label,
          progress.source == source,
          () => change(source: source),
          compact: true,
          icon: source == ProfitGuideSource.any
              ? null
              : Icon(source.icon, size: 18),
        ),
      if (pinned == null && progress.ignoredRecipes.isNotEmpty)
        restoreMenu(
          'Ignored',
          progress.ignoredRecipes,
          (name) => ignoreRecipe(name, false),
        ),
      if (progress.exclusions.isNotEmpty)
        restoreMenu(
          'Skipped',
          progress.exclusions,
          (name) => change(skip: progress.exclusions.toSet()..remove(name)),
        ),
    ],
  );

  Widget restoreMenu(
    String label,
    Set<String> names,
    ValueChanged<String> include,
  ) => PopupMenuButton<String>(
    tooltip: label == 'Ignored' ? 'Ignored recipes' : 'Skipped ingredients',
    onSelected: include,
    itemBuilder: (_) => [
      for (final name in (names.toList()..sort()))
        PopupMenuItem(
          value: name,
          child: Row(
            children: [
              m.art(name, 26),
              const SizedBox(width: 8),
              Flexible(child: Text('Include $name')),
            ],
          ),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label ${names.length}', style: ui.txt(14)),
          const Icon(Icons.expand_more_rounded, size: 18),
        ],
      ),
    ),
  );
  Widget item(String name, String source, double size, {int? count}) =>
      m.itemSources(name, 'guide-$source', m.art(name, size), quantity: count);

  Widget intro(double w) {
    final first = !progress.hasPreference;
    final unavailable =
        sources != null &&
        sources!.gatherableNames.isEmpty &&
        progress.source != ProfitGuideSource.buy;
    final label = first
        ? 'Buy or gather?'
        : busy
        ? 'Checking pre-orders…'
        : failed
        ? '${m.region.toUpperCase()} prices unavailable'
        : starting != null && amount <= 0
        ? 'Enter 1–99.999.999'
        : allQuotes.isNotEmpty
        ? 'All picks ignored'
        : progress.source == ProfitGuideSource.gather
        ? 'No profitable gathering routes'
        : starting != null
        ? unbid != null
              ? _noPreorders
              : 'Prices unavailable'
        : 'No profitable picks';
    return Center(
      child: SingleChildScrollView(
        primary: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 630),
            child: ui.surface(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AssistantSpirit(
                    size: w < 520 ? 160 : 224,
                    gold: ui.gold,
                    green: ui.good,
                    light: ui.p.primaryBright,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle().smallCapsHeading.copyWith(
                      fontSize: 26,
                      color: ui.p.text,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (first)
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final source in ProfitGuideSource.values)
                          button(
                            source.name,
                            source.label,
                            source.icon,
                            () => change(source: source),
                            primary: source == ProfitGuideSource.any,
                          ),
                      ],
                    )
                  else if (!busy) ...[
                    if (unbid case final sale?
                        when starting != null && amount > 0) ...[
                      _GuideSalePanel(
                        key: ValueKey((starting, amount, sale)),
                        draft: saleDrafts.putIfAbsent((
                          m.region,
                          starting!,
                          amount,
                          starting,
                          amount,
                        ), _GuideSaleDraft.new),
                        ui: ui,
                        prices: sale.prices,
                        rate: sale.rate,
                        quantity: amount,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (unavailable)
                      ui.caption('Gathering locations unavailable'),
                    options(),
                    ui.action(
                      Icons.refresh_rounded,
                      'Refresh picks',
                      () => load(force: true),
                    ),
                  ],
                  const SizedBox(height: 10),
                ],
              ),
              tinted: true,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            ),
          ),
        ),
      ),
    );
  }

  Widget header(_GuideQuote? q, double w) {
    final active = pinned != null;
    final controls = Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (q != null)
          ui.stamp('', label: active ? 'Saved  ·  ${q.stamp}' : q.stamp),
        if (!active) ...[
          m.regionSwitch,
          if (!busy && q != null)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh picks',
              onPressed: () => load(force: true),
            ),
        ],
        if (lastIgnored != null || progress.canUndo)
          ui.action(Icons.undo_rounded, 'Undo', undo),
        if (active) ui.action(Icons.restart_alt_rounded, 'Reset', reset),
      ],
    );
    if (w < 920) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [ui.heading('Assistant'), controls],
      );
    }
    return ui.heading('Black Spirit Assistant', trailing: controls);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final scaler = MediaQuery.textScalerOf(context).scale(14) / 14;
      final margin = box.maxWidth < 850 ? 14.0 : 26.0;
      final available = box.maxWidth - 2 * margin;
      final breakpoint = 950 * scaler;
      final twoColumns = available >= breakpoint && box.maxHeight > 425;
      const gap = 20.0;
      final maxGuide = 920 * scaler;
      final limit = twoColumns ? 480 * scaler + gap + maxGuide : breakpoint;
      final contentWidth = math.min(available, limit);
      // Give long item names the last bit of space before centering both panes.
      final listWidth = math.max(
        (box.maxWidth * .32).clamp(314 * scaler, 405 * scaler),
        contentWidth - gap - maxGuide,
      );
      final inset = (box.maxWidth - contentWidth) / 2;
      final width = contentWidth / scaler;
      final q =
          pinned ??
          quotes.where((a) => a.plan.name == selected).firstOrNull ??
          quotes.firstOrNull;
      return Padding(
        padding: EdgeInsets.fromLTRB(inset, 18, inset, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header(q, width),
            if (pinned == null) ...[
              const SizedBox(height: 6),
              lookupBar(contentWidth),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: q == null
                  ? intro(width)
                  : twoColumns
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: listWidth,
                          child: pinned == null ? choices(q) : journal(q),
                        ),
                        const SizedBox(width: gap),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: detailScroll,
                            child: detail(q, false),
                          ),
                        ),
                      ],
                    )
                  : SingleChildScrollView(
                      controller: detailScroll,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (pinned == null) ...[
                            options(),
                            const SizedBox(height: 12),
                          ],
                          detail(q, true),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      );
    },
  );
  Widget choices(
    _GuideQuote selectedQuote, {
    bool showOptions = true,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showOptions) ...[options(), const SizedBox(height: 14)],
      if (progress.source != ProfitGuideSource.buy &&
          sources?.gatherableNames.isEmpty == true)
        ui.caption('Gathering locations unavailable'),
      ui.section(
        starting == null ? 'Top picks' : 'Craft or sell',
        other: ui.caption(starting != null ? 'After costs' : 'Net profit'),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: ListView.separated(
          controller: listScroll,
          padding: const EdgeInsets.only(right: 8),
          itemCount: quotes.length,
          separatorBuilder: (_, _) => const SizedBox(height: 7),
          itemBuilder: (_, i) {
            final row = quotes[i], p = row.plan;
            final active = selectedQuote == row;
            final steps = row.instructions().length;
            return ui.clickable(
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    item(p.name, 'rank-$i', 40, count: p.sold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.direct
                                      ? 'Sell as is ×${_num(p.sold)}'
                                      : p.name,
                                  style: ui.txt(16, weight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(width: 7),
                              ui.money(
                                p.gainOverOrders + (p.holding?.baseline ?? 0),
                                size: 16,
                                color: ui.good,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              ?sourceMarker(p, inList: true),
                              ui.caption(
                                steps == 1 ? '1 step' : '$steps steps',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              () {
                if (!showOptions || !active) top();
                setState(() => selected = p.name);
              },
              key: ValueKey('guide-choice-${p.name}'),
              active: active,
              index: i,
            );
          },
        ),
      ),
    ],
  );
  bool rare(String name) => sources?.rareDrops.contains(name) == true;
  Widget rareBadge(Iterable<ProfitGuideGather> drops) => AppTooltip(
    approvedHover: true,
    message: drops.map((d) => '${d.name} ×${_num(d.quantity)}').join('\n'),
    child: const ItemStatusBadge('Rare drop'),
  );

  // Only mark picks that require a purchase or gathering.
  Widget? sourceMarker(ProfitGuidePlan p, {bool inList = false}) {
    if (p.gathers.isEmpty && p.buys.isEmpty) return null;
    final gather = p.gathers.isNotEmpty;
    final drops = p.gathers.where((g) => rare(g.name));
    final highlight = inList && drops.isNotEmpty;
    final color = gather ? ui.p.primaryBright : ui.p.textMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          gather ? ProfitGuideSource.gather.icon : _Supply.stock.icon,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            gather ? 'Gathering required' : _Supply.stock.label,
            style: inList ? ui.muted() : ui.txt(14, color: color),
          ),
        ),
        if (highlight) ...[const SizedBox(width: 7), rareBadge(drops)],
      ],
    );
  }

  Widget exact(int value, {Color? color, double size = 17}) =>
      SilverAmountContent(
        child: Text(
          _num(value),
          style: ui.txt(size, color: color, weight: FontWeight.w700),
        ),
      );
  Widget stat(String label, int n, {Color? color}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ui.caption(label),
      const SizedBox(height: 4),
      exact(n, color: color, size: 18),
    ],
  );
  Widget summary(_GuideQuote q) {
    final p = q.plan;
    final drops = p.gathers.where((g) => rare(g.name));
    final covered = q.depth[p.name] as List?;
    final product = Row(
      children: [
        item(p.name, 'target', 54, count: p.sold),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      p.name,
                      style: ui.txt(20, weight: FontWeight.w800),
                    ),
                  ),
                  if (pinned == null && !p.direct) ...[
                    const SizedBox(width: 6),
                    exclusionMenu(p.name, recipe: true),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Sell ×${_num(p.sold)}', style: ui.txt(15)),
                  if (covered != null)
                    MarketCountBadges(
                      stock: covered[0],
                      preorders: covered[1],
                      compactNumbers: true,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    final amounts = <Widget>[
      if (p.cost > 0) stat('To buy', p.cost),
      if (p.gathers.isNotEmpty) ...[
        if (p.holding case final h?) ...[
          stat('After costs', p.gainOverOrders + h.baseline, color: ui.good),
          if (h.baseline > 0)
            stat('Extra vs. selling', p.gainOverOrders, color: ui.good),
        ] else ...[
          if (p.profit != p.gainOverOrders) stat('Cash gain', p.profit),
          stat('Net profit', p.gainOverOrders, color: ui.good),
        ],
      ] else if (p.holding case final h?) ...[
        stat(
          p.cost > 0 ? 'After costs' : 'After tax',
          p.receipts - p.cost,
          color: ui.good,
        ),
        if (!p.direct && h.baseline > 0)
          stat('Extra vs. selling', p.profit, color: ui.good),
      ] else ...[
        if (p.cost > 0) stat('After tax', p.receipts),
        stat('Net profit', p.profit, color: ui.good),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final across = box.maxWidth >= (322 + amounts.length * 150) * scale;
            final values = Wrap(
              alignment: across ? WrapAlignment.end : WrapAlignment.start,
              spacing: 15,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: amounts,
            );
            if (!across) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [product, const SizedBox(height: 12), values],
              );
            }
            return Row(
              children: [
                Expanded(child: product),
                const SizedBox(width: 14),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: box.maxWidth - 306 * scale,
                  ),
                  child: values,
                ),
              ],
            );
          },
        ),
        if (p.gathers.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (drops.isNotEmpty) rareBadge(drops),
              for (final drop in drops)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    item(drop.name, 'rare', 26, count: drop.quantity),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${drop.name} ×${_num(drop.quantity)}',
                        style: ui.txt(14, color: ui.gold),
                      ),
                    ),
                  ],
                ),
              ui.caption(
                p.valuedProfit == null
                    ? 'Pre-orders only · Gathering time excluded'
                    : 'Compared with selling materials. Gathering time excluded.',
              ),
            ],
          ),
        ],
        if (pinned != null &&
            (q.region != m.region ||
                m.today.difference(q.at) > const Duration(hours: 3) ||
                q.rate !=
                    (marketNetRate(m.widget.app.marketTax.value) * 100000)
                        .round())) ...[
          const SizedBox(height: 10),
          Text(
            'Saved estimate · Check prices and tax before trading.',
            style: ui.txt(14, color: ui.gold),
          ),
        ],
      ],
    );
  }

  Widget detail(_GuideQuote q, bool narrow) {
    final list = q.instructions();
    final saleKey = (
      q.region,
      q.plan.name,
      q.plan.sold,
      q.plan.holding?.name,
      q.plan.holding?.amount,
    );
    final count = progress.completed.length.clamp(0, list.length);
    final complete = count == list.length;
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ui.surface(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                summary(q),
                if (shortcuts[q.plan.name] case final shorter?
                    when pinned == null) ...[
                  const SizedBox(height: 12),
                  alternate(q, shorter),
                ],
                const SizedBox(height: 14),
                _GuideSalePanel(
                  key: ValueKey(saleKey),
                  draft: saleDrafts.putIfAbsent(saleKey, _GuideSaleDraft.new),
                  buyerRisk: q.buyerRisk,
                  orders: q.saleOrders,
                  ui: ui,
                  prices: q.prices,
                  rate: q.rate,
                  quantity: q.plan.sold,
                  plan: q.plan,
                ),
                const SizedBox(height: 13),
                ui.rule(),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (_, box) {
                    final w =
                        box.maxWidth /
                        (MediaQuery.textScalerOf(context).scale(14) / 14);
                    final inline = w >= 620;
                    final spirit = AssistantSpirit(
                      key: ValueKey((q.plan.name, q.plan.sold, q.region, q.at)),
                      size: w >= 730
                          ? 144
                          : w >= 460
                          ? 116
                          : 92,
                      completed: count,
                      steps: list.length,
                      gold: ui.gold,
                      green: ui.good,
                      light: ui.p.primaryBright,
                    );
                    final action = complete
                        ? button(
                            'new',
                            'New plan',
                            Icons.auto_awesome_outlined,
                            reset,
                            primary: true,
                          )
                        : button(
                            'done',
                            'Done',
                            Icons.check_rounded,
                            () => done(q, count),
                            primary: true,
                          );
                    final links = complete
                        ? const <Widget>[]
                        : mapLinks(list[count]);
                    final content = StudioEntrance(
                      page: (q.plan.name, count),
                      distance: 9,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (complete)
                            Text(
                              'Order complete',
                              style: ui.txt(24, weight: FontWeight.w800),
                            )
                          else ...[
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 16,
                              runSpacing: 4,
                              children: [
                                Text(
                                  'Step ${count + 1} of ${list.length}',
                                  style: ui.txt(15, color: ui.p.primaryBright),
                                ),
                                if (pinned == null) ?sourceMarker(q.plan),
                              ],
                            ),
                            const SizedBox(height: 8),
                            instruction(q, list[count], count),
                          ],
                          if (!inline || links.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [if (!inline) action, ...links],
                            ),
                          ],
                        ],
                      ),
                    );
                    if (w < 460) return Column(children: [spirit, content]);
                    return Row(
                      children: [
                        spirit,
                        const SizedBox(width: 16),
                        Expanded(child: content),
                        if (inline) ...[const SizedBox(width: 14), action],
                      ],
                    );
                  },
                ),
              ],
            ),
            tinted: true,
            padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 18),
          ),
          const SizedBox(height: 16),
          if (narrow && pinned == null) ...[
            SizedBox(
              height:
                  math.min(400.0, 52.0 + 92 * quotes.length) *
                  MediaQuery.textScalerOf(context).scale(14) /
                  14,
              child: choices(q, showOptions: false),
            ),
            const SizedBox(height: 16),
          ],
          if (narrow || pinned == null) journal(q, compact: true),
          if (pinned != null && !complete)
            Tooltip(
              message:
                  'Changing sources starts a new plan. Undo restores this one.',
              child: options(),
            ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  // A click opens the named action first. Inspecting an icon never changes
  // a recipe, a saved order or the ingredients allowed in other recipes.
  Widget exclusionMenu(String name, {bool recipe = false}) {
    final label = recipe ? 'Ignore recipe' : 'Skip gathering';
    final version = epoch;
    return PopupMenuButton<bool>(
      key: ValueKey(recipe ? 'assistant-ignore' : 'assistant-skip-$name'),
      tooltip: recipe ? label : 'Skip gathering $name',
      position: PopupMenuPosition.under,
      onSelected: (_) {
        if (!mounted || epoch != version || busy) return;
        if (recipe) {
          ignoreRecipe(name, true);
        } else {
          change(skip: {...progress.exclusions, name});
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: true,
          child: Row(
            children: [
              m.art(name, 32),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: ui.txt(15, weight: FontWeight.bold)),
                    ui.caption(recipe ? name : '$name · All recipes'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      child: recipe
          ? SizedBox.square(
              dimension: 32,
              child: Icon(Icons.close_rounded, size: 19, color: ui.p.textMuted),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Text('Skip', style: ui.txt(14, color: ui.p.primaryBright)),
            ),
    );
  }

  List<Widget> mapLinks(_Instruction step, {bool compact = false}) {
    final open = m.widget.itemActions?.openMapLookup;
    final location = step.gather != null
        ? sources?.gatherAction(
            step.name,
            openMap: open,
            openGathering: m.widget.openGuideGathering,
          )
        : step.buy?.npc == true
        ? sources?.vendorAction(step.name, openMap: open)
        : null;
    Widget link(IconData icon, String label, VoidCallback action) => compact
        ? IconButton(
            tooltip: label,
            icon: Icon(icon, size: 18),
            onPressed: action,
            visualDensity: VisualDensity.compact,
          )
        : ui.action(icon, label, action);
    return [
      if (location != null)
        link(
          Icons.location_on_outlined,
          step.gather != null ? 'Gathering locations' : 'Show vendors',
          location,
        ),
      if (step.gather != null) exclusionMenu(step.name),
    ];
  }

  Widget instruction(_GuideQuote q, _Instruction step, int index) {
    final b = step.buy, s = step.craft;
    if (s != null) return craftInstruction(s, index);
    final levels = q.depth[step.name] as List?;
    final tiers = levels?[2] as List?;
    final sale = step.sell;
    final left = step.name == q.plan.name ? null : q.plan.holding;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            item(step.name, 'current-$index', 47, count: step.qty),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${b != null ? 'Buy' : step.action} ${step.name} ×${_num(step.qty)}',
                style: ui.txt(20, weight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (b != null || sale) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                sale
                    ? 'Lowest pre-order used'
                    : b!.npc
                    ? 'NPC price'
                    : 'Max. buy / item',
                style: ui.muted(15),
              ),
              exact(
                sale ? (left?.minBid ?? q.plan.minBid) : b!.maxAsk,
                color: ui.gold,
              ),
              if (b?.npc == true)
                const NpcSourceMarker()
              else if (levels != null)
                MarketCountBadges(
                  stock: levels[0],
                  preorders: levels[1],
                  compactNumbers: true,
                ),
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ui.caption(sale ? 'Total before tax' : 'Spend up to'),
              exact(sale ? (left?.gross ?? q.plan.gross) : b!.cost, size: 15),
              if (tiers != null && tiers.length > 1 && b?.npc != true)
                ui.action(
                  pricesShown == (q, index)
                      ? Icons.expand_less
                      : Icons.expand_more,
                  'Prices (${tiers.length})',
                  () => setState(() {
                    pricesShown = pricesShown == (q, index) ? null : (q, index);
                  }),
                ),
            ],
          ),
          if (tiers != null && pricesShown == (q, index)) ...[
            const SizedBox(height: 8),
            Wrap(
              runSpacing: 5,
              spacing: 15,
              children: [
                for (final List row in tiers)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${_num(row[1])} × ', style: ui.muted(14)),
                      exact(row[0], size: 14),
                    ],
                  ),
              ],
            ),
          ],
        ] else if (step.gather case final g? when g.coveredValue > 0)
          Wrap(
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ui.caption(
                g.value == null
                    ? 'If sold instead ×${_num(g.partialQuantity)} · After tax'
                    : 'If sold instead · After tax',
              ),
              exact(g.coveredValue, size: 15),
            ],
          ),
      ],
    );
  }

  Widget craftInstruction(ProfitGuideStep s, int index) {
    final single = s.batches.isEmpty && s.inputs.length == 1;
    Widget ingredient(MapEntry<String, int> entry, int batch) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        item(
          entry.key,
          'ingredient-$index-$batch',
          single ? 42 : 32,
          count: entry.value,
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            '${entry.key} ×${_num(entry.value)}',
            style: ui.txt(single ? 20 : 16, weight: FontWeight.w700),
          ),
        ),
      ],
    );
    return Column(
      key: const ValueKey('assistant-craft'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 13,
          runSpacing: 7,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ProcessingMethodLabel(
              s.method,
              style: ui.txt(19, color: ui.gold, weight: FontWeight.w700),
            ),
            if (s.batches.isEmpty)
              for (final entry in s.inputs.entries) ingredient(entry, 0),
          ],
        ),
        for (final (i, run) in s.batches.indexed) ...[
          const SizedBox(height: 9),
          Text(
            'Batch ${i + 1} · ${craftCount(run.crafts)}',
            style: ui.txt(15, color: ui.gold),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 13,
            runSpacing: 7,
            children: [
              for (final entry in run.inputs.entries) ingredient(entry, i),
            ],
          ),
        ],
        const SizedBox(height: 9),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(craftCount(s.crafts), style: ui.txt(15)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 17,
                  color: ui.p.textMuted,
                ),
                const SizedBox(width: 8),
                item(s.name, 'current-$index', 30, count: s.produced),
                const SizedBox(width: 7),
                Flexible(child: Text(s.name, style: ui.txt(15))),
              ],
            ),
            Text(
              '≈ ${_num(s.produced)} made',
              style: ui.txt(15, color: ui.good),
            ),
          ],
        ),
      ],
    );
  }

  String craftCount(int n) => n == 1 ? '1 craft' : '${_num(n)} crafts';

  Widget journal(_GuideQuote q, {bool compact = false}) {
    final list = q.instructions(), checked = progress.completed;
    final heading = ui.section(
      'Steps',
      other: ui.caption('${checked.length} / ${list.length}'),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, step) in list.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
              decoration: BoxDecoration(
                color: i == checked.length
                    ? Color.alphaBlend(ui.p.primary.withAlpha(37), ui.p.surface)
                    : ui.p.surface.withAlpha(184),
                border: Border.all(
                  color: i == checked.length
                      ? ui.p.primaryBright.withAlpha(164)
                      : ui.p.trim.withAlpha(44),
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: checked.contains('$i')
                        ? Icon(Icons.check_rounded, color: ui.good)
                        : Text(
                            '${i + 1}',
                            style: ui.txt(
                              14,
                              color: i == checked.length
                                  ? ui.gold
                                  : ui.p.textMuted,
                            ),
                          ),
                  ),
                  item(
                    step.checklistItem,
                    'line-$i',
                    33,
                    count: step.checklistQty,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ProcessingMethodLabel(
                          step.action,
                          style: ui.txt(14, color: ui.p.primaryBright),
                        ),
                        Text(
                          '${step.checklistItem} ×${_num(step.checklistQty)}',
                          style: ui.txt(15),
                        ),
                        if (step.gather case final drop? when rare(drop.name))
                          rareBadge([drop]),
                        if (!compact &&
                            step.gather != null &&
                            i > checked.length)
                          ...mapLinks(step, compact: true),
                      ],
                    ),
                  ),
                  if (compact && step.gather != null && i > checked.length)
                    ...mapLinks(step, compact: true),
                  if (compact && step.buy != null)
                    ui.money(step.buy!.cost, size: 15),
                ],
              ),
            ),
          ),
        if (q.plan.surplus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: ui.caption(
              'Left over · ${q.plan.surplus.entries.map((e) => '${e.key} ×${_num(e.value)}').join('  ·  ')}',
            ),
          ),
      ],
    );
    return Column(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        heading,
        const SizedBox(height: 8),
        if (compact)
          body
        else
          Expanded(
            child: SingleChildScrollView(
              controller: listScroll,
              padding: const EdgeInsets.only(right: 8),
              child: body,
            ),
          ),
      ],
    );
  }
}
