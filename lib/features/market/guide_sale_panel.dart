part of 'market_workspace.dart';

/// Temporary price experiments never modify the order book, ranking or steps.
class _GuideSaleDraft {
  bool open = false;
  String? custom;
}

class _GuideSalePanel extends StatefulWidget {
  const _GuideSalePanel({
    super.key,
    required this.ui,
    required this.prices,
    required this.rate,
    required this.quantity,
    required this.draft,
    this.plan,
    this.buyerRisk,
    this.orders = const [],
  });
  final _Desk ui;
  final GuideSalePrices prices;
  final int rate, quantity;
  final ProfitGuidePlan? plan;
  final List<({int price, int count})> orders;
  final GuideBuyerRisk? buyerRisk;
  final _GuideSaleDraft draft;

  @override
  State<_GuideSalePanel> createState() => _GuideSalePanelState();
}

class _GuideSalePanelState extends State<_GuideSalePanel> {
  _Desk get ui => widget.ui;
  GuideSalePrices get prices => widget.prices;
  _GuideSaleDraft get draft => widget.draft;
  String get minimumLabel =>
      prices.observedMinimum ? 'Minimum price' : 'Estimated minimum';
  bool editing = false;
  late final text = TextEditingController(text: initialPrice());

  // A mixed order has no single sale price. Its lowest filled order anchors
  // the slider. The actual order rows and proceeds remain unchanged above.
  String initialPrice() {
    if (draft.custom case final value?) return value;
    final unit = widget.plan?.minBid ?? prices.minimum ?? prices.lowestAsk;
    return unit == null || unit <= 0 || unit > maxSilverPrice
        ? ''
        : formatSilverPrice(unit);
  }

  @override
  void didUpdateWidget(_GuideSalePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan != widget.plan || oldWidget.prices != widget.prices) {
      final value = initialPrice();
      if (value != text.text) text.text = value;
    }
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void preview(int? price) => setState(() {
    draft.open = true;
    editing = false;
    draft.custom = price == null ? null : formatSilverPrice(price);
    text.text = initialPrice();
  });

  Widget money(int value, {bool result = false, double size = 17}) =>
      SilverAmountContent(
        child: Text(
          value.toString().replaceAllMapped(
            RegExp(r'\d(?=(?:\d{3})+$)'),
            (m) => '${m[0]}.',
          ),
          style: ui.txt(
            size,
            weight: FontWeight.w700,
            color: !result || value == 0
                ? ui.p.text
                : value > 0
                ? ui.good
                : ui.bad,
          ),
        ),
      );

  Widget line(
    List<Widget> children, {
    bool apart = false,
    double spacing = 8,
  }) => Wrap(
    spacing: spacing,
    runSpacing: 4,
    alignment: apart ? WrapAlignment.spaceBetween : WrapAlignment.start,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );

  Widget listing(int quantity, {bool partial = false}) {
    final low = prices.minimum;
    final amount = low == null
        ? null
        : estimateGuideSale(unit: low, rate: widget.rate, quantity: quantity);
    return line([
      if (partial)
        Text('${_num(quantity)} left · No more pre-orders', style: ui.muted()),
      if (low != null)
        line([ui.caption(minimumLabel), money(low), ui.caption('each')])
      else
        ui.caption('Minimum price unavailable'),
      if (amount != null)
        line([
          ui.caption('If sold, after tax'),
          money(amount.total, result: true),
        ]),
    ], apart: true);
  }

