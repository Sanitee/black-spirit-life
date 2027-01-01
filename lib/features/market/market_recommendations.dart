part of 'market_workspace.dart';

int _depth(List levels, int units) {
  var value = 0;
  for (final List level in levels) {
    final take = math.min(units, level[1] as int);
    units -= take;
    value += take * (level[0] as int);
    if (units == 0) return value;
  }
  throw StateError('Insufficient volume for this batch');
}

int _available(List levels) =>
    levels.fold<int>(0, (n, l) => n + ((l as List)[1] as int));

class _ExampleTrade {
  _ExampleTrade(this.record, {this.plan});
  final MarketBatchPlan? plan;
  final Map record;
  String get name => record['name'];
  late final List<Map> materials = (record['inputs'] as List).cast<Map>();
  late final List<List> bids = (record['bids'] as List).cast<List>();
  int get orders => _available(bids);
  int get stock => record['stock'];
  int? get weekly => record['volume'];
  bool get instant => orders > 0;
  double get rate => (record['yieldN'] as num).toDouble();
  int requiredUnits(Map m, int count) =>
      m['total'] as int? ?? count * (m['amount'] as int);

  // The shopping list and the held-cost comparison share the same allocation.
  // Never apply one formula's quantities to the entire split order.
  List<Map> materialsFor(int count, {int from = 0, int? selected}) {
    if (plan == null) return materials;
    final totals = <String, int>{}, previous = <String, int>{};
    final bases = <String, Set<String>>{};
    for (final batch in plan!.batches(selected ?? count)) {
      if (batch.start >= count) break;
      final target = batch.end <= from ? previous : totals;
      for (final item in batch.ingredients) {
        target[item.name] = (target[item.name] ?? 0) + item.units * batch.count;
        if (batch.end > from && item.base != null) {
          bases.putIfAbsent(item.name, () => {}).add(item.base!);
        }
      }
    }
    return [
      for (final m in materials)
        if (totals.containsKey(m['name']))
          {
            ...m,
            'total': totals[m['name']],
            if (bases.containsKey(m['name']))
              'bases': bases[m['name']]!.toList(),
            'owned': math.max(
              0,
              (m['owned'] as int) - (previous[m['name']] ?? 0),
            ),
          },
    ];
  }

  int cost(int count) =>
      plan?.cost(count) ??
      materials.fold<int>(0, (v, m) => v + expense(m, count));
  int expense(Map m, int count) => _depth(m['levels'], requiredUnits(m, count));
  int output(int count) => marketBatchOutput(count, rate);
  int gross(int count) => instant
      ? _depth(bids, output(count))
      : (record['ask'] as int) * output(count);
  int get takeHome => (record['takeHome'] as int?) ?? 85475;
  int payout(int count) => marketNetSilver(gross(count), takeHome);
  int held(Map m, int count) =>
      math.min((m['owned'] as int?) ?? 0, requiredUnits(m, count));
  int heldCost(int count) => materialsFor(count).fold<int>(0, (n, m) {
    final used = held(m, count);
    if (used == 0) return n;
    if (m['replaceable'] == null) return n + _depth(m['levels'], used);
    final purchased = requiredUnits(m, count) - used;
    return n + expense(m, count) - _depth(m['levels'], purchased);
  });
  int cash(int count) => cost(count) - heldCost(count);
  int profit(int count) => payout(count) - cost(count);

  /// Integer ceiling of the unit price that recovers all inputs after tax.
  /// Display this in whole silver, never with a compact rounded-down suffix.
  int breakEven(int count) {
    final numerator = BigInt.from(cost(count)) * BigInt.from(100000);
    final divisor = BigInt.from(takeHome) * BigInt.from(output(count));
    return ((numerator + divisor - BigInt.one) ~/ divisor).toInt();
  }

  /// An alternative to crafting, not a second deduction. Only an executable
  /// sale of every consumed inventory stack is comparable to this batch.
  int? sellHeld(int count) {
    var net = 0;
    for (final m in materialsFor(count)) {
      final used = held(m, count);
      if (used == 0) continue;
      final bids = m['buyers'] as List?;
      if (bids == null || _available(bids) < used) return null;
      net += marketNetSilver(_depth(bids, used), takeHome);
    }
    return net;
  }

  int get maxCrafts {
    if (plan != null) return plan!.limit;
    var max = record['limit'] as int;
    for (final m in materials) {
      max = math.min(max, _available(m['levels']) ~/ (m['amount'] as int));
    }
    if (instant) max = math.min(max, marketBatchCapacity(orders, rate));
    return max;
  }

