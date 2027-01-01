part of 'market_workspace.dart';

/// One draft per window, shared by Craft Profile and the title shortcut.
/// Only an open calculator subscribes to prices or inventory.
final class FailstackSession {
  int base = 100;
  int goal = 200;
  bool useOwned = true;
  final overrides = <String, int>{};

  Future<void> open(
    BuildContext context, {
    required ThemeSpec spec,
    required PlannerApplicationController app,
    required SharedMarketRepository market,
  }) => showDialog<void>(
    context: context,
    animationStyle: motionAllowed(context) ? null : AnimationStyle.noAnimation,
    builder: (_) => ThemeSpecScope(
      spec: spec,
      child: Theme(
        data: spec.materialTheme(),
        child: _DevourDialog(inputs: this, app: app, market: market),
      ),
    ),
  );
}

typedef _StackQuote = ({
  int base,
  int goal,
  DateTime now,
  Duration age,
  Map<String, OpportunityMarketItem> items,
  Map<String, int> owned,
});

DevourPlan _optimizeStack(_StackQuote q) => planDevour(
  start: q.base,
  target: q.goal,
  items: q.items,
  now: q.now,
  maxAge: q.age,
  owned: q.owned,
);

class _DevourDialog extends StatefulWidget {
  const _DevourDialog({
    required this.inputs,
    required this.app,
    required this.market,
  });
  final FailstackSession inputs;
  final PlannerApplicationController app;
  final SharedMarketRepository market;

  @override
  State<_DevourDialog> createState() => _DevourDialogState();
}

class _DevourDialogState extends State<_DevourDialog> {
  FailstackSession get inputs => widget.inputs;
  late _Desk ui;
  late final books = DevourMarket(widget.market, widget.app);
  late final base = TextEditingController(text: inputs.base.toString());
  late final goal = TextEditingController(text: inputs.goal.toString());
  final held = <String, TextEditingController>{};
  bool details = false;
  bool expanded = false;
  int revision = 0;
  DevourPlan? plan;
  bool failed = false;