  Widget orderSummary(ProfitGuidePlan plan) {
    final orders = widget.orders;
    if (orders.isEmpty) {
      return line([
        ui.caption('Lowest pre-order used'),
        money(plan.minBid),
        ui.caption('each'),
      ]);
    }
    if (orders.length > 3 && !draft.open) {
      return line([
        ui.caption('Pre-order prices'),
        money(orders.last.price),
        ui.caption('–'),
        money(orders.first.price),
        ui.caption('each'),
      ]);
    }
    return line([
      ui.caption(orders.length == 1 ? 'Pre-order price' : 'Pre-order prices'),
      if (orders.length == 1) ...[
        money(orders.single.price),
        ui.caption('each'),
      ] else
        for (final row in orders)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${_num(row.count)} × ', style: ui.muted(15)),
              Flexible(child: money(row.price, size: 16)),
            ],
          ),
    ], spacing: orders.length > 1 ? 18 : 8);
  }

  Widget riskSummary(ProfitGuidePlan plan, GuideBuyerRisk risk) {
    final value = risk.afterTax(plan, widget.rate);
    return line([
      ui.caption('Without pre-orders at ${_num(risk.highest)}'),
      if (value == null)
        Text(
          'Pre-orders cover ${_num(risk.covered)} of ${_num(plan.sold)}',
          style: ui.txt(15, color: ui.gold),
        )
      else
        line([
          ui.caption(
            plan.direct
                ? 'After tax'
                : plan.holding != null
                ? 'After costs'
                : 'Net profit',
          ),
          money(value, result: true),
        ]),
    ], apart: true);
  }

  Widget preset(String label, int price, String hint) => AppTooltip(
    approvedHover: true,
    message: hint,
    child: TextButton(
      onPressed: () => preview(price),
      child: line([
        Text(label, style: ui.txt(14, color: ui.p.primaryBright)),
        money(price, size: 15),
      ]),
    ),
  );

  Widget slider(List<int> levels, int? unit) {
    final found = levels.indexOf(unit ?? -1);
    // Keep an invalid typed amount visible in the field and the warning.
    // Moving the thumb returns to an actual selectable price.
    final position = found >= 0
        ? found
        : levels.indexWhere((p) => p >= (unit ?? 0));
    final index = position < 0 ? levels.length - 1 : position;
    return Semantics(
      slider: true,
      label: 'Price per item',
      value: formatSilverPrice(levels[index]),
      increasedValue: index + 1 < levels.length
          ? formatSilverPrice(levels[index + 1])
          : null,
      decreasedValue: index > 0 ? formatSilverPrice(levels[index - 1]) : null,
      onIncrease: index + 1 < levels.length
          ? () => preview(levels[index + 1])
          : null,
      onDecrease: index > 0 ? () => preview(levels[index - 1]) : null,
      child: ExcludeSemantics(
        child: AppSlider(
          key: const ValueKey('assistant-sale-slider'),
          value: index.toDouble(),
          min: 0,
          max: (levels.length - 1).toDouble(),
          divisions: levels.length - 1,
          label: formatSilverPrice(levels[index]),
          onChanged: (v) => preview(levels[v.round()]),
        ),
      ),
    );
  }

  Widget editor(int? unit) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    if (!editing) {
      return TextButton(
        key: const ValueKey('assistant-edit-price'),
        onPressed: () => setState(() {
          editing = true;
          text.selection = TextSelection(
            baseOffset: 0,
            extentOffset: text.text.length,
          );
        }),
        child: line([
          if (unit != null) money(unit) else ui.caption('Enter a price'),
          Icon(Icons.edit_outlined, size: 16, color: ui.p.primaryBright),
        ]),
      );
    }
    return SizedBox(
      width: 166 * scale,
      child: TextField(
        key: const ValueKey('assistant-sale-unit'),
        autofocus: true,
        controller: text,
        onTap: () => text.selection = TextSelection(
          baseOffset: 0,
          extentOffset: text.text.length,
        ),
        onChanged: (value) => setState(() => draft.custom = value),
        onSubmitted: (_) {
          if (parseSilverPrice(text.text) != null) {
            setState(() => editing = false);
          }
        },
        autofillHints: null,
        enableSuggestions: false,
        autocorrect: false,
        inputFormatters: const [SilverPriceInputFormatter()],
        keyboardType: TextInputType.number,
        style: ui.txt(16),
        decoration: const InputDecoration(
          isDense: true,
          labelText: 'Price per item',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }

  Widget pricePreview(ProfitGuidePlan? plan, int? first) {
    final unit = parseSilverPrice(text.text);
    final estimate = unit == null
        ? null
        : estimateGuideSale(
            unit: unit,
            rate: widget.rate,
            quantity: widget.quantity,
            plan: plan,
          );
    final levels = prices.priceSteps;
    final supported =
        levels.isNotEmpty &&
        widget.orders.every((row) => levels.contains(row.price)) &&
        (plan == null || levels.contains(plan.minBid));
    final changed = draft.custom != null;
    final partial =
        plan != null && plan.direct && (plan.holding?.amount ?? 0) > plan.sold;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line([
          line([
            ui.caption(
              partial ? 'Price preview ×${_num(plan.sold)}' : 'Price preview',
            ),
            editor(unit),
            if (changed)
              IconButton(
                key: const ValueKey('assistant-reset-price'),
                tooltip: 'Reset price',
                onPressed: () => preview(null),
                icon: Icon(
                  Icons.restart_alt_rounded,
                  size: 19,
                  color: ui.p.primaryBright,
                ),
              ),
          ]),
          if (estimate == null)
            ui.caption(
              text.text.isEmpty
                  ? 'Enter a price'
                  : unit == null
                  ? 'Enter a whole price above 0'
                  : 'Amount too large',
            )
          else if (changed)
            line([
              ui.caption(
                plan == null || plan.direct
                    ? 'If sold, after tax'
                    : plan.holding != null
                    ? 'After costs at this price'
                    : 'Net profit at this price',
              ),
              money(estimate.total, result: true),
            ]),
        ], apart: true),
        if (estimate?.extra case final extra? when changed)
          line([
            ui.caption('Extra vs. selling'),
            money(extra, result: true),
          ], apart: true),
        if (unit != null && !prices.withinBand(unit))
          Text('Check price in game', style: ui.txt(14, color: ui.gold)),
        if (supported) slider(levels, unit),
        line([
          if (prices.minimum case final low? when low != first && plan != null)
            preset(
              minimumLabel,
              low,
              prices.observedMinimum
                  ? 'Lowest price in the market range'
                  : 'Based on the market range. Item limits may apply.',
            ),
          if (prices.lowestAsk case final ask?
              when ask != prices.minimum && ask != first)
            preset('Lowest listing', ask, 'Lowest price listed by a seller'),
        ], spacing: 12),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final first = plan == null
        ? null
        : prices.firstProfitFor(plan, widget.rate);
    final remainder = plan != null && plan.direct
        ? (plan.holding?.amount ?? 0) - plan.sold
        : 0;
    final details = ui.action(
      draft.open ? Icons.expand_less : Icons.expand_more,
      'Sale details',
      () => setState(() {
        draft.open = !draft.open;
        editing = false;
      }),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan == null) ...[
          listing(widget.quantity),
          Center(child: details),
        ] else ...[
          line([
            orderSummary(plan),
            if (first != null)
              preset(
                'Lowest profitable price',
                first,
                first == prices.minimum
                    ? 'Also the ${minimumLabel.toLowerCase()}'
                    : 'Lowest estimated price above costs after tax',
              ),
            details,
          ], apart: true),
          if (remainder > 0) listing(remainder, partial: true),
        ],
        if (draft.open) ...[
          if (widget.buyerRisk case final risk? when plan != null) ...[
            const SizedBox(height: 4),
            riskSummary(plan, risk),
          ],
          const SizedBox(height: 10),
          ui.rule(),
          const SizedBox(height: 5),
          pricePreview(plan, first),
        ],
      ],
    );
  }
}
