part of 'market_workspace.dart';

// Use one dated regional order book for delivery and shopping.
typedef _Art = Widget Function(String, double);
typedef _BoxLine = ({_Offer food, int boxes, int cost, int pay});
typedef _ImperialSale = ({int units, int net});
String _num(num n) => formatQuantity(n.toDouble());
String _cash(num n) => compact(n);
int _packing(int boxes) => boxes ~/ 10 * 1000 + boxes ~/ 100 * 4890;

// Extra silver as a percentage of the base price, in 50 mastery steps.
const _masteryBonus = <int>[
  0,
  185,
  296,
  433,
  595,
  784,
  999,
  1239,
  1505,
  1798,
  2116,
  2460,
  2830,
  3226,
  3648,
  4096,
  4570,
  5069,
  5595,
  6147,
  6724,
  7327,
  7957,
  8612,
  9293,
  9584,
  9880,
  10181,
  10486,
  10795,
  11109,
  11428,
  11751,
  12078,
  12410,
  12746,
  13087,
  13433,
  13783,
  14137,
  14496,
  14677,
  14859,
  15040,
  15221,
  15402,
  15584,
  15765,
  15946,
  16127,
  16309,
  16490,
  16671,
  16852,
  17034,
  17215,
  17396,
  17577,
  17759,
  17940,
  18125,
];
const _tiers = [
  'Apprentice',
  'Skilled',
  'Professional',
  'Artisan',
  'Master',
  'Guru',
];

enum _BoxSource { buy, make, inventory }

class _Offer {
  _Offer(
    this.data, {
    this.multiplier,
    this.inputs,
    this.yieldRate = 1,
    this.bids = const [],
    this.saleRate = 0,
  });
  final List bids;
  final int saleRate;
  late final int demand = _available(bids);
  late final int resale = saleAfter(0).net;

  // Only an owned stack has bids here. Quotes are cumulative across actual
  // price levels, including the last partial level. Apply tax once per sale.
  _ImperialSale saleAfter(int boxes) {
    final units = math.min(demand, stock - boxes * per);
    if (units <= 0) return (units: 0, net: 0);
    return (units: units, net: _depth(bids, units) * saleRate ~/ 100000);
  }

  final int? multiplier;
  final List<Map>? inputs;
  final double yieldRate;
  int crafts(int boxes) => (boxes * per / yieldRate).ceil();
  final Map data;
  String get name => data['name'];
  String get tier => data['tier'];
  int get id => data['id'];
  int get per => data['per'];
  bool get cooking => data['skill'] == 'cooking';
  int get payout =>
      ((data['cost'] as int) * (multiplier ?? (cooking ? 38433 : 38783))) ~/
      10000;
  // Market depth is independent of the stack held or made for delivery.
  // A missing or stale book has no known listing or pre-order count.
  int? get listed => data.containsKey('listed') ? data['listed'] : stock;
  bool get slow => data['orders'] == 0 && sold != null && (listed ?? 0) > sold!;
  int? get sold => data['sales'];
  late final List<List> levels = (data['levels'] as List).cast<List>();
  late final int stock = levels.fold<int>(0, (n, l) => n + (l[1] as int));
  int? expense(int boxes) {
    var left = boxes * per, total = 0;
    if (inputs != null) {
      for (final input in inputs!) {
        final units = crafts(boxes) * (input['amount'] as int);
        if (units > (input['capacity'] as int)) return null;
        total += _depth(input['levels'], units);
      }
      return total;
    }
    for (final level in levels) {
      final use = math.min(left, level[1] as int);
      total += use * (level[0] as int);
      left -= use;
      if (left == 0) return total;
    }
    return left == 0 ? total : null;
  }

  _BoxLine line(int boxes) =>
      (food: this, boxes: boxes, cost: expense(boxes)!, pay: payout * boxes);
}

extension on _BoxLine {
  int get net => pay - cost - _packing(boxes);
  // Selling without packing is a constant baseline per dish. Subtracting
  // it lets the packing solver compare the extra silver for scarce slots.
  int get gainOverSale => net + food.saleAfter(boxes).net - food.resale;
}

// Each dish is a single choice of 0..available boxes, including partial
// stacks. Work backwards so two choices never reuse the same order book.
List<_BoxLine> _plan(
  List<_Offer> rows,
  int boxes, {
  bool compareSales = false,
}) {
  final best = List<int>.filled(boxes + 1, 0);
  final steps = <(_Offer, List<int>)>[];
  for (final o in rows) {
    final bound = math.min(boxes, o.stock ~/ o.per);
    if (bound == 0) continue;
    final gains = List<int>.filled(bound + 1, 0);
    var last = 0;
    for (var n = 1; n <= bound; n++) {
      final line = o.line(n);
      final value = compareSales ? line.gainOverSale : line.net;
      if (value <= gains[last]) continue;
      gains[n] = value;
      last = n;
    }
    if (last == 0) continue;
    final take = List<int>.filled(boxes + 1, 0);
    for (int room = boxes; room > 0; room--) {
      for (int n = math.min(room, last); n > 0; n--) {
        final value = gains[n] + best[room - n];
        if (value > best[room]) {
          best[room] = value;
          take[room] = n;
        }
      }
    }
    steps.add((o, take));
  }
  var remaining = boxes;
  final result = <_BoxLine>[];
  for (final (o, take) in steps.reversed) {
    final n = take[remaining];
    if (n > 0) result.add(o.line(n));
    remaining -= n;
  }
  result.sort((a, b) => b.net.compareTo(a.net));
  return result;
}

class _Desk {
  _Desk(this.s, this.art);
  final ThemeSpec s;
  final _Art art;
  ThemePalette get p => s.palette;
  Color get good => graphInk('sales', s);
  Color get bad => graphInk('stock', s);
  Color get gold => s.brightness == Brightness.dark
      ? Color.lerp(p.warning, p.text, .5)!
      : p.warning;
  TextStyle txt(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) => s.typography.body.copyWith(
    fontSize: size,
    height: 1.26,
    color: color ?? p.text,
    fontWeight: weight,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  TextStyle muted([double size = 14]) =>
      txt(size, color: p.textMuted, weight: FontWeight.w500);
  Widget money(num value, {double size = 18, Color? color}) =>
      SilverAmountContent(
        child: Text(
          _cash(value),
          style: txt(size, color: color, weight: FontWeight.w700),
        ),
      );
  Widget buy(int count, {required bool npc, bool emphasized = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (npc)
        const NpcSourceMarker()
      else
        Semantics(
          label: 'Market',
          child: AvailabilityGameIcon(
            artwork: AvailabilityArtwork.stock,
            size: 18,
            color: good,
          ),
        ),
      const SizedBox(width: 5),
      Flexible(
        child: BuyCountBadge(
          quantity: count.toDouble(),
          emphasized: emphasized,
        ),
      ),
    ],
  );
  Widget caption(String text) => Text(text, style: muted());
  Widget heading(String text, {Widget? trailing}) =>
      SectionHeader(title: text, trailing: trailing, prioritizeTitle: true);
  Widget rule() =>
      Divider(height: 1, thickness: 1, color: p.trim.withAlpha(115));
  Widget surface(
    Widget child, {
    bool tinted = false,
    EdgeInsetsGeometry padding = const EdgeInsets.all(20),
  }) => CustomPaint(
    foregroundPainter: StudioRim(s, emphasis: true, radius: 15),
    child: Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: (tinted ? p.primary : p.trimBright).withAlpha(
            tinted ? 148 : 100,
          ),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              (tinted ? p.primary : p.specular).withAlpha(tinted ? 34 : 16),
              p.surfaceRaised.withAlpha(243),
            ),
            p.surface.withAlpha(228),
            p.surfaceInset.withAlpha(224),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: p.shadow.withAlpha(58),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    ),
  );
  Widget stamp(String time, {String? label}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.schedule_rounded, size: 17, color: p.textMuted),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          label ??
              (_trial
                  ? 'Saved EU prices  ·  20 Dec 2026'
                  : 'EU  ·  20 Dec  $time'),
          style: muted(14),
        ),
      ),
    ],
  );
  Widget choice(
    String label,
    bool active,
    VoidCallback select, {
    Widget? icon,
    bool compact = false,
  }) => AppButton(
    onPressed: select,
    selected: active,
    role: AppButtonRole.optionPill,
    minimumSize: const Size(0, 40),
    padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[icon, const SizedBox(width: 8)],
        Text(label, style: txt(15, color: active ? p.primaryBright : p.text)),
      ],
    ),
  );
  Widget action(IconData icon, String name, VoidCallback tap) =>
      TextButton.icon(
        onPressed: tap,
        icon: Icon(icon, size: 19, color: p.primaryBright),
        label: Text(name, style: txt(15, color: p.primaryBright)),
      );
  Widget section(String text, {Widget? other}) => Row(
    children: [
      Expanded(
        child: Text(text, style: txt(20, weight: FontWeight.w700)),
      ),
      ?other,
    ],
  );
  Widget row(String label, Widget value, {double pad = 6}) => Padding(
    padding: EdgeInsets.symmetric(vertical: pad),
    child: Row(
      children: [
        Expanded(child: Text(label, style: muted(15))),
        const SizedBox(width: 8),
        value,
      ],
    ),
  );
  Widget clickable(
    Widget body,
    VoidCallback onTap, {
    Key? key,
    bool active = false,
    int index = 0,
  }) => AppInteractionFrame(
    selected: active,
    radius: 10,
    child: Material(
      key: key,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(10),
      color: active
          ? Color.alphaBlend(
              p.primaryBright.withAlpha(37),
              p.surface.withAlpha(228),
            )
          : index.isEven
          ? p.surfaceRaised.withAlpha(198)
          : p.surfaceInset.withAlpha(184),
      child: InkWell(
        onTap: onTap,
        hoverColor: p.primary.withAlpha(25),
        splashColor: p.primary.withAlpha(12),
        child: body,
      ),
    ),
  );
}