  int get from => int.tryParse(base.text) ?? 0;
  int get to => int.tryParse(goal.text) ?? 0;
  bool get valid => from >= 100 && to <= 350 && to > from;
  int owned(String id) => inputs.overrides[id] ?? books.owned[id] ?? 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ui = _Desk(
      context.visualTheme,
      (name, size) =>
          ModeItemIcon(controller: widget.app.active, name: name, size: size),
    );
  }

  @override
  void initState() {
    super.initState();
    books.addListener(_calculate);
    unawaited(books.load(from, to));
  }

  @override
  void dispose() {
    books.dispose();
    base.dispose();
    goal.dispose();
    for (final c in held.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _edit(String _) {
    if (valid) {
      inputs.base = from;
      inputs.goal = to;
    }
    // Same tier edits reuse the in-flight request.
    unawaited(
      books.load(from, to, debounce: const Duration(milliseconds: 145)),
    );
    setState(() {});
  }

  void _calculate({bool editingInventory = false}) async {
    final current = ++revision;
    setState(() {
      // Avoid collapsing the route underneath the user while the worker
      // updates the same listing snapshot with a new inventory amount.
      if (!editingInventory) plan = null;
      failed = false;
    });
    if (!valid || books.loading) return;
    final q = (
      base: from,
      goal: to,
      items: books.items,
      now: books.now,
      age: books.maxAge,
      owned: inputs.useOwned
          ? {...books.owned, ...inputs.overrides}
          : const <String, int>{},
    );
    try {
      final result = await compute(
        _optimizeStack,
        q,
        debugLabel: 'Devour prices',
      );
      if (mounted && revision == current) setState(() => plan = result);
    } catch (error, trace) {
      if (!mounted || revision != current) return;
      debugPrint('Devour calculation failed: $error\n$trace');
      setState(() {
        plan = null;
        failed = true;
      });
    }
  }

  Widget _art(String id, double size) {
    final file = devourArtwork(id);
    return file == null
        ? ui.art(devourItemNames[id]!, size)
        : ItemIconFrame(
            size: size,
            child: Image.asset(file, fit: BoxFit.contain),
          );
  }

  Widget _money(int value, {bool total = false}) => OpportunitySilverAmount(
    value: value,
    wholeSilver: true,
    showIcon: true,
    initiallyExpanded: total,
    style: ui.txt(
      total ? 21 : 16,
      weight: FontWeight.w700,
      color: total ? ui.gold : ui.p.text,
    ),
  );

  Widget _number(
    String key,
    String label,
    TextEditingController text,
    ValueChanged<String> change, {
    bool stock = false,
  }) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return SizedBox(
      width: (stock ? 64 : 60) * scale.clamp(1.0, 2.0),
      child: Semantics(
        label: label,
        child: TextField(
          key: ValueKey('devour-$key'),
          controller: text,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(stock ? 5 : 3),
          ],
          onChanged: change,
          onTap: () => text.selection = TextSelection(
            baseOffset: 0,
            extentOffset: text.text.length,
          ),
          style: ui.txt(stock ? 15 : 20, color: ui.p.primaryBright),
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: ui.p.trimBright),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: ui.p.primaryBright),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls() => Wrap(
    spacing: 16,
    runSpacing: 10,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ui.caption('Base stack'),
          const SizedBox(width: 8),
          _number('base', 'Base stack', base, _edit),
        ],
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ui.caption('Target'),
          const SizedBox(width: 8),
          _number('goal', 'Target stack', goal, _edit),
        ],
      ),
      ui.choice(
        'Use inventory',
        inputs.useOwned,
        () {
          inputs.useOwned = !inputs.useOwned;
          _calculate(editingInventory: true);
        },
        icon: Icon(
          inputs.useOwned ? Icons.check_box : Icons.check_box_outline_blank,
          size: 18,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final result = plan;
    final busy = valid && !failed && result == null;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    return Dialog(
      key: const ValueKey('devour-calculator'),
      backgroundColor: ui.p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      elevation: 0,
      // Keep both fields stationary when a partial number hides the result.
      alignment: Alignment.topCenter,
      insetPadding: EdgeInsets.fromLTRB(
        14,
        (MediaQuery.sizeOf(context).height * .115).clamp(14.0, 126.0),
        14,
        14,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: largeText ? 960 : 836,
          maxHeight: 840,
        ),
        child: ui.surface(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ui.heading(
                'Failstacks',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ModeMarketRegionSelector(widget.app.active),
                    const SizedBox(width: 4),
                    QuietIconButton(
                      tooltip: 'Refresh prices',
                      icon: const Icon(Icons.refresh_rounded, size: 21),
                      onPressed: () {
                        if (valid) {
                          unawaited(books.load(from, to, forceRefresh: true));
                        }
                      },
                    ),
                    QuietIconButton(
                      tooltip: 'Close calculator',
                      icon: const Icon(Icons.close, size: 21),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          _controls(),
                          if (result != null && result.steps.isNotEmpty)
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ui.caption('Cost'),
                                _money(result.totalSilver, total: true),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        valid
                            ? "Exclude Valks’ Cry and Adventure Log bonuses."
                            : from < 100 || from >= 350
                            ? 'Base stack must be 100–349.'
                            : 'Choose a target above $from, up to 350.',
                        style: valid ? ui.muted(13) : ui.txt(14, color: ui.bad),
                      ),
                      const SizedBox(height: 14),
                      if (busy)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          child: Center(
                            child: Text(
                              books.loading
                                  ? 'Checking prices…'
                                  : 'Comparing Origins…',
                              style: ui.muted(16),
                            ),
                          ),
                        )
                      else if (failed)
                        Text(
                          'Couldn’t compare Origins. Refresh prices to retry.',
                          style: ui.txt(15, color: ui.bad),
                        )
                      else if (result != null) ...[
                        if (result.unknownIds.isNotEmpty ||
                            books.failedIds.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              result.unknownIds.isEmpty
                                  ? 'Refresh failed. Using recent prices.'
                                  : books.staleIds.isNotEmpty
                                  ? 'Prices expired. Refresh for a full comparison.'
                                  : 'Some prices are missing. Only confirmed listings are included.',
                              style: ui.txt(14, color: ui.gold),
                            ),
                          ),
                        if (result.steps.isEmpty)
                          Text(
                            result.unknownIds.isEmpty
                                ? 'Not enough in stock for the first step.'
                                : 'No confirmed route. Try refreshing prices.',
                            style: ui.txt(16),
                          )
                        else ...[
                          if (!result.reached)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                'Available now up to +${result.end} · Target +${result.target}',
                                style: ui.txt(15, color: ui.gold),
                              ),
                            ),
                          _route(result),
                        ],
                      ],
                      if (valid) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ui.action(
                            details ? Icons.expand_less : Icons.expand_more,
                            'Market & inventory',
                            () => setState(() => details = !details),
                          ),
                        ),
                        if (details)
                          StudioEntrance(
                            key: const ValueKey('devour-stock'),
                            page: 'stock',
                            child: _details(),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(19, 15, 19, 12),
        ),
      ),
    );
  }

  Widget _route(DevourPlan result) {
    final groups = <List<DevourStep>>[];
    for (final step in result.steps) {
      if (groups.isEmpty || groups.last.last.itemId != step.itemId) {
        groups.add([step]);
      } else {
        groups.last.add(step);
      }
    }
    final shopping = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ui.section(
          result.totalSilver == 0 ? 'From inventory' : 'Shopping list',
        ),
        const SizedBox(height: 8),
        for (final supply in result.supplies)
          _item(supply.itemId, [
            if (supply.toBuy > 0)
              BuyCountBadge(
                quantity: supply.toBuy.toDouble(),
                emphasized: true,
              ),
            if (supply.ownedUsed > 0)
              InventoryCountBadge(
                owned: supply.ownedUsed.toDouble(),
                showLabel: true,
                density: MarketBadgeDensity.comfortable,
              ),
            if (supply.toBuy > 0)
              MarketCountBadges(
                stock: books.items[supply.itemId]?.stockFor(
                  books.now,
                  books.maxAge,
                ),
                preorders: books.items[supply.itemId]?.preorderCount,
                compactNumbers: true,
              ),
            if (supply.toBuy > 0) _money(supply.totalSilver),
            if (supply.toBuy > 1 &&
                supply.maxUnitPrice * supply.toBuy > supply.totalSilver)
              Text(
                'Up to ${_num(supply.maxUnitPrice)} each',
                style: ui.muted(13),
              ),
          ]),
        for (final entry in devourEssenceIds.entries)
          if (result.steps.any((e) => e.heated && e.itemId == entry.key))
            _heat(entry.key, entry.value, result),
      ],
    );
    final sequence = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ui.section(
          'Devour in order',
          other: Text(
            '+${result.end}',
            style: ui.txt(21, color: ui.good, weight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 8),
        for (final (index, group) in groups.indexed)
          _item(
            group.first.itemId,
            [
              Text(
                '+${group.first.before}  →  +${group.last.after}',
                style: ui.txt(16, color: ui.gold),
              ),
              if (expanded && group.length > 1)
                Text(
                  group.every((e) => e.gain == group.first.gain)
                      ? '+${group.first.gain} each'
                      : group.map((e) => '+${e.gain}').join('  ·  '),
                  style: ui.muted(14),
                ),
            ],
            quantity: group.length,
            number: index + 1,
          ),
        if (groups.any((g) => g.length > 1))
          Align(
            alignment: Alignment.centerLeft,
            child: ui.action(
              expanded ? Icons.expand_less : Icons.expand_more,
              expanded ? 'Hide gains' : 'Gains per use',
              () => setState(() => expanded = !expanded),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 675 ||
            MediaQuery.textScalerOf(context).scale(16) > 22) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [shopping, const SizedBox(height: 14), sequence],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: shopping),
            const SizedBox(width: 16),
            Expanded(child: sequence),
          ],
        );
      },
    );
  }

  Widget _item(String id, List<Widget> info, {int? quantity, int? number}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: ui.p.surfaceInset.withAlpha(148),
          borderRadius: BorderRadius.circular(9),
        ),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 11),
        child: Row(
          children: [
            if (number != null) ...[
              Text('$number', style: ui.muted(15)),
              const SizedBox(width: 9),
            ],
            _art(id, 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: devourItemNames[id]),
                        if (quantity != null)
                          TextSpan(
                            text: '  ×$quantity',
                            style: ui.txt(16, color: ui.p.primaryBright),
                          ),
                      ],
                    ),
                    style: ui.txt(16),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: info,
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _heat(String id, String piece, DevourPlan result) {
    final units = result.steps.where((e) => e.itemId == id && e.heated).length;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 3),
      child: Wrap(
        spacing: 7,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ProcessingMethodLabel('Heating', style: ui.txt(15, color: ui.gold)),
          _art(piece, 28),
          Text('×${units * 4}', style: ui.txt(15)),
          Icon(Icons.arrow_forward_rounded, size: 17, color: ui.p.textMuted),
          _art(id, 28),
          Text('×$units', style: ui.txt(15)),
        ],
      ),
    );
  }

  Widget _details() {
    final ids = [...devourMarketIds(from, to), if (from < 300) '760738'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ui.rule(),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Text('Lowest listed price per item', style: ui.muted()),
            ui.action(Icons.restore_rounded, 'Use saved amounts', () {
              inputs.overrides.clear();
              for (final e in held.entries) {
                e.value.text = owned(e.key).toString();
              }
              inputs.useOwned = true;
              _calculate(editingInventory: true);
            }),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            final width =
                box.maxWidth >= 740 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 19
                ? (box.maxWidth - 10) / 2
                : box.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 2,
              children: [
                for (final id in ids) SizedBox(width: width, child: _stock(id)),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _stock(String id) {
    final item = books.items[id];
    final asks = item?.asks?.where((l) => l.quantity > 0).map((l) => l.price);
    final event = id == '760738';
    final count = held.putIfAbsent(
      id,
      () => TextEditingController(text: owned(id).toString()),
    );
    return _item(id, [
      if (!event) ...[
        MarketCountBadges(
          stock: item?.stockFor(books.now, books.maxAge),
          preorders: item?.preorderCount,
          compactNumbers: true,
        ),
        if (asks != null && asks.isNotEmpty) _money(asks.reduce(math.min)),
      ],
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ui.caption('Owned'),
          const SizedBox(width: 5),
          _number('held-$id', 'Owned ${devourItemNames[id]}', count, (v) {
            inputs.overrides[id] = int.tryParse(v) ?? 0;
            inputs.useOwned = true;
            _calculate(editingInventory: true);
          }, stock: true),
        ],
      ),
    ]);
  }
}