  int fit([int? budget]) {
    if (plan != null) {
      return instant
          ? plan!.bestCount(rate, takeHome, [
              for (final b in bids) (b[0] as int, b[1] as int),
            ])
          : 1;
    }
    int hi = maxCrafts, lo = budget == null ? hi : 0;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (budget == null || cash(mid) <= budget) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}

class _IncomePreview extends StatefulWidget {
  const _IncomePreview({
    required this.active,
    required this.art,
    required this.showInventory,
    required this.market,
  });
  final _MarketWorkspaceState market;
  final bool active;
  final _Art art;
  final VoidCallback showInventory;
  @override
  State<_IncomePreview> createState() => _IncomePreviewState();
}

class _IncomePreviewState extends State<_IncomePreview> {
  final budget = TextEditingController(text: '300');
  final scroll = ScrollController();
  List<_ExampleTrade> items = [];
  _ExampleTrade? selected;
  bool buyersOnly = false;
  bool showLoss = false;
  int? custom;
  late _Desk ui;
  final query = TextEditingController(), searchFocus = FocusNode();
  _Supply supply = _Supply.stock;
  bool showDetails = false;
  bool compareHeld = false;
  void toggleHeldComparison() => setState(() => compareHeld = !compareHeld);
  Object? inputKey;
  final priced = <(_ExampleTrade, int, int)>[];
  final pickFeed = _PickFeed();
  String? selectedName;
  void refreshSelection(String name) => setState(() {
    selectedName = name;
    custom = null;
    compareHeld = false;
  });
  void updateTrial([VoidCallback? fn]) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      fn?.call();
      selectedName = null;
      custom = null;
      compareHeld = false;
    });
  }

  int get funds => (int.tryParse(budget.text) ?? 0) * 1000000;
  @override
  void initState() {
    super.initState();
    if (_trial) {
      if (widget.active) _readPicks();
      return;
    }
    rootBundle.loadString('assets/data/picks-preview.json').then((s) {
      if (mounted) {
        setState(
          () => items = [
            for (final entry in jsonDecode(s) as List) _ExampleTrade(entry),
          ],
        );
      }
    });
  }

  @override
  void didUpdateWidget(_IncomePreview old) {
    super.didUpdateWidget(old);
    if (_trial &&
        widget.active &&
        (!old.active || pickFeed.region != widget.market.region)) {
      _readPicks();
    }
  }

  void _readPicks({bool force = false}) {
    unawaited(
      pickFeed.read(widget.market, force: force).then((changed) {
        if (mounted && widget.active && changed) setState(() {});
      }),
    );
  }

  void retryPrices() => setState(() => _readPicks(force: true));

  @override
  void dispose() {
    pickFeed.cancel();
    budget.dispose();
    query.dispose();
    searchFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ui = _Desk(context.visualTheme, widget.art);
    if (_trial) return _board(context);
    if (items.isEmpty) return const SizedBox.shrink();
    final batch = {for (final m in items) m: m.fit(funds)};
    int net(_ExampleTrade m) => m.profit(batch[m]!);
    final list =
        items.where((m) => batch[m]! > 0 && (!buyersOnly || m.instant)).toList()
          ..sort((a, b) => net(b).compareTo(net(a)));
    final ready = list.where((m) => m.instant && net(m) > 0).toList(),
        later = list.where((m) => !m.instant && net(m) > 0).toList(),
        losses = list.where((m) => net(m) <= 0).toList();
    final focus = [...ready, ...later, if (showLoss) ...losses];
    final active = focus.contains(selected) ? selected : focus.firstOrNull;
    return LayoutBuilder(
      builder: (context, b) {
        final narrow =
            b.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 895;
        final rows = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final group in [ready, later, losses])
              if (group.isNotEmpty) ...[
                if (group != ready) const SizedBox(height: 19),
                if (group == losses)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ui.action(
                      showLoss ? Icons.expand_less : Icons.expand_more,
                      'At a loss  ·  ${losses.length}',
                      () => setState(() {
                        showLoss = !showLoss;
                        custom = null;
                      }),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 11),
                    child: ui.section(
                      group == ready ? 'Pre-orders' : 'List for sale',
                      other: ui.caption(
                        group == ready ? 'Net profit' : 'If sold',
                      ),
                    ),
                  ),
                if (group != losses || showLoss)
                  for (final (i, m) in group.indexed) ...[
                    _tradeRow(
                      m,
                      batch[m]!,
                      m == active,
                      i,
                      () => setState(() {
                        selected = m;
                        custom = null;
                      }),
                    ),
                    if (narrow && m == active)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: _detail(m, batch[m]!),
                      ),
                  ],
              ],
            if (list.isEmpty) ui.caption('No batches fit this budget.'),
          ],
        );
        return SingleChildScrollView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(
            narrow ? 16 : 30,
            28,
            narrow ? 16 : 30,
            30,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ui.heading('Market picks', trailing: ui.stamp('17:38')),
              const SizedBox(height: 20),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 22,
                runSpacing: 10,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ui.choice(
                        'Recommended',
                        true,
                        () {
                          setState(() {
                            selected = null;
                            custom = null;
                          });
                        },
                        icon: Icon(
                          Icons.auto_awesome_outlined,
                          size: 18,
                          color: ui.p.primaryBright,
                        ),
                      ),
                      ui.choice(
                        'My inventory',
                        false,
                        widget.showInventory,
                        icon: Icon(
                          Icons.inventory_2_outlined,
                          size: 18,
                          color: ui.p.textMuted,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ui.caption('Budget'),
                      const SizedBox(width: 9),
                      const SilverAmountContent(child: SizedBox.shrink()),
                      SizedBox(
                        width: 64,
                        child: TextField(
                          key: const ValueKey('budget-preview'),
                          controller: budget,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(5),
                          ],
                          style: ui.txt(18),
                          onChanged: (_) => setState(() {
                            custom = null;
                            selected = null;
                          }),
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
                      const SizedBox(width: 4),
                      Text('m', style: ui.txt(16, color: ui.p.textMuted)),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      buyersOnly = !buyersOnly;
                      selected = null;
                      custom = null;
                    }),
                    icon: Icon(
                      buyersOnly
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      size: 19,
                      color: ui.p.primaryBright,
                    ),
                    label: Text('Buyers only', style: ui.txt(15)),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              if (narrow || active == null)
                rows
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 12, child: rows),
                    const SizedBox(width: 26),
                    Expanded(
                      flex: 10,
                      child: StudioEntrance(
                        page: active.name,
                        distance: 16,
                        child: _detail(active, batch[active]!),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _tradeRow(
    _ExampleTrade m,
    int count,
    bool active,
    int index,
    VoidCallback tap,
  ) {
    final ordered = m.instant;
    final amount = m.profit(count);
    final cash = m.cash(count);
    final strong = amount <= 0
        ? ui.bad
        : ordered
        ? ui.good
        : ui.gold;
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active
                ? ui.p.primaryBright.withAlpha(205)
                : ui.p.trim.withAlpha(68),
          ),
        ),
        child: ui.clickable(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                _trial ? widget.market.art(m.name, 50) : ui.art(m.name, 50),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, style: ui.txt(17, weight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 7,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${!_trial || m.rate == 1 ? '' : '≈ '}${_num(m.output(count))} to sell',
                            style: ui.muted(14),
                          ),
                          _pickBadges(m.name, m.stock, m.orders),
                          if (_trial &&
                              !ordered &&
                              m.weekly != null &&
                              m.stock > m.weekly!)
                            Text('Slow sales', style: ui.muted(14)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    ui.money(amount, size: 19, color: strong),
                    if (!_trial || supply != _Supply.held) ...[
                      const SizedBox(height: 4),
                      Text(
                        _trial
                            ? (cash == 0
                                  ? 'From inventory'
                                  : 'Spend  ${_cash(cash)}')
                            : 'Cost  ${_cash(m.cost(count))}',
                        style: ui.muted(14),
                      ),
                    ],
                  ],
                ),
                const SizedBox(width: 9),
                Icon(
                  Icons.chevron_right,
                  size: 19,
                  color: active ? ui.p.primaryBright : ui.p.textMuted,
                ),
              ],
            ),
          ),
          tap,
          active: active,
          index: index,
          key: ValueKey('pick-${m.name}'),
        ),
      ),
    );
    return _pickTarget(m, count, 'pick-row', row);
  }

  Widget _detail(_ExampleTrade m, int recommended) {
    final max = m.plan?.limit ?? recommended;
    final n = (custom ?? recommended).clamp(1, max);
    final net = m.profit(n);
    final next = n < max ? m.profit(n + 1) - net : null;
    final autoAvailable =
        m.plan != null && m.instant && m.profit(recommended) > 0;
    final belowPeak =
        autoAvailable && n > recommended && net < m.profit(recommended);
    final materials = m.materialsFor(n);
    final batches = m.plan?.batches(n).toList() ?? const <MarketBatch>[];
    final color = net <= 0
        ? ui.bad
        : m.instant
        ? ui.good
        : ui.gold;
    final expanded = !_trial || showDetails;
    final each = expanded ? m.gross(n) / m.output(n) : 0.0;
    final yieldRate = formatQuantity(
      m.rate,
      fractionDigits: (m.rate * 10).round() == m.rate * 10 ? null : 3,
    );
    final ownedCost = m.heldCost(n);
    final purchaseCost = m.cash(n);
    final heldSale = _trial && expanded && ownedCost > 0 ? m.sellHeld(n) : null;
    final marketLimit = materials
        .where(
          (e) =>
              (e['source'] == 'Market' || (_trial && supply == _Supply.held)) &&
              ((e['bases'] as List?)?.length ?? 1) == 1 &&
              _available(e['levels']) ~/ (e['amount'] as int) == max &&
              !m.materials.any(
                (other) =>
                    other['name'] != e['name'] &&
                    (other['bases'] as List?)?.contains(
                          (e['bases'] as List?)?.first,
                        ) ==
                        true,
              ),
        )
        .firstOrNull;
    Widget threshold() => SilverAmountContent(
      child: Text(
        _num(m.breakEven(n)),
        key: const ValueKey('pick-break-even'),
        style: ui.txt(18, weight: FontWeight.w700),
      ),
    );
    Widget metric(String name, Widget value) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [ui.caption(name), const SizedBox(height: 4), value],
    );
    Widget step(IconData icon, int value) => QuietIconButton(
      key: ValueKey(value > n ? 'pick-increase' : 'pick-decrease'),
      tooltip: value > n ? 'Add one craft' : 'Remove one craft',
      visualDensity: VisualDensity.compact,
      iconSize: 19,
      icon: Icon(icon),
      color: ui.p.primaryBright,
      onPressed: value < 1 || value > max
          ? null
          : () => setState(() => custom = value),
    );
    return ui.surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, bounds) {
              final compact =
                  bounds.maxWidth / MediaQuery.textScalerOf(context).scale(1) <
                  408;
              return Row(
                children: [
                  _pickTarget(
                    m,
                    n,
                    'pick-icon',
                    _trial
                        ? widget.market.art(m.name, compact ? 48 : 61)
                        : ui.art(m.name, compact ? 48 : 61),
                  ),
                  SizedBox(width: compact ? 10 : 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _pickTarget(
                          m,
                          n,
                          'pick-title',
                          Text(
                            m.name,
                            style: ui
                                .txt(compact ? 19 : 21, weight: FontWeight.w700)
                                .copyWith(fontFamily: 'Georgia'),
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (_trial)
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              ProcessingMethodLabel(
                                m.record['method'],
                                style: ui.muted(),
                              ),
                              ui.caption(
                                '${m.rate == 1 ? '' : '≈ '}$yieldRate per craft',
                              ),
                            ],
                          )
                        else
                          ui.caption(m.record['method']),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  step(Icons.remove, n - 1),
                  if (_trial)
                    _CraftQuantity(
                      key: ValueKey((m.name, max, supply)),
                      count: n,
                      max: max,
                      ui: ui,
                      onChanged: (v) => setState(() => custom = v),
                    )
                  else
                    Text('×${_num(n)}', style: ui.txt(18)),
                  step(Icons.add, n + 1),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              _pickBadges(
                m.name,
                m.stock,
                m.orders,
                comfortable: MediaQuery.sizeOf(context).width > 1300,
              ),
              if (!m.instant)
                Text(_noPreorders, style: ui.txt(14, color: ui.gold)),
              if (autoAvailable)
                AppTooltip(
                  message:
                      'Best estimated profit · ${_num(recommended)} crafts',
                  child: ui.choice(
                    'Auto',
                    custom == null,
                    () => setState(() => custom = null),
                    icon: const Icon(Icons.autorenew, size: 18),
                  ),
                ),
              if (_trial)
                ui.action(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  expanded ? 'Hide details' : 'Show details',
                  () => setState(() => showDetails = !showDetails),
                ),
            ],
          ),
          const SizedBox(height: 9),
          if (_trial) ...[
            ui.rule(),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 10,
              children: [
                metric(
                  m.instant ? 'Estimated profit' : 'Profit if sold',
                  _silver(net, 'profit', size: 20, color: color),
                ),
                if (purchaseCost > 0)
                  metric('Spend', _silver(purchaseCost, 'spend', size: 20))
                else
                  metric(
                    'Inventory value',
                    _silver(ownedCost, 'held', size: 19),
                  ),
                metric('Break-even per item', threshold()),
              ],
            ),
            if (belowPeak || (next != null && next < 0))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(Icons.trending_down, color: ui.bad, size: 19),
                    Text(
                      belowPeak ? 'Compared with Auto' : 'Next craft',
                      style: ui.txt(15, color: ui.bad),
                    ),
                    _silver(
                      belowPeak ? net - m.profit(recommended) : next!,
                      belowPeak ? 'below-auto' : 'next',
                      size: 15,
                      color: ui.bad,
                    ),
                  ],
                ),
              ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    m.instant ? 'Estimated profit' : 'Profit if sold',
                    style: ui.txt(17),
                  ),
                ),
                _silver(net, 'profit', size: 27, color: color),
              ],
            ),
            const SizedBox(height: 9),
          ],
          AppRevealTransition(
            visible: expanded,
            expandVertically: true,
            child: expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (m.weekly != null) ...[
                        const SizedBox(height: 10),
                        ui.caption('${_cash(m.weekly!)} sold in 7 days'),
                      ],
                      const SizedBox(height: 8),
                      ui.rule(),
                      const SizedBox(height: 5),
                      ui.row(
                        '${m.rate == 1 ? '' : '≈ '}${_num(m.output(n))} × ${_num(each.round())}${m.instant && m.output(n) > m.bids.first[1] ? ' avg' : ''}',
                        _silver(m.gross(n), 'gross'),
                      ),
                      ui.row(
                        'After tax  ·  ${formatQuantity(m.takeHome / 1000, fractionDigits: m.takeHome % 100 == 0
                            ? 1
                            : m.takeHome % 10 == 0
                            ? 2
                            : 3)}%',
                        _silver(m.payout(n), 'payout'),
                      ),
                      if (ownedCost > 0)
                        _inventoryValue(
                          ownedCost,
                          heldSale,
                          usesBids: materials.any(
                            (e) =>
                                e['replaceable'] != null &&
                                m.requiredUnits(e, n) >
                                    (e['replaceable'] as int),
                          ),
                        ),
                      if (!_trial || purchaseCost > 0)
                        ui.row(
                          _trial ? 'Spend' : 'Materials',
                          _silver(-purchaseCost, 'purchases'),
                        ),
                      if (!_trial) ui.row('Break-even per item', threshold()),
                    ],
                  )
                : null,
          ),
          if (batches.length > 1) _batchRows(m, batches),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text('Ingredients', style: ui.txt(20, weight: FontWeight.w700)),
              if (_trial &&
                  widget.market.widget.itemActions?.openPlannerTarget != null)
                ui.action(
                  Icons.playlist_add_check,
                  RecipeBookCallingContext.planner.targetLabel,
                  () => widget.market.openPick(m, n),
                ),
              if (!_trial) ui.caption('Batch cost'),
            ],
          ),
          const SizedBox(height: 8),
          for (final e in materials)
            if (_trial)
              _materialRow(m, e, n, e == marketLimit ? max : null)
            else
              widget.market.itemSources(
                e['name'],
                'pick-ingredient',
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: widget.market.art(e['name'], 39),
                  title: Text(
                    "${e['name']}  ×${_num((e['amount'] as int) * n)}",
                    style: ui.txt(16),
                  ),
                  subtitle: switch (e['source']) {
                    'Market' => MarketCountBadges(
                      stock: _available(e['levels']),
                      preorders: null,
                      compactNumbers: true,
                    ),
                    'NPC' => const NpcSourceMarker(),
                    _ => Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InventoryCountBadge(
                          owned: widget.market.ownedFor(e['name']),
                        ),
                        ui.caption('Market value'),
                      ],
                    ),
                  },
                  trailing: ui.money(m.expense(e, n), size: 15),
                ),
                quantity: (e['amount'] as int) * n,
              ),
          if (!_trial && marketLimit != null) ...[
            const SizedBox(height: 7),
            Text(
              '${marketLimit['name']} limits this batch to ${_num(max)} crafts.',
              style: ui.txt(15, color: ui.gold),
            ),
          ],
        ],
      ),
      tinted: true,
    );
  }
}