class _ImperialPreview extends StatefulWidget {
  const _ImperialPreview({
    required this.art,
    required this.onSeals,
    required this.market,
  });
  final _MarketWorkspaceState market;
  final void Function(int id, int count) onSeals;
  final _Art art;
  @override
  State<_ImperialPreview> createState() => _ImperialPreviewState();
}

class _ImperialPreviewState extends State<_ImperialPreview> {
  bool cooking = true, details = false;
  bool slowOnly = false;
  _BoxSource source = _BoxSource.buy;
  bool get held => source == _BoxSource.inventory;
  bool get making => source == _BoxSource.make;
  final ranks = {true: 'Guru', false: 'Guru'};
  Map books = const {};
  int get mastery => cooking
      ? widget
            .market
            .widget
            .app
            .modes[CraftMode.cooking]!
            .state
            .value
            .cookingMastery
      : widget
            .market
            .widget
            .app
            .modes[CraftMode.alchemy]!
            .state
            .value
            .alchemyMastery;
  int get multiplier => 25000 + _masteryBonus[(mastery ~/ 50).clamp(0, 60)];
  Object? lastSource;
  Object get currentSource => studioTrial
      ? _trialPriceInputs(widget.market)
      : (
          mastery,
          widget.market.widget.app.marketTax.value,
          widget.market.widget.app.active.state.value.inventory,
          widget.market.recipes.length,
          Object.hashAll(
            widget.market.widget.app.modes.values.map(
              (m) => m.state.value.recipeVariantChoices,
            ),
          ),
        );
  int? direct(_Offer item, int boxes) {
    final bids = (books[item.id.toString()] as List?)?[1] as List?;
    final units = item.per * boxes;
    if (bids == null || units <= 0 || _available(bids) < units) return null;
    final rate =
        (marketNetRate(widget.market.widget.app.marketTax.value) * 100000)
            .round();
    return _depth(bids, units) * rate ~/ 100000;
  }

  bool sellInstead(_BoxLine line) => held && line.gainOverSale < 0;
  Widget _shopping(Map ingredient, int crafts, {bool detailed = false}) {
    final total = ((ingredient['amount'] ?? ingredient['qty']) as int) * crafts;
    final owned = math.min(total, ingredient['owned'] as int? ?? 0);
    final listed = math.min(ingredient['listings'] as int, total - owned);
    final remaining = total - owned - listed;

    // Buy is an exact shopping quantity. A green bag with a number is
    // reserved for actual stock, which can be much larger than this order.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        if (owned > 0 && (detailed || owned == total))
          InventoryCountBadge(
            owned: owned.toDouble(),
            showLabel: !detailed,
            density: MarketBadgeDensity.comfortable,
          ),
        if (listed > 0) ui.buy(listed, npc: false),
        if (remaining > 0)
          if (ingredient['vendor'] != null)
            ui.buy(remaining, npc: true)
          else
            MissingCountBadge(missing: remaining.toDouble()),
      ],
    );
  }

  final search = TextEditingController(), focus = FocusNode();
  final cp = TextEditingController();
  int get profileCp => widget
      .market
      .widget
      .app
      .resourceMapNodeNetworkPreferences
      .value
      .contributionPointBudget;
  late int _lastProfileCp;
  // Cooking and Alchemy each get half of total CP, regardless of investments.
  // Bound the solver even when a test budget from the map is much larger
  // than the number of contribution points a character can have.
  int get cap => (int.tryParse(cp.text) ?? 0).clamp(0, 999) ~/ 2;
  final _cpFocus = FocusNode();
  late final skill = TextEditingController(text: '$mastery');
  final _skillFocus = FocusNode();
  void _changedCp() {
    // The map also notifies on unrelated edits. Keep the draft in that
    // case, but never let a focused field overwrite a newer CP total.
    if (!mounted || _lastProfileCp == profileCp) return;
    _restoreCp();
  }

  void _restoreCp() {
    _lastProfileCp = profileCp;
    final text = '$_lastProfileCp';
    if (cp.text == text) return;
    cp.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (data.isNotEmpty) _recalculateCp();
  }

  void _recalculateCp() {
    selectedBatch = null;
    calculate();
  }

  void _commitCp() {
    if (!mounted) return;
    final value = int.tryParse(cp.text);
    if (value == null || value == profileCp) {
      _restoreCp();
      return;
    }
    final app = widget.market.widget.app;
    final old = app.resourceMapNodeNetworkPreferences.value;
    app.setResourceMapNodeNetworkPreferences(
      old.copyWith(contributionPointBudget: value),
    );
  }

  void _commitSkill() {
    final parsed = int.tryParse(skill.text);
    if (parsed == null) {
      skill.text = '$mastery';
      return;
    }
    final value = parsed.clamp(0, 3000);
    skill.text = '$value';
    if (value == mastery) return;
    widget.market.widget.app.updateDocument(
      (d) => cooking
          ? d.copyWith(cooking: d.cooking.copyWith(cookingMastery: value))
          : d.copyWith(
              alchemy: d.alchemy.copyWith(
                alchemyMastery: value,
                compatibility: d.alchemy.compatibility.copyWith(
                  alchemyYield: alchemyExpectedOutput(value.toDouble(), 1, 4),
                ),
              ),
            ),
      immediate: true,
    );
    if (mounted) calculate();
  }

  bool expanded = false;
  final page = ScrollController();
  List<_Offer> data = [];
  List<_BoxLine> plan = [], ranked = [];
  final sales = <_Offer, _ImperialSale>{};
  _Offer? selected;
  int? selectedBatch;
  final pinned = <bool, _Offer>{};
  late _Desk ui;
  @override
  void initState() {
    super.initState();
    _restoreCp();
    widget.market.widget.app.resourceMapNodeNetworkPreferences.addListener(
      _changedCp,
    );
    _cpFocus.addListener(() {
      if (!_cpFocus.hasFocus) _commitCp();
    });
    if (_trial) {
      _skillFocus.addListener(() {
        if (!_skillFocus.hasFocus && skill.text != '$mastery') _commitSkill();
      });
      _syncRegion();
      return;
    }
    _menu.then((entries) {
      if (!mounted) return;
      data = [for (final entry in entries) _Offer(entry)];
      calculate();
    });
  }

  var _feed = _PickFeed();
  String? _onScreen;
  bool _reading = false;
  int _revision = 0;
  late final _menu = rootBundle
      .loadString('assets/data/imperial-preview.json')
      .then((text) => jsonDecode(text) as List);

  void _syncRegion({bool force = false}) {
    final market = widget.market;
    final visible =
        market.section == _MarketSection.imperial && market.widget.active;
    if (!visible) {
      _onScreen = null;
      return;
    }
    final key = market.region;
    if (_onScreen == key && !force) return;
    _onScreen = key;
    if (_reading) {
      _feed.cancel();
      _feed = _PickFeed();
    }
    final request = ++_revision;
    _reading = true;
    // Keep the chosen dish on a trip to Planner. calculate() resolves it
    // by ID against the new prices and drops it if no longer profitable.
    if (_feed.region != key) {
      pinned.clear();
      selected = null;
      sourceInfo = null;
      selectedBatch = null;
    }
    final oldest = _feed._oldest;
    if (force ||
        _feed.region != key ||
        oldest == null ||
        market.today.difference(oldest) > dailySnapshotAge) {
      _clearQuotes();
    }
    unawaited(_readRegion(request, key, force));
  }

  void _clearQuotes() {
    data = [];
    plan = [];
    ranked = [];
    books = const {};
    sales.clear();
    blocked.clear();
  }

  Future<void> _readRegion(int request, String key, bool force) async {
    bool current() =>
        mounted && request == _revision && widget.market.region == key;
    try {
      final result = await (
        _feed.read(widget.market, force: force),
        _menu,
      ).wait;
      if (!current()) return;
      if (_feed.label == null || _feed.region != key) {
        _clearQuotes();
        return;
      }
      final orderBooks = _feed.books!;
      if (identical(books, orderBooks) && data.isNotEmpty) return;
      Map ingredient(Map item) {
        final book = orderBooks[widget.market.ids[item['name']]] as List?;
        return {
          ...item,
          'stock': book == null ? null : _available(book[0]),
          'orders': book == null ? null : _available(book[1]),
        };
      }

      final offers = <_Offer>[];
      for (final entry in result.$2.cast<Map>()) {
        final row = orderBooks[entry['id'].toString()] as List?;
        final bids = row?[1] as List? ?? const [];
        offers.add(
          _Offer({
            ...entry,
            'levels': row?[0] ?? const [],
            'listed': row == null ? null : _available(row[0]),
            'orders': row == null ? null : _available(bids),
            'bid': bids.isEmpty ? null : (bids.first as List).first,
            'sales': row?[2],
            'recipe': [
              for (final item in entry['recipe'] as List) ingredient(item),
            ],
          }),
        );
      }
      books = orderBooks;
      data = offers;
      calculate(refresh: false);
    } finally {
      if (current()) setState(() => _reading = false);
    }
  }

  // Compare a single dish at its best profitable depth. Preserve the full
  // loss for an unprofitable dish and keep the original quantity on ties.
  _BoxLine _compareLine(_Offer offer) {
    final bound = math.min(cap, offer.stock ~/ offer.per);
    var best = offer.line(bound);
    if (!_trial || held || making) return best;
    for (var n = 1; n < bound; ++n) {
      final line = offer.line(n);
      if (line.net > 0 && line.net > best.net) best = line;
    }
    return best;
  }

  @override
  void didUpdateWidget(_ImperialPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_trial) _syncRegion();
    if (_trial && !_skillFocus.hasFocus && skill.text != '$mastery') {
      skill.text = '$mastery';
    }
    if (_trial && data.isNotEmpty && currentSource != lastSource) {
      calculate(refresh: false);
    }
  }

  final blocked = <_Offer, String>{};
  _Offer? sourceInfo;
  Iterable<_Offer> _options() sync* {
    blocked.clear();
    final calc = _TrialPrices(widget.market, books, _Supply.mixed);
    for (final o in data) {
      if (o.cooking != cooking) continue;
      if (!_trial) {
        yield o;
        continue;
      }
      if (slowOnly && !o.slow) continue;
      if (_tiers.indexOf(o.tier) > _tiers.indexOf(ranks[cooking]!)) {
        if (slowOnly) blocked[o] = 'Requires ${o.tier}';
        continue;
      }
      if (source == _BoxSource.buy) {
        yield _Offer(o.data, multiplier: multiplier);
        continue;
      }
      int quantity;
      double rate = 1;
      List<Map>? materials;
      if (held) {
        quantity = widget.market.ownedFor(calc._alias(o.name)).floor();
      } else {
        // A rare proc is not a dependable way of meeting a box count.
        if (o.name != o.data['base'] || widget.market.recipes[o.name] == null) {
          if (slowOnly) {
            blocked[o] = o.name != o.data['base']
                ? 'Bonus from ${o.data['base']}'
                : 'Recipe unavailable';
          }
          continue;
        }
        rate = calc.expected(o.name);
        if (rate < 1 || !rate.isFinite) {
          if (slowOnly) blocked[o] = 'Unknown yield';
          continue;
        }
        final missing = <String>[];
        materials = calc.inputs(
          o.name,
          target: math.max(1, (cap * o.per / rate).ceil()),
          missing: missing,
        );
        if (materials == null || materials.isEmpty) {
          if (slowOnly) {
            blocked[o] = missing.isEmpty
                ? 'Missing prices'
                : 'Missing ${missing.join(', ')}';
          }
          continue;
        }
        final n = materials
            .map((m) => (m['capacity'] as int) ~/ (m['amount'] as int))
            .reduce(math.min);
        quantity = (n * rate).floor();
      }
      if (quantity < o.per) {
        if (slowOnly) {
          blocked[o] = held
              ? 'Need ${o.per - quantity} more'
              : 'Not enough for one box';
        }
        continue;
      }
      final book = held ? books[o.id.toString()] as List? : null;
      final bids = book == null ? const [] : book[1] as List;
      yield _Offer(
        {
          ...o.data,
          'levels': [
            [0, quantity],
          ],
        },
        multiplier: multiplier,
        inputs: materials,
        yieldRate: rate,
        bids: bids,
        saleRate: held ? calc.rate : 0,
      );
    }
  }

  void calculate({bool refresh = true}) {
    lastSource = currentSource;
    final rows = _options().toList();
    ranked = [
      for (final o in rows)
        if (cap > 0 && o.stock >= o.per) _compareLine(o),
    ]..sort((a, b) => b.net.compareTo(a.net));
    selected = rows.where((o) => o.id == selected?.id).firstOrNull;
    final pick = ranked
        .where((r) => r.food.id == pinned[cooking]?.id && r.net > 0)
        .firstOrNull;
    if (pick == null) pinned.remove(cooking);
    // Keep one recipe for the make route to avoid spending the same stock twice.
    final makeOptions = <_BoxLine>[];
    if (making && pick == null) {
      for (final entry in ranked) {
        var best = entry;
        for (var n = 1; n < entry.boxes; n++) {
          final option = entry.food.line(n);
          if (option.net > best.net) best = option;
        }
        if (best.net > 0) makeOptions.add(best);
      }
      makeOptions.sort((a, b) => b.net.compareTo(a.net));
    }
    sales.clear();
    plan = pick != null
        ? [pick]
        : making
        ? makeOptions.take(1).toList()
        : _plan(rows, cap);
    if (held && pick == null && plan.any((l) => l.food.demand > 0)) {
      _compareInventory(rows);
    }
    if (refresh) setState(() {});
  }

  void _compareInventory(List<_Offer> rows) {
    final mixed = _plan(rows, cap, compareSales: true);
    int gain(List<_BoxLine> lines) =>
        lines.fold(0, (total, line) => total + line.gainOverSale);
    // Keep the familiar pack-only plan on ties. Do not list unrelated stock
    // just because there are also buyers for it.
    if (gain(mixed) <= gain(plan)) return;
    final packed = {for (final line in mixed) line.food: line.boxes};
    for (final original in plan) {
      final food = original.food;
      final count = packed[food] ?? 0;
      if (count >= original.boxes) continue;
      final quote = food.saleAfter(count);
      if (quote.net > food.saleAfter(original.boxes).net) sales[food] = quote;
    }
    plan = mixed;
  }

  void changeSource(VoidCallback fn) {
    if (_skillFocus.hasFocus) _commitSkill();
    if (_cpFocus.hasFocus) _commitCp();
    fn();
    skill.text = '$mastery';
    expanded = false;
    sourceInfo = null;
    selected = null;
    pinned.clear();
    search.clear();
    calculate();
  }

  @override
  void dispose() {
    widget.market.widget.app.resourceMapNodeNetworkPreferences.removeListener(
      _changedCp,
    );
    _feed.cancel();
    _cpFocus.dispose();
    _skillFocus.dispose();
    skill.dispose();
    cp.dispose();
    search.dispose();
    focus.dispose();
    page.dispose();
    super.dispose();
  }

  void jump(_Offer? o, {int? boxes}) {
    selectedBatch = boxes;
    setState(() => selected = o);
    if (page.hasClients) page.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    ui = _Desk(context.visualTheme, widget.art);
    if (_trial && data.isEmpty) {
      final code = widget.market.region.toUpperCase();
      return Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            ui.caption(
              _reading ? 'Reading $code prices…' : '$code prices unavailable',
            ),
            if (!_reading)
              ui.action(Icons.refresh_rounded, 'Refresh prices', () {
                setState(() => _syncRegion(force: true));
              }),
            widget.market.regionSwitch,
          ],
        ),
      );
    }
    if (data.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, b) {
        final tight =
            b.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 840;
        final pair =
            !details &&
            b.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 1080;
        final results = ranked
            .where(
              (r) => r.food.name.toLowerCase().contains(
                search.text.trim().toLowerCase(),
              ),
            )
            .toList();
        final others =
            blocked.keys
                .where(
                  (o) => o.name.toLowerCase().contains(
                    search.text.trim().toLowerCase(),
                  ),
                )
                .toList()
              ..sort(
                (a, b) => (a.name == a.data['base'] ? 0 : 1).compareTo(
                  b.name == b.data['base'] ? 0 : 1,
                ),
              );
        final item = selected;
        return CustomScrollView(
          controller: page,
          primary: false,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                tight ? 16 : 30,
                28,
                tight ? 16 : 30,
                0,
              ),
              sliver: SliverList.list(
                children: [
                  ui.heading(
                    'Imperial delivery',
                    trailing: _trial
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(child: ui.stamp('', label: _feed.label)),
                              const SizedBox(width: 8),
                              widget.market.regionSwitch,
                              IconButton(
                                icon: const Icon(Icons.refresh_rounded),
                                tooltip: 'Refresh prices',
                                onPressed: () {
                                  setState(() => _syncRegion(force: true));
                                },
                              ),
                            ],
                          )
                        : ui.stamp(cooking ? '17:11' : '17:31'),
                  ),
                  const SizedBox(height: 20),
                  _controls(),
                  if (_trial) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final (src, label, icon) in [
                          (
                            _BoxSource.buy,
                            'Buy & pack',
                            Icons.shopping_bag_outlined,
                          ),
                          (
                            _BoxSource.make,
                            cooking ? 'Cook & pack' : 'Craft & pack',
                            Icons.restaurant_menu_rounded,
                          ),
                          (
                            _BoxSource.inventory,
                            'In inventory',
                            Icons.inventory_2_outlined,
                          ),
                        ])
                          ui.choice(
                            label,
                            source == src,
                            () => changeSource(() => source = src),
                            icon: Icon(
                              icon,
                              size: 18,
                              color: source == src
                                  ? ui.p.primaryBright
                                  : ui.p.textMuted,
                            ),
                          ),
                        ui.action(
                          slowOnly
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          'Slow sellers',
                          () => changeSource(() => slowOnly = !slowOnly),
                        ),
                        if (slowOnly && details)
                          ui.caption(
                            'More listed than sold in 7 days · $_noPreorders',
                          ),
                      ],
                    ),
                  ],
                  SizedBox(height: item == null ? 24 : 12),
                  if (item != null)
                    ..._detail(item, tight)
                  else ...[
                    _planBoard(tight),
                    const SizedBox(height: 26),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 22,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          cooking ? 'Compare dishes' : 'Compare elixirs',
                          style: ui.txt(23).smallCapsHeading,
                        ),
                        Wrap(
                          spacing: 18,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 235,
                              child: OpenItemSearch(
                                controller: search,
                                focusNode: focus,
                                submit: () => setState(() {}),
                                onChanged: (_) => setState(() {}),
                                hint: cooking
                                    ? 'Search dishes'
                                    : 'Search elixirs',
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                showIdleUnderline: true,
                                onClear: search.text.isEmpty
                                    ? null
                                    : () {
                                        search.clear();
                                        setState(() {});
                                      },
                              ),
                            ),
                            ui.action(
                              details ? Icons.expand_less : Icons.expand_more,
                              details ? 'Hide details' : 'Show details',
                              () => setState(() => details = !details),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (!tight && details && results.isNotEmpty)
                      _line(null, false, 0),
                    if (results.isEmpty && others.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: ui.caption(
                          'No matches. Try another source or rank.',
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (item == null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  tight ? 16 : 30,
                  0,
                  tight ? 16 : 30,
                  results.isEmpty ? 0 : 26,
                ),
                sliver: _rows(results.length, pair, (i) {
                  if (details) return _line(results[i], tight, i);
                  return _shortRow(results[i], i);
                }),
              ),
            if (item == null && others.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  tight ? 16 : 30,
                  0,
                  tight ? 16 : 30,
                  24,
                ),
                sliver: _rows(others.length, pair, (i) {
                  final o = others[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _unavailable(o, i),
                      if (sourceInfo?.id == o.id) _why(o),
                    ],
                  );
                }),
              ),
          ],
        );
      },
    );
  }

  Widget _controls() => Wrap(
    spacing: 22,
    runSpacing: 10,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final mode in [true, false])
            ui.choice(
              mode ? 'Cooking' : 'Alchemy',
              mode == cooking,
              () {
                if (cooking == mode) return;
                changeSource(() => cooking = mode);
              },
              icon: Image.asset(
                categoryIcons[mode ? 3 : 4],
                color: mode == cooking ? ui.p.primaryBright : ui.p.text,
                width: 21,
                height: 21,
              ),
            ),
        ],
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ui.caption('Total CP'),
          const SizedBox(width: 9),
          SizedBox(
            width: 60,
            child: TextField(
              key: const ValueKey('cp-preview'),
              controller: cp,
              focusNode: _cpFocus,
              onSubmitted: (_) => _commitCp(),
              onTapOutside: (_) => _cpFocus.unfocus(),
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              style: ui.txt(18),
              onChanged: (_) => _recalculateCp(),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.only(bottom: 4),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: ui.p.trimBright),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: ui.p.primaryBright),
                ),
              ),
            ),
          ),
        ],
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ui.caption('Mastery'),
          const SizedBox(width: 9),
          SizedBox(
            width: 74,
            child: TextField(
              key: const ValueKey('imperial-mastery'),
              controller: skill,
              focusNode: _skillFocus,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              style: ui.txt(18),
              onSubmitted: (_) => _commitSkill(),
              onTapOutside: (_) => _skillFocus.unfocus(),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: const EdgeInsets.only(bottom: 4),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: ui.p.trimBright),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: ui.p.primaryBright),
                ),
              ),
            ),
          ),
        ],
      ),
      if (_trial) ...[
        DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: ranks[cooking],
            style: ui.txt(16),
            dropdownColor: ui.p.surfaceRaised,
            iconEnabledColor: ui.p.primaryBright,
            items: [
              for (final rank in _tiers)
                DropdownMenuItem(value: rank, child: Text('Rank  ·  $rank')),
            ],
            onChanged: (rank) {
              if (rank != null) changeSource(() => ranks[cooking] = rank);
            },
          ),
        ),
      ],
      AppTooltip(
        message:
            'Cooking and Alchemy each get half your total CP, rounded down.',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 19,
              color: ui.p.primaryBright,
            ),
            const SizedBox(width: 8),
            Text(
              '$cap boxes a day',
              style: ui.txt(16, color: ui.p.primaryBright),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _availability(_BoxLine line, {bool main = false}) {
    final food = line.food;
    if (held) {
      return InventoryCountBadge(
        owned: food.stock.toDouble(),
        density: MarketBadgeDensity.comfortable,
      );
    }
    if (making) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 18, color: ui.good),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              main ? 'All ingredients available' : 'Available',
              style: ui.txt(14, color: ui.good),
            ),
          ),
        ],
      );
    }
    return MarketCountBadges(
      stock: food.listed,
      preorders: details ? food.data['orders'] : null,
      density: MarketBadgeDensity.comfortable,
      alignment: WrapAlignment.end,
    );
  }

  String get _verb => held
      ? 'Pack'
      : making
      ? cooking
            ? 'Cook'
            : 'Make'
      : 'Buy';
  String _boxLabel(_BoxLine line) =>
      '${line.boxes} ${line.food.tier} ${line.boxes == 1 ? 'box' : 'boxes'}';

  Widget _rows(int length, bool paired, Widget Function(int) row) =>
      SliverList.builder(
        itemCount: paired ? (length + 1) ~/ 2 : length,
        itemBuilder: (context, i) {
          if (!paired) return row(i);
          final k = i * 2;
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: row(k)),
                const SizedBox(width: 12),
                Expanded(
                  child: k + 1 < length ? row(k + 1) : const SizedBox.shrink(),
                ),
              ],
            ),
          );
        },
      );

  Widget _shortRow(_BoxLine line, int index, {bool main = false}) {
    final food = line.food;
    final count = _num(line.boxes * food.per);
    final sale = main ? sales[food] : null;
    return _item(
      food.name,
      main ? 'summary' : 'compare',
      Padding(
        padding: EdgeInsets.only(bottom: main ? 0 : 7),
        child: ui.clickable(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                ui.art(food.name, main ? 46 : 42),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(food.name, style: ui.txt(main ? 17 : 16)),
                      const SizedBox(height: 5),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 4,
                        children: [
                          if (!main)
                            Text(
                              '$_verb $count',
                              style: ui.txt(15, color: ui.p.primaryBright),
                            ),
                          if (line.boxes > 0 && (main || line.boxes < cap))
                            Text(_boxLabel(line), style: ui.muted(14)),
                          if (!main || !making) _availability(line),
                          if (sale != null)
                            MarketCountBadges(
                              stock: food.listed,
                              preorders: food.demand,
                              compactNumbers: true,
                            )
                          else if (!main && sellInstead(line))
                            Text(
                              'Market pays more',
                              style: ui.txt(14, color: ui.gold),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (main)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (line.boxes > 0)
                        Text(
                          '$_verb $count',
                          style: ui.txt(18, color: ui.p.primaryBright),
                        ),
                      if (sale != null)
                        Text(
                          'Sell ×${_num(sale.units)}',
                          key: ValueKey('imperial-sale-${food.id}'),
                          style: ui.txt(17, color: ui.good),
                        ),
                      if (making)
                        ui.caption('≈ ${_num(food.crafts(line.boxes))} crafts'),
                    ],
                  )
                else
                  ui.money(
                    line.net,
                    size: 18,
                    color: line.net > 0 ? ui.good : ui.bad,
                  ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right, size: 19, color: ui.p.textMuted),
              ],
            ),
          ),
          () {
            if (making && !details && line.net > 0) {
              pinned[cooking] = food;
              expanded = true;
              calculate();
              if (page.hasClients && MediaQuery.disableAnimationsOf(context)) {
                page.jumpTo(0);
              } else if (page.hasClients) {
                page.animateTo(
                  0,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                );
              }
            } else {
              jump(
                food,
                boxes: (main || (_trial && !held && !making)) && line.boxes > 0
                    ? line.boxes
                    : null,
              );
            }
          },
          key: ValueKey('${main ? 'plan' : 'compare'}-${food.id}'),
          index: index,
        ),
      ),
      amount: line.boxes * food.per + (sale?.units ?? 0),
    );
  }

  Widget _item(String name, String id, Widget child, {int? amount}) =>
      widget.market.itemSources(name, 'imperial-$id', child, quantity: amount);

  Widget _stockBadges(Map input, int need) {
    final owned = math.min(need, input['owned'] as int);
    final listed = input['listings'] as int;
    final npc = input['vendor'] != null && need - owned > listed;
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        if (owned > 0) InventoryCountBadge(owned: owned.toDouble()),
        if (need > owned)
          MarketCountBadges(
            stock: input['stock'] as int?,
            preorders: null,
            npc: npc,
            showMarket: !npc || listed > 0,
            compactNumbers: true,
          ),
      ],
    );
  }

  Widget _shoppingBadge(Map input, int crafts) {
    final need = crafts * (input['amount'] as int);
    return _item(
      input['name'],
      'source',
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.market.art(input['name'], 34),
          const SizedBox(width: 5),
          Flexible(child: _stockBadges(input, need)),
        ],
      ),
      amount: need,
    );
  }

  Widget _shoppingRows(_BoxLine line, {required bool open}) {
    final crafts = line.food.crafts(line.boxes);
    return _ingredientGrid(line.food.inputs!, (input) {
      final need = crafts * (input['amount'] as int);
      return _ingredientCell(
        input['name'],
        open ? 'shopping' : 'source',
        amount: need,
        badges: StudioEntrance(
          page: open,
          distance: 4,
          // Measure both modes so switching does not move Compare dishes.
          child: IndexedStack(
            index: open ? 1 : 0,
            alignment: AlignmentDirectional.centerStart,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('×${_num(need)}', style: ui.txt(15)),
                  _stockBadges(input, need),
                ],
              ),
              _shopping(input, crafts),
            ],
          ),
        ),
      );
    });
  }

  Widget _ingredientCell(
    String name,
    String source, {
    required Widget badges,
    int? amount,
    int? showQuantity,
  }) => _item(
    name,
    source,
    Row(
      children: [
        widget.market.art(name, 40),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                showQuantity == null ? name : '$name  ×${_num(showQuantity)}',
                style: ui.txt(16),
              ),
              const SizedBox(height: 4),
              badges,
            ],
          ),
        ),
      ],
    ),
    amount: amount,
  );

  Widget _ingredientGrid(List<Map> inputs, Widget Function(Map) cell) =>
      LayoutBuilder(
        builder: (context, bounds) {
          const gap = 14.0;
          final scale = math.max(
            1.0,
            MediaQuery.textScalerOf(context).scale(16) / 16,
          );
          final room = ((bounds.maxWidth + gap) / (52 + 163 * scale + gap))
              .floor();
          final columns = inputs.length == 4 && room >= 4
              ? 4
              : room.clamp(1, inputs.length == 4 ? 2 : 3);
          final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            key: const ValueKey('imperial-ingredient-grid'),
            spacing: gap,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final m in inputs) SizedBox(width: width, child: cell(m)),
            ],
          );
        },
      );

  Widget _shoppingTotals(_BoxLine line) {
    final item = line.food;
    final crafts = item.crafts(line.boxes);
    final ownedValue = item.inputs!.fold<int>(0, (total, input) {
      final units = crafts * (input['amount'] as int);
      final used = math.min(units, input['owned'] as int);
      if (used == 0) return total;
      // The top-up is bought first; only the remaining price levels value
      // the held ingredients. Both portions together equal the quoted cost.
      final levels = input['levels'] as List;
      return total + _depth(levels, units) - _depth(levels, units - used);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        ui.rule(),
        const SizedBox(height: 10),
        Wrap(
          spacing: 24,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final v in [
              ('Ingredients', line.cost),
              ('Packing', _packing(line.boxes)),
              ('Payout', line.pay),
              if (ownedValue > 0) ('To buy', line.cost - ownedValue),
            ])
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ui.caption(v.$1),
                  const SizedBox(height: 3),
                  ui.money(v.$2, size: 16),
                ],
              ),
            ui.caption('≈ ${_num(crafts)} crafts'),
            ui.caption('${_num(item.yieldRate)} per craft'),
            MarketCountBadges(
              stock: item.listed,
              preorders: item.data['orders'],
              density: MarketBadgeDensity.comfortable,
            ),
            if (item.sold != null)
              ui.caption('${_num(item.sold!)} sold in 7 days'),
          ],
        ),
      ],
    );
  }

  void _sendTarget(String name, int? amount) {
    final entry = widget.market.recipes[name];
    if (entry == null) return;
    widget.market.widget.itemActions?.openPlannerTarget?.call(
      PlannerTargetRequest(
        mode: entry.owner.mode,
        exactName: name,
        quantity: amount,
        variantId: entry.owner.selectedRecipeVariantId(name),
      ),
    );
  }

  Widget _shoppingTransition(Widget child) => !motionAllowed(context)
      ? child
      : AnimatedSize(
          alignment: Alignment.topLeft,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: child,
        );

  Widget _cookCard(_BoxLine line, String heading, Widget seals) {
    final item = line.food;
    final crafts = item.crafts(line.boxes);
    final units = item.per * line.boxes;
    final open = expanded;
    final target = ui.action(
      Icons.playlist_add_check,
      RecipeBookCallingContext.planner.targetLabel,
      () => widget.market.openEstimate(
        item.name,
        units,
        crafts,
        item.inputs!,
        source: 'Imperial',
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final scale = math.max(
          1.0,
          MediaQuery.textScalerOf(context).scale(16) / 16,
        );
        final split = bounds.maxWidth >= 985 * scale;
        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(heading, style: ui.txt(20)),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ui.caption('Est. profit'),
                    ui.money(line.net, size: 22, color: ui.good),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            _item(
              item.name,
              'pick',
              ui.clickable(
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 9,
                    horizontal: 10,
                  ),
                  child: Row(
                    children: [
                      widget.market.art(item.name, 48),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 7,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(item.name, style: ui.txt(18)),
                                Text(
                                  '×${_num(units)}',
                                  style: ui.txt(17, color: ui.p.primaryBright),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(_boxLabel(line), style: ui.muted(14)),
                                _availability(line),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (split || bounds.maxWidth > 500 * scale)
                        Text(
                          split
                              ? (open ? 'Show stock' : 'Shopping list')
                              : 'Ingredients',
                          style: ui.txt(15, color: ui.p.primaryBright),
                        ),
                      Icon(
                        split
                            ? (open ? Icons.chevron_left : Icons.chevron_right)
                            : (open ? Icons.expand_less : Icons.expand_more),
                        color: ui.p.primaryBright,
                      ),
                    ],
                  ),
                ),
                () => setState(() => expanded = !open),
                key: ValueKey('plan-${item.id}'),
                index: 1,
              ),
              amount: units,
            ),
            const SizedBox(height: 4),
            if (split)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [seals, target],
              )
            else
              _shoppingTransition(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        seals,
                        if (open)
                          target
                        else
                          for (final m in item.inputs!)
                            _shoppingBadge(m, crafts),
                      ],
                    ),
                    if (open) ...[
                      const SizedBox(height: 6),
                      _shoppingRows(line, open: true),
                    ],
                  ],
                ),
              ),
          ],
        );
        return Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: (split ? 1310 : 740) * scale),
            child: ui.surface(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (split)
                    Row(
                      key: const ValueKey('imperial-split-recipe'),
                      children: [
                        SizedBox(width: 444 * scale, child: summary),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: ui.p.trim.withAlpha(100),
                                ),
                              ),
                            ),
                            child: _shoppingRows(line, open: open),
                          ),
                        ),
                      ],
                    )
                  else
                    summary,
                  if (details) _shoppingTotals(line),
                ],
              ),
              tinted: true,
              padding: const EdgeInsets.fromLTRB(15, 11, 12, 8),
            ),
          ),
        );
      },
    );
  }

  Widget _unavailable(_Offer item, int index) {
    final base = item.data['base'] as String;
    final target = item.name == base ? item.name : base;
    final canPlan = widget.market.recipes.containsKey(target);
    final missing = blocked[item]!;
    return _item(
      target,
      'blocked-${item.id}',
      Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: ui.clickable(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            child: Row(
              children: [
                widget.market.art(item.name, 42),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name, style: ui.txt(16)),
                      Text(missing, style: ui.txt(14, color: ui.gold)),
                    ],
                  ),
                ),
                if (canPlan)
                  Icon(
                    Icons.menu_book_outlined,
                    size: 19,
                    color: ui.p.textMuted,
                  ),
              ],
            ),
          ),
          () => _openSource(item),
          index: index,
        ),
      ),
    );
  }

  void _openSource(_Offer item) {
    setState(() => sourceInfo = sourceInfo?.id == item.id ? null : item);
  }

  Widget _why(_Offer item) {
    final base = item.data['base'] as String;
    final rec = widget.market.recipes[base];
    final ingredients =
        (item.data['recipe'] as List?)?.cast<Map>() ?? const <Map>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ui.surface(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 18,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(base, style: ui.txt(16)),
                if (rec != null)
                  ui.action(
                    Icons.playlist_add_check,
                    RecipeBookCallingContext.planner.targetLabel,
                    () => _sendTarget(base, null),
                  ),
              ],
            ),
            if (ingredients.isNotEmpty)
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final it in ingredients)
                    _item(
                      it['name'],
                      'short-${item.id}',
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          widget.market.art(it['name'], 32),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              "${it['name']} ×${it['qty']}",
                              style: ui.txt(14),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
        padding: const EdgeInsets.all(12),
      ),
    );
  }

  Widget _planBoard(bool tight) {
    final boxes = plan.fold<int>(0, (a, l) => a + l.boxes),
        pay = plan.fold<int>(0, (a, l) => a + l.pay),
        cost = plan.fold<int>(0, (a, l) => a + l.cost),
        pack = plan.fold<int>(0, (a, l) => a + _packing(l.boxes));
    final sold = sales.values.fold<int>(0, (total, sale) => total + sale.net);
    final total = pay - cost - pack + sold;
    final rows = [
      ...plan,
      for (final item in sales.keys)
        if (!plan.any((l) => l.food == item)) item.line(0),
    ];
    final payoutLabel = sold > 0
        ? boxes == 0
              ? 'Sell after tax'
              : 'Total payout'
        : held
        ? 'Payout after packing'
        : 'Estimated profit';
    final heading = pinned[cooking] != null
        ? 'Your pick'
        : sold > 0
        ? boxes == 0
              ? 'Sell as is'
              : 'Pack & sell'
        : held
        ? 'Ready to pack'
        : making
        ? cooking
              ? 'What to cook'
              : 'What to craft'
        : 'What to buy';
    final seals = sold > 0 && boxes == 0
        ? const SizedBox.shrink()
        : pinned[cooking] == null
        ? TextButton(
            key: const ValueKey('seal-link'),
            onPressed: () => widget.onSeals(cooking ? 890061 : 890062, boxes),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/opportunities/items/${cooking ? 890061 : 890062}.webp',
                  width: 26,
                  height: 26,
                ),
                const SizedBox(width: 6),
                Text(
                  '$boxes ${boxes == 1 ? 'seal' : 'seals'}',
                  style: ui.txt(15, color: ui.gold),
                ),
                Icon(Icons.chevron_right, size: 18, color: ui.gold),
              ],
            ),
          )
        : ui.action(Icons.replay, 'Reset', () {
            pinned.remove(cooking);
            calculate();
          });
    if (making && plan.isNotEmpty) return _cookCard(plan.first, heading, seals);
    if (slowOnly && blocked.isNotEmpty && rows.isEmpty) {
      return Text(
        'No profitable boxes ready',
        style: ui.txt(17, color: ui.gold),
      );
    }
    if (!details && rows.isNotEmpty) {
      return ui.surface(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 18,
              runSpacing: 6,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 14,
                  children: [
                    Text(heading, style: ui.txt(20)),
                    seals,
                  ],
                ),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ui.caption(payoutLabel),
                    ui.money(total, size: 24, color: ui.good),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, b) {
                final logical =
                    b.maxWidth / MediaQuery.textScalerOf(context).scale(1);
                final cols = math.min(
                  rows.length,
                  math.max(1, (logical / 380).floor()),
                );
                return Column(
                  children: [
                    for (var start = 0; start < rows.length; start += cols) ...[
                      if (start > 0) const SizedBox(height: 8),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < cols; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(
                                child: start + i < rows.length
                                    ? _shortRow(rows[start + i], 1, main: true)
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
        tinted: true,
        padding: const EdgeInsets.fromLTRB(15, 9, 15, 15),
      );
    }
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ui.section(heading, other: seals),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          ui.caption(
            cap == 0
                ? 'Enter your CP.'
                : held
                ? (ranked.isEmpty
                      ? 'No complete boxes for these filters.'
                      : 'Pre-orders pay more for these items.')
                : 'No profitable boxes available for these filters.',
          ),
        if (sales.isNotEmpty)
          for (final l in rows)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: _shortRow(l, 1, main: true),
            )
        else
          for (final l in plan)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: ui.clickable(
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                  child: Row(
                    children: [
                      ui.art(l.food.name, 48),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.food.name,
                              style: ui.txt(17, weight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_boxLabel(l)}  ·  ${l.food.per} each',
                              style: ui.muted(14),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        fit: FlexFit.loose,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _availability(l, main: true),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${held
                                ? 'Pack'
                                : making
                                ? cooking
                                      ? 'Cook'
                                      : 'Make'
                                : 'Buy'} ${_num(l.boxes * l.food.per)}',
                            style: ui.txt(
                              19,
                              color: ui.p.primaryBright,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (making)
                            ui.caption(
                              '≈ ${_num(l.food.crafts(l.boxes))} crafts',
                            )
                          else if (details && !held)
                            ui.money(l.cost, size: 14, color: ui.p.textMuted),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right,
                        size: 19,
                        color: ui.p.textMuted,
                      ),
                    ],
                  ),
                ),
                () => jump(l.food, boxes: l.boxes),
                index: 1,
                key: ValueKey('plan-${l.food.id}'),
              ),
            ),
        if (details && plan.isNotEmpty) ...[
          const SizedBox(height: 12),
          ui.caption(
            'L  →  Imperial ${cooking ? 'Cuisine' : 'Alchemy'}  →  Imperial Crafting Delivery',
          ),
        ],
      ],
    );
    final totals = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (details && (boxes > 0 || sold == 0)) ...[
          ui.row('NPC pays', ui.money(pay, size: 16)),
          if (!held)
            ui.row(
              making
                  ? 'Ingredients'
                  : cooking
                  ? 'Food'
                  : 'Elixirs',
              ui.money(-cost, size: 16, color: ui.p.textMuted),
            ),
          ui.row('Packing', ui.money(-pack, size: 16, color: ui.p.textMuted)),
          if (sold > 0) ui.row('Sell after tax', ui.money(sold, size: 16)),
          const SizedBox(height: 8),
          ui.rule(),
          const SizedBox(height: 8),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(payoutLabel, style: ui.txt(17)),
            ui.money(total, size: 28, color: total >= 0 ? ui.good : ui.bad),
          ],
        ),
      ],
    );
    return ui.surface(
      tight
          ? Column(children: [list, const SizedBox(height: 18), totals])
          : Row(
              children: [
                Expanded(flex: 16, child: list),
                const SizedBox(width: 26),
                Expanded(flex: 10, child: totals),
              ],
            ),
      tinted: true,
    );
  }

  Widget _line(_BoxLine? line, bool tight, int index) {
    final o = line?.food;
    Widget val(String header, String value, int flex, {Color? color}) =>
        Expanded(
          flex: flex,
          child: Text(
            line == null ? header : value,
            textAlign: TextAlign.right,
            style: line == null ? ui.muted(14) : ui.txt(16, color: color),
          ),
        );
    final lead = o == null
        ? ui.caption(cooking ? 'Dish' : 'Elixir')
        : Row(
            children: [
              ui.art(o.name, 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.name, style: ui.txt(16, weight: FontWeight.w700)),
                    if (sellInstead(line!))
                      Text(
                        'Market pays more',
                        style: ui.txt(14, color: ui.gold),
                      ),
                    if (tight || details || line.boxes < cap) ...[
                      const SizedBox(height: 3),
                      Text(
                        tight
                            ? '${line.boxes} ${o.tier} boxes  ·  ×${_num(line.boxes * o.per)}'
                            : line.boxes < cap
                            ? '${line.boxes} ${o.tier} boxes'
                            : '${o.tier}  ·  ${o.per} each',
                        style: ui.muted(14),
                      ),
                    ],
                    if (tight) ...[
                      const SizedBox(height: 4),
                      _availability(line),
                    ],
                  ],
                ),
              ),
            ],
          );
    final cell = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: line == null ? 9 : 10,
      ),
      child: Row(
        children: [
          Expanded(flex: 36, child: lead),
          if (!tight) ...[
            val(
              held
                  ? 'To pack'
                  : making
                  ? 'To make'
                  : 'To buy',
              line == null ? '' : _num(line.boxes * line.food.per),
              10,
            ),
            Expanded(
              flex: details ? 16 : 21,
              child: Align(
                alignment: Alignment.centerRight,
                child: line == null
                    ? ui.caption(
                        held
                            ? 'Owned'
                            : making
                            ? 'Ingredients'
                            : 'In stock',
                      )
                    : _availability(line),
              ),
            ),
            if (details)
              val(
                'Sold in 7 days',
                o?.sold == null ? '—' : _num(o!.sold!),
                14,
                color: o?.sold == 0 ? ui.bad : null,
              ),
            if (details && held)
              Expanded(
                flex: 11,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: line == null
                      ? ui.caption('Listed')
                      : MarketCountBadges(
                          stock: line.food.listed,
                          preorders: null,
                          compactNumbers: true,
                        ),
                ),
              )
            else if (details)
              val(
                making ? 'Ingredient cost' : 'Buy cost',
                line == null ? '' : _cash(line.cost),
                11,
                color: ui.p.textMuted,
              ),
          ],
          const SizedBox(width: 9),
          SizedBox(
            width: tight ? 115 : 132,
            child: Align(
              alignment: Alignment.centerRight,
              child: line == null
                  ? ui.caption(held ? 'Payout' : 'Profit')
                  : ui.money(
                      line.net,
                      size: 18,
                      color: line.net > 0 ? ui.good : ui.bad,
                    ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 20,
            child: line == null
                ? null
                : Icon(Icons.chevron_right, size: 19, color: ui.p.textMuted),
          ),
        ],
      ),
    );
    return line == null
        ? cell
        : Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: ui.clickable(
              cell,
              () => jump(
                line.food,
                boxes: _trial && !held && !making ? line.boxes : null,
              ),
              key: ValueKey('compare-${line.food.id}'),
              index: index,
            ),
          );
  }

  List<Widget> _detail(_Offer item, bool tight) {
    final sale = sales[item];
    final portion = sale == null
        ? null
        : plan.where((l) => l.food == item).firstOrNull;
    final count = math.min(
      portion?.boxes ?? selectedBatch ?? cap,
      math.min(cap, item.stock ~/ item.per),
    );
    final l = item.line(count);
    final rare = item.data['base'] != item.name;
    final recipe = item.inputs == null
        ? (item.data['recipe'] as List).cast<Map>()
        : [
            for (final m in item.inputs!)
              {...m, 'qty': m['amount'], 'stock': m['listings'], 'orders': 0},
          ];
    final short = recipe
        .where((it) => it['stock'] == 0 && it['vendor'] == null)
        .length;
    final buy = ui.surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ui.section(
            held
                ? sale != null && portion == null
                      ? 'Pack instead'
                      : 'Pack from inventory'
                : making
                ? 'Make & pack'
                : 'Buy & pack',
            other: Icon(Icons.inventory_2_outlined, color: ui.p.primaryBright),
          ),
          const SizedBox(height: 12),
          if (held)
            ui.caption(
              'Use ${_num(count * item.per)} owned · Original cost excluded',
            )
          else
            ui.row(
              making
                  ? '≈ ${_num(item.crafts(count))} crafts'
                  : 'Buy ${_num(count * item.per)}',
              ui.money(l.cost, size: 17),
            ),
          ui.row('Packing', ui.money(_packing(count), size: 17)),
          ui.row(_boxLabel(l), ui.money(l.pay, size: 17)),
          const SizedBox(height: 8),
          ui.rule(),
          const SizedBox(height: 8),
          ui.row(
            held ? 'After packing' : 'Profit',
            ui.money(l.net, size: 23, color: l.net > 0 ? ui.good : ui.bad),
          ),
          if ((_trial || count == cap) &&
              l.net > 0 &&
              sale == null &&
              !sellInstead(l) &&
              count == _compareLine(item).boxes) ...[
            const SizedBox(height: 14),
            AppButton(
              role: AppButtonRole.primary,
              onPressed: () {
                pinned[cooking] = item;
                calculate();
                jump(null);
              },
              child: Text(cooking ? 'Use this dish' : 'Use this elixir'),
            ),
          ],
        ],
      ),
      tinted: true,
    );
    final make = ui.surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ui.section(
            making
                ? 'Per craft'
                : cooking
                ? 'Cook & pack'
                : 'Craft & pack',
          ),
          const SizedBox(height: 15),
          if (rare) ...[
            Text('Rare result', style: ui.txt(16, color: ui.gold)),
            Text(item.data['base'], style: ui.txt(16)),
            const SizedBox(height: 12),
          ],
          if (making)
            ui.caption('≈ ${_num(item.yieldRate)} per craft · No bonus items')
          else if (short > 0)
            Text(
              '$short ${short == 1 ? 'ingredient' : 'ingredients'} out of stock',
              style: ui.txt(16, color: ui.bad),
            ),
          if (recipe.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final it in recipe)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _item(
                        it['name'],
                        'per-craft',
                        widget.market.art(it['name'], 40),
                      ),
                      Text('×${it['qty']}', style: ui.muted()),
                    ],
                  ),
              ],
            ),
          ] else
            ui.caption('No recipe recorded'),
        ],
      ),
    );
    final sell = ui.surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ui.section('Central Market'),
          const SizedBox(height: 12),
          if (sale != null) ...[
            Text(
              'Sell ×${_num(sale.units)}',
              style: ui.txt(17, color: ui.good),
            ),
            ui.row('Sell after tax', ui.money(sale.net, size: 17)),
            if (portion != null) ...[
              ui.row('After packing', ui.money(portion.net, size: 17)),
              ui.rule(),
              ui.row(
                'Total payout',
                ui.money(portion.net + sale.net, size: 20, color: ui.good),
              ),
            ],
          ] else if (direct(item, count) case final proceeds?) ...[
            ui.row('Sell after tax', ui.money(proceeds, size: 17)),
            Text(
              proceeds > l.pay - _packing(count)
                  ? 'Market pays more'
                  : 'Packing pays more',
              style: ui.txt(15, color: ui.gold),
            ),
          ],
          MarketCountBadges(
            stock: item.listed,
            preorders: item.data['orders'],
            density: MarketBadgeDensity.comfortable,
          ),
          ui.row(
            'Sold in 7 days',
            Text(item.sold == null ? '—' : _num(item.sold!), style: ui.txt(17)),
          ),
          const SizedBox(height: 8),
          ui.rule(),
          const SizedBox(height: 14),
          Text(
            item.data['orders'] == null
                ? 'Prices unavailable'
                : item.data['bid'] == null
                ? _noPreorders
                : 'Best pre-order  ${_num(item.data['bid'])}',
            style: ui.txt(16, color: ui.p.primaryBright),
          ),
        ],
      ),
    );
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: ui.action(Icons.arrow_back, 'All options', () => jump(null)),
      ),
      const SizedBox(height: 3),
      Row(
        children: [
          _item(
            item.name,
            'title',
            widget.market.art(item.name, 60),
            amount: sale == null
                ? count * item.per
                : sale.units + (portion?.boxes ?? 0) * item.per,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: ui.txt(24, weight: FontWeight.w700)),
                const SizedBox(height: 5),
                ui.caption('${item.tier}  ·  ${item.per} per box'),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 22),
      if (tight) ...[
        buy,
        const SizedBox(height: 12),
        make,
        const SizedBox(height: 12),
        sell,
      ] else
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: buy),
              const SizedBox(width: 14),
              Expanded(child: make),
              const SizedBox(width: 14),
              Expanded(child: sell),
            ],
          ),
        ),
      if (recipe.isNotEmpty) ...[
        const SizedBox(height: 22),
        ui.heading(
          making
              ? 'Ingredients for ${_num(item.crafts(count))} crafts'
              : 'Ingredients per craft',
        ),
        const SizedBox(height: 12),
        ui.surface(
          _ingredientGrid(recipe, (it) {
            final crafts = making ? item.crafts(count) : 1;
            final quantity = (it['qty'] as int) * crafts;
            return _ingredientCell(
              it['name'],
              'recipe',
              amount: making ? quantity : null,
              showQuantity: quantity,
              badges: making
                  ? _shopping(it, crafts, detailed: true)
                  : it['vendor'] != null
                  ? Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        const NpcSourceMarker(),
                        ui.money(it['vendor'], size: 15),
                        ui.caption('each'),
                      ],
                    )
                  : MarketCountBadges(
                      stock: it['stock'],
                      preorders: it['orders'],
                      density: MarketBadgeDensity.comfortable,
                    ),
            );
          }),
          padding: const EdgeInsets.all(16),
        ),
      ],
      const SizedBox(height: 25),
    ];
  }
}
