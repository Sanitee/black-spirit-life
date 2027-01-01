part of 'market_workspace.dart';

class ComparisonWidths {
  const ComparisonWidths(this.item, this.inventory, this.market, this.sale);
  final double item, inventory, market, sale;
  double get table => item + inventory + market + sale + 48;
  double get outer => table + 28;
}

Color graphInk(String mode, ThemeSpec spec) {
  final light = spec.brightness == Brightness.light;
  return switch (mode) {
    'sales' => light ? const Color(0xff355922) : const Color(0xffa5d1ad),
    'stock' => light ? const Color(0xff873449) : const Color(0xffe5a0ad),
    _ => light ? const Color(0xff234e79) : const Color(0xffaac5e7),
  };
}

String graphName(String mode) => switch (mode) {
  'sales' => 'Sales',
  'stock' => 'Stock',
  _ => 'Price',
};

double graphMax(List<dynamic> points) {
  final values = points.whereType<num>();
  final high = values.fold<double>(0, (v, n) => math.max(v, n.toDouble()));
  if (high <= 0) return 1;
  final magnitude = math
      .pow(10, (math.log(high) / math.ln10).floor())
      .toDouble();
  return (high / magnitude * 2).ceil() / 2 * magnitude;
}

class MarketGraphPainter extends CustomPainter {
  const MarketGraphPainter(
    this.data,
    this.mode,
    this.grid,
    this.ink, {
    this.large = false,
    this.dayIndex,
  });
  final Map<String, dynamic> data;
  final String mode;
  final Color grid, ink;
  final bool large;
  final int? dayIndex;
  @override
  void paint(Canvas canvas, Size size) {
    final values = data[mode] as List;
    final max = graphMax(values);
    final bottom = size.height - 2,
        top = large ? 2.0 : 4.0,
        height = bottom - top;
    final gp = Paint()
      ..color = grid.withAlpha(130)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom), gp);
    if (large) {
      for (final y in [top, (top + bottom) / 2]) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gp);
      }
    }
    final p = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    final slots = (data['stock'] as List).length - 1;
    double x(int day) => 4 + day / math.max(1, slots) * (size.width - 8);
    final offset = mode == 'sales' ? 1 : 0;
    var drawing = false;
    for (var i = 0; i < values.length; i++) {
      final value = values[i] as num?;
      if (value == null) {
        drawing = false;
        continue;
      }
      final point = Offset(x(i + offset), bottom - value / max * height);
      if (!drawing) {
        path.moveTo(point.dx, point.dy);
        if (i == values.length - 1 || values[i + 1] == null) {
          canvas.drawCircle(point, 1.6, Paint()..color = ink);
        }
        drawing = true;
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    if (values.isNotEmpty && values.every((v) => v != null)) {
      final fill = Path.from(path)
        ..lineTo(x(values.length - 1 + offset), bottom)
        ..lineTo(x(offset), bottom)
        ..close();
      canvas.drawPath(fill, Paint()..color = ink.withAlpha(16));
    }
    canvas.drawPath(path, p);
    final day = dayIndex;
    if (day == null) return;
    final cursor = x(day);
    canvas.drawLine(
      Offset(cursor, top),
      Offset(cursor, bottom),
      Paint()..color = ink.withAlpha(140),
    );
    final index = day - offset;
    if (index >= 0 && index < values.length && values[index] is num) {
      canvas.drawCircle(
        Offset(cursor, bottom - (values[index] as num) / max * height),
        3.5,
        Paint()..color = ink,
      );
    }
  }

  @override
  bool shouldRepaint(MarketGraphPainter old) =>
      old.data != data ||
      old.mode != mode ||
      old.grid != grid ||
      old.ink != ink ||
      old.dayIndex != dayIndex ||
      old.large != large;
}

enum _Pick { trend, craft, preorders, owned, trades }

extension _MarketLayout on _MarketWorkspaceState {
  static const _searchWidth = 300.0;
  static const _contentScale = 1.20;
  TextStyle get body => spec.typography.body;

  TextStyle get meta => spec.typography.meta.copyWith(
    fontSize: 12,
    color: spec.palette.textMuted,
  );

  Widget graphLabel(String mode) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        graphModes.contains(mode) ? Icons.check : Icons.add,
        size: 15,
        color: graphModes.contains(mode)
            ? graphInk(mode, spec)
            : spec.palette.textMuted,
      ),
      const SizedBox(width: 5),
      Text(
        graphName(mode),
        style: body.copyWith(
          fontSize: 16,
          color: graphModes.contains(mode)
              ? graphInk(mode, spec)
              : spec.palette.textMuted,
        ),
      ),
    ],
  );

  TextStyle get small => meta.copyWith(fontSize: 12, height: 1.25);

  Widget gameCategory(int index) => SizedBox(
    width: 22,
    height: 22,
    child: Transform.scale(
      scale: index == 0 ? 1.35 : 1,
      child: categoryArt(index),
    ),
  );

  String fact(Map<String, dynamic> row) {
    final a = analysis(row);
    final graph = selectedGraphs.last;
    if (a['returned'] == true) return 'Back in stock';
    final value =
        a[graph == 'stock'
                ? 'stockChange'
                : graph == 'price'
                ? 'change'
                : 'growth']
            as num?;
    if (value == null) {
      if (graph == 'price') {
        return _chartRequests.containsKey('price') ||
                _chartRequests.containsKey('activity')
            ? 'Loading price history…'
            : 'No price trend for this period';
      }
      return 'More history needed';
    }
    if (graph == 'stock') {
      return value > 0
          ? 'Stock up'
          : value < 0
          ? 'Stock down'
          : 'Stock steady';
    }
    if (graph == 'price') {
      return value > 0
          ? 'Price up'
          : value < 0
          ? 'Price down'
          : 'Price steady';
    }
    if (a['sales'] == 0) return 'No recent sales';
    return value > 0
        ? 'Sales up'
        : value < 0
        ? 'Sales down'
        : 'Sales steady';
  }

  TextStyle amountStyle(String name) =>
      routeValue.copyWith(fontSize: name == bestRoute ? 24 : 22);

  TextStyle itemStyle(String name) => routeName.copyWith(
    fontSize: 18,
    fontWeight: name == bestRoute ? FontWeight.w700 : FontWeight.w600,
  );

  Widget quietChoice({
    required Widget child,
    required bool active,
    required VoidCallback onTap,
    double minHeight = 44,
    EdgeInsets padding = const EdgeInsets.symmetric(
      horizontal: 13,
      vertical: 9,
    ),
  }) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      padding: padding,
      minimumSize: Size(0, minHeight),
      tapTargetSize: minHeight < 44 ? MaterialTapTargetSize.shrinkWrap : null,
      foregroundColor: active ? spec.palette.text : spec.palette.textMuted,
      textStyle: body.copyWith(
        fontSize: 13,
        fontWeight: active ? FontWeight.w700 : FontWeight.w400,
      ),
      shape: const RoundedRectangleBorder(),
      backgroundColor: Colors.transparent,
    ),
    child: Container(
      padding: const EdgeInsets.only(bottom: 5),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            width: 2,
            color: active ? spec.palette.primaryBright : Colors.transparent,
          ),
        ),
      ),
      child: child,
    ),
  );

  Widget viewSwitch() => _showImperial
      ? rewardNavigation()
      : FocusTraversalGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              viewButton(
                target: _MarketSection.browse,
                label: 'Browse',
                underlineWidth: 63,
              ),
              const SizedBox(height: 6),
              viewButton(
                target: _MarketSection.craft,
                label: 'Craft or sell',
                underlineWidth: 114,
              ),
              const SizedBox(height: 6),
              viewButton(
                target: _MarketSection.picks,
                label: 'Market picks',
                underlineWidth: 108,
              ),
              const SizedBox(height: 6),
              viewButton(
                target: _MarketSection.treasure,
                label: 'Treasure crafts',
                underlineWidth: 126,
              ),
            ],
          ),
        );

  Widget viewButton({
    required _MarketSection target,
    required String label,
    required double underlineWidth,
  }) {
    final selected = section == target;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: () {
          if (!selected) {
            change(() {
              _clearItem();
              if (target == _MarketSection.craft) {
                _searchDelay?.cancel();
                browseSearchController.clear();
                browseFocus.unfocus();
                if (browseQuery.isNotEmpty) {
                  this.selected = null;
                  _top();
                }
                browseQuery = '';
              }
              section = target;
            });
          }
        },
        style: TextButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          padding: const EdgeInsets.all(8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          foregroundColor: spec.palette.text,
          backgroundColor: Colors.transparent,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle().smallCapsHeading.copyWith(
                fontSize: 19.5,
                letterSpacing: .12,
                height: 1.18,
                color: selected
                    ? spec.palette.text
                    : spec.palette.textMuted.withAlpha(210),
                shadows: selected && spec.brightness == Brightness.dark
                    ? const [
                        Shadow(
                          color: Color(0x660A0507),
                          offset: Offset(0, 1),
                          blurRadius: 1,
                        ),
                      ]
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: underlineWidth,
              height: 1.5,
              child: selected
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            spec.palette.primaryBright.withAlpha(32),
                            spec.palette.primaryBright,
                            spec.palette.primaryBright,
                            spec.palette.primaryBright.withAlpha(32),
                          ],
                          stops: [0, .23, .77, 1],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: spec.palette.primary.withAlpha(48),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget recipePanel(String name) {
    final r = recipeFor(name)!;
    return Padding(
      padding: const EdgeInsets.only(top: 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          itemSources(
            name,
            'recipe',
            Row(
              children: [
                art(name, 36),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      itemLabel(
                        name,
                        Text(
                          name,
                          style: body.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        r['method'] as String,
                        style: small.copyWith(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Expected', style: small.copyWith(fontSize: 11.5)),
                    const SizedBox(height: 4),
                    Text(
                      '≈ ${studioTrial ? _num(outputFor(name).floor()) : compact(outputFor(name))}',
                      style: body.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 27),
          LayoutBuilder(
            builder: (context, c) => c.maxWidth >= 380
                ? ingredientTable(r['ingredients'] as List)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Ingredients', style: small),
                      const SizedBox(height: 8),
                      for (final input in r['ingredients'] as List)
                        compactIngredient(input as Map<String, dynamic>),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  ComparisonWidths measureComparison() {
    final current = baseComparison();
    var item = current.item, sale = current.sale;
    for (final name in routeNames) {
      item = math.max(item, 42 + 11 + textWidth(name, itemStyle(name)) + 12);
      sale = math.max(
        sale,
        23 + textWidth(saleText(name), amountStyle(name)) + 8,
      );
    }
    return ComparisonWidths(item, current.inventory, current.market, sale);
  }

  Widget inset(Widget child, {EdgeInsets padding = const EdgeInsets.all(3)}) =>
      AppSurface(role: AppSurfaceRole.row, padding: padding, child: child);

  Widget marketTag(String name, {bool compact = true}) => MarketCountBadges(
    showMarket: hasMarketSource(name),
    stock: stockFor(name),
    preorders: null,
    compactNumbers: true,
    density: compact
        ? MarketBadgeDensity.compact
        : MarketBadgeDensity.comfortable,
  );

  Widget itemSources(
    String name,
    String surface,
    Widget child, {
    int? quantity,
    VoidCallback? onSetPlannerTarget,
    CraftMode? recipeMode,
    VoidCallback? openRecipeCalculator,
  }) {
    final actions = widget.itemActions;
    if (actions == null && openRecipeCalculator == null) return child;
    final indexed = recipes[name];
    final owner = recipeMode == null
        ? indexed?.owner
        : widget.app.modes[recipeMode];
    final recipe = recipeMode == null ? indexed?.recipe : owner?.recipes[name];
    final plannerTarget =
        owner != null &&
            recipe != null &&
            recipe.isCraftable &&
            !isTemporarilyArchivedItem(recipe.name, itemId: recipe.marketId)
        ? PlannerTargetRequest(
            exactName: recipe.name,
            mode: owner.mode,
            variantId: owner.selectedRecipeVariantId(name),
            quantity: quantity,
          )
        : null;
    final id = 'market-$surface-$name';
    return PlannerMapQuickLookupRegion(
      key: ValueKey(id),
      stableId: id,
      materialName: name,
      plannerTarget: plannerTarget,
      onSetPlannerTarget: onSetPlannerTarget,
      openRecipeCalculator: openRecipeCalculator,
      externalActions: actions,
      child: child,
    );
  }

  TextStyle get detailTitle =>
      sectionTitle.copyWith(fontSize: 25, height: 1.12);

  TextStyle get detailQuantity => body.copyWith(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: spec.palette.text,
  );

  Widget detailIngredient({
    required String name,
    required String quantity,
    required String surface,
    required Widget icon,
    List<Widget> badges = const [],
  }) {
    final style = body.copyWith(fontSize: 15, fontWeight: FontWeight.w600);
    return itemSources(
      name,
      surface,
      Row(
        children: [
          icon,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                itemLabel(
                  name,
                  Text.rich(
                    TextSpan(
                      text: name,
                      children: [
                        TextSpan(text: '   ×$quantity', style: detailQuantity),
                      ],
                    ),
                    style: style,
                  ),
                ),
                if (badges.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: badges,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget ingredientLabel(Map<String, dynamic> input, {double size = 32}) {
    final name = input['name'] as String;
    return itemSources(
      name,
      'ingredient',
      Row(
        children: [
          art(name, size),
          const SizedBox(width: 10),
          Flexible(
            child: itemLabel(
              name,
              Text(
                name,
                style: body.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text('×${input['quantity']}', style: small.copyWith(fontSize: 12)),
        ],
      ),
    );
  }

  Widget ingredientTable(List rows) => Table(
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    columnWidths: const {
      0: FlexColumnWidth(),
      1: FixedColumnWidth(88),
      2: FixedColumnWidth(96),
    },
    children: [
      TableRow(
        children: [
          for (final title in ['Ingredients', 'Inventory', 'Market'])
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Text(
                title,
                textAlign: title == 'Ingredients'
                    ? TextAlign.left
                    : TextAlign.center,
                style: small.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      for (final input in rows)
        TableRow(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: spec.palette.trim.withAlpha(65)),
            ),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: ingredientLabel(input as Map<String, dynamic>, size: 38),
            ),
            Align(
              alignment: Alignment.center,
              child: InventoryCountBadge(
                owned: ownedFor(input['name'] as String),
              ),
            ),
            if (!hasMarketSource(input['name'] as String))
              const SizedBox.shrink()
            else
              Align(
                alignment: Alignment.center,
                child: marketTag(input['name'] as String),
              ),
          ],
        ),
    ],
  );

  Widget compactIngredient(Map<String, dynamic> input) {
    final name = input['name'] as String;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ingredientLabel(input),
          const SizedBox(height: 7),
          Padding(
            padding: const EdgeInsets.only(left: 42),
            child: Wrap(
              spacing: 7,
              runSpacing: 5,
              children: [
                InventoryCountBadge(owned: ownedFor(name)),
                if (hasMarketSource(name)) marketTag(name),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget marketCharts(Map<String, dynamic> row, {bool expanded = false}) =>
      _MarketChartStack(
        key: ValueKey(
          'market-charts-${expanded ? 'detail' : 'card'}-${row['id']}',
        ),
        data: window(row),
        modes: [
          for (final mode in ['price', 'stock', 'sales'])
            if (graphModes.contains(mode)) mode,
        ],
        loadingPrice: _chartRequests.containsKey('price'),
        loadingActivity: _chartRequests.containsKey('activity'),
        endDay: DateTime.utc(today.year, today.month, today.day),
        dateLabel: dateLabel,
        expanded: expanded,
      );

  Widget browseDetail(Map<String, dynamic> row) {
    final name = row['name'] as String;
    final recipe = recipes[name];
    final ingredients = recipe?.materials;
    return Container(
      key: detailKey,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          spec.palette.surfaceRaised.withAlpha(110),
          spec.palette.surface,
        ),
        borderRadius: BorderRadius.circular(spec.geometry.cardRadius),
        border: Border.all(color: spec.palette.trim.withAlpha(96)),
      ),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: itemSources(
                  name,
                  'detail',
                  Row(
                    children: [
                      itemArt(row, size: 60),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            itemLabel(
                              name,
                              Text(
                                name,
                                style: body.copyWith(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  height: 1.12,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              recipe == null
                                  ? row['category'] as String
                                  : '${methodFor(name)} · 1 craft',
                              style: small.copyWith(fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              QuietIconButton(
                icon: const Icon(Icons.close, size: 20),
                tooltip: 'Close details',
                onPressed: () => _selectCard(row['id'] as String),
              ),
            ],
          ),
          if (ingredients != null && ingredients.isNotEmpty)
            craftingStops(name),
          if (studioTrial)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (consumers[name]?.isNotEmpty == true)
                  _Desk(spec, _itemArtwork).action(
                    Icons.balance_rounded,
                    'Compare uses',
                    () => _openMarketPage(_MarketSection.craft, item: name),
                  ),
                if (previewMarketExchange) _tradeLink(name),
              ],
            )
          else if (previewMarketExchange)
            Align(alignment: Alignment.centerLeft, child: _tradeLink(name)),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(child: Text('History', style: sectionTitle)),
              Text('$period days', style: small.copyWith(fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          marketCharts(row, expanded: true),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(startDate, style: small),
              Text(endDate, style: small),
            ],
          ),
        ],
      ),
    );
  }

  Widget decisionCard(Map<String, dynamic> row) {
    final a = analysis(row),
        p = profit(row),
        q = a['latest'] as Map<String, dynamic>,
        active = selected == row['id'];
    final badges = MarketCountBadges(
      showMarket: hasMarketSource(row['name'] as String),
      stock: (a['stock'] as num?)?.toInt(),
      preorders: (a['orders'] as num?)?.toInt(),
      compactNumbers: true,
    );
    return itemSources(
      row['name'] as String,
      'browse',
      InkWell(
        key: ValueKey('consistent-market-${row['id']}'),
        onTap: () => _selectCard(row['id'] as String),
        child: OpportunitySurface(
          spec: OpportunitiesVisualSpec.forAppearance(spec),
          role: AppSurfaceRole.card,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, bounds) {
                  final inline =
                      bounds.maxWidth > 320 + badges.preferredWidth(context);
                  final header = Row(
                    children: [
                      OpportunityItemMount(
                        size: 48,
                        child: itemArt(row, size: 44),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: itemLabel(
                          row['name'] as String,
                          Text(
                            row['name'] as String,
                            maxLines: 2,
                            style: body.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                      if (inline) ...[
                        const SizedBox(width: 8),
                        badges,
                        const SizedBox(width: 6),
                      ],
                      Icon(
                        active ? Icons.expand_less : Icons.expand_more,
                        size: 16,
                        color: spec.palette.textMuted,
                      ),
                    ],
                  );
                  if (inline) return header;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [header, const SizedBox(height: 6), badges],
                  );
                },
              ),
              const SizedBox(height: 10),
              marketCharts(row),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p == null
                            ? 'Price'
                            : useInventory
                            ? 'After purchases / item'
                            : 'Est. profit / item',
                        style: small,
                      ),
                      const SizedBox(height: 4),
                      OpportunitySilverAmount(
                        value: p ?? q['bestBid'] as num?,
                        showIcon: true,
                        style: body.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: p == null
                              ? spec.palette.text
                              : p > 0
                              ? salesInk
                              : stockInk,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        a['sales'] == null ? 'Trades to date' : 'Sold a day',
                        style: small,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        compact(
                          a['sales'] as num? ??
                              (quote(
                                        row['name'] as String,
                                      )?.quoteIsFresh(today, _displayAge) ==
                                      true
                                  ? quote(row['name'] as String)?.totalTrades
                                  : null),
                        ),
                        style: body.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                suggested && browseQuery.isEmpty
                    ? _suggestionReasons[row['name']]!
                    : fact(row),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small.copyWith(fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color get rule => spec.palette.trimBright.withAlpha(65);

  String unitPriceLabel(String name) => '${compact(priceFor(name))} each';

  TextStyle get sectionTitle =>
      body.smallCapsHeading.copyWith(fontSize: 20, height: 1.25);

  ({double item, double stock, double sale, double total}) comparisonColumns({
    double? availableWidth,
  }) {
    final measured = measureComparison();
    final stock = math.max(measured.market, textWidth('Market', columnLabel));
    // Let long item names wrap before resorting to horizontal scrolling.
    // Keep room for expanding a compact sale amount to full silver.
    final item = availableWidth == null
        ? measured.item
        : math.min(
            measured.item,
            math.max(
              55 + MediaQuery.textScalerOf(context).scale(105),
              availableWidth - stock - measured.sale - 56,
            ),
          );
    return (
      item: item,
      stock: stock,
      sale: measured.sale,
      total: item + stock + measured.sale + 56,
    );
  }

  Widget comparison({double? availableWidth}) {
    final columns = comparisonColumns(availableWidth: availableWidth);
    Widget label(String text, double width, Alignment alignment) => SizedBox(
      width: width,
      child: Align(
        alignment: alignment,
        child: Text(
          text,
          style: columnLabel.copyWith(fontWeight: FontWeight.w400),
        ),
      ),
    );
    return SizedBox(
      key: const ValueKey('grouped-comparison'),
      width: columns.total,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Compare', style: sectionTitle),
          SizedBox(height: studioTrial ? 12 : 24),
          Padding(
            padding: const EdgeInsets.only(bottom: 15),
            child: Row(
              children: [
                label('Item', columns.item, Alignment.centerLeft),
                const SizedBox(width: 28),
                label('Market', columns.stock, Alignment.center),
                const SizedBox(width: 28),
                label('Sale after tax', columns.sale, Alignment.centerRight),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: rule),
          for (final name in routeNames)
            itemSources(
              name,
              'compare',
              Material(
                color: route == name
                    ? spec.palette.primary.withAlpha(studioTrial ? 33 : 9)
                    : Colors.transparent,
                borderRadius: studioTrial ? BorderRadius.circular(9) : null,
                clipBehavior: studioTrial ? Clip.antiAlias : Clip.none,
                child: InkWell(
                  key: ValueKey('grouped-route-$name'),
                  onTap: () => change(() => route = name),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: studioTrial ? 13 : 23,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: columns.item,
                          child: Row(
                            children: [
                              art(name, 42),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    itemLabel(
                                      name,
                                      Text(name, style: itemStyle(name)),
                                    ),
                                    const SizedBox(height: 7),
                                    Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      runSpacing: 4,
                                      children: [
                                        Text(
                                          name == inputName
                                              ? 'Sell'
                                              : methodFor(name),
                                          style: small.copyWith(fontSize: 12),
                                        ),
                                        for (final e
                                            in (routeRemainders[name] ??
                                                    const <String, double>{})
                                                .entries)
                                          Text(
                                            '  + ${formatQuantity(e.value)} ${e.key}',
                                            style: small,
                                          ),
                                        if (name == bestRoute) ...[
                                          const SizedBox(width: 12),
                                          Icon(
                                            Icons.check,
                                            size: 13,
                                            color: salesInk,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Best',
                                            style: small.copyWith(
                                              fontSize: 12,
                                              color: salesInk,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 28),
                        SizedBox(
                          width: columns.stock,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              marketTag(name),
                              const SizedBox(height: 5),
                              SilverAmountContent(
                                child: Text(unitPriceLabel(name), style: small),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 28),
                        SizedBox(
                          width: columns.sale,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: OpportunitySilverAmount(
                              value: saleFor(name),
                              showIcon: true,
                              style: amountStyle(name).copyWith(
                                color: name == bestRoute
                                    ? salesInk
                                    : (saleFor(name) ?? 0) <
                                          (saleFor(inputName) ?? 0)
                                    ? stockInk
                                    : spec.palette.text,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget recipeSection() => Column(
    key: const ValueKey('grouped-recipe'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Recipe', style: sectionTitle),
      SizedBox(height: studioTrial ? 14 : 24),
      recipePanel(route),
      if (studioTrial &&
          outputFor(route) >= 1 &&
          widget.itemActions?.openPlannerTarget != null &&
          !isTemporarilyArchivedItem(
            route,
            itemId: recipes[route]!.recipe.marketId,
          ))
        Align(
          alignment: Alignment.centerRight,
          child: _Desk(spec, _itemArtwork).action(
            Icons.playlist_add_check,
            'Set planner target',
            () {
              final owner = recipes[route]!.owner;
              widget.itemActions!.openPlannerTarget!(
                PlannerTargetRequest(
                  exactName: route,
                  mode: owner.mode,
                  variantId: owner.selectedRecipeVariantId(route),
                  quantity: outputFor(route).floor(),
                ),
              );
            },
          ),
        ),
    ],
  );

  TextStyle get columnLabel =>
      small.copyWith(fontSize: 12, fontWeight: FontWeight.w600);

  TextStyle get routeName =>
      body.copyWith(fontSize: 16, fontWeight: FontWeight.w700);

  TextStyle get routeValue =>
      body.copyWith(fontSize: 20, fontWeight: FontWeight.w600);

  double textWidth(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final result = painter.width.ceilToDouble();
    painter.dispose();
    return result;
  }

  ComparisonWidths baseComparison() {
    var item = textWidth('Item', columnLabel),
        inventory = textWidth('Inventory', columnLabel),
        market = textWidth('Market', columnLabel),
        sale = textWidth('Sale after tax', columnLabel);
    for (final name in routeNames) {
      final method = name == inputName ? 'Sell' : methodFor(name);
      final methodWidth =
          textWidth(method, small.copyWith(fontSize: 11.5)) +
          (name == bestRoute
              ? 8 + 12 + 4 + textWidth('Best', small.copyWith(fontSize: 11.5))
              : 0);
      item = math.max(
        item,
        42 + 11 + math.max(textWidth(name, routeName), methodWidth),
      );
      inventory = math.max(
        inventory,
        InventoryCountBadge(owned: ownedFor(name)).preferredWidth(context),
      );
      market = math.max(
        market,
        MarketCountBadges(
          stock: stockFor(name),
          preorders: null,
          compactNumbers: true,
        ).preferredWidth(context),
      );
      market = math.max(
        market,
        SilverAmountContent.leadingWidth +
            textWidth(unitPriceLabel(name), small),
      );
      sale = math.max(
        sale,
        SilverAmountContent.leadingWidth +
            math.max(
              textWidth(compact(saleFor(name)), routeValue),
              textWidth(saleText(name), routeValue),
            ),
      );
    }
    return ComparisonWidths(item + 8, inventory + 8, market + 8, sale + 8);
  }

  double measureRecipe() {
    final name = route;
    if (recipeFor(name) == null) return 400;
    var identity = 0.0,
        inventory = textWidth('Inventory', columnLabel),
        market = textWidth('Market', columnLabel);
    for (final raw in recipeFor(name)!['ingredients'] as List) {
      final input = raw as Map<String, dynamic>,
          ingredient = input['name'] as String;
      identity = math.max(
        identity,
        38 +
            10 +
            textWidth(
              ingredient,
              body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600),
            ) +
            7 +
            textWidth('×${input['quantity']}', small.copyWith(fontSize: 12)),
      );
      inventory = math.max(
        inventory,
        InventoryCountBadge(
          owned: ownedFor(ingredient),
        ).preferredWidth(context),
      );
      market = math.max(
        market,
        MarketCountBadges(
          stock: stockFor(ingredient),
          preorders: null,
          compactNumbers: true,
        ).preferredWidth(context),
      );
    }
    final header =
        42 +
        11 +
        textWidth(
          name,
          body.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        ) +
        18 +
        math.max(
          textWidth('Expected', small.copyWith(fontSize: 11.5)),
          textWidth(
            '≈ ${compact(outputFor(name))}',
            body.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
          ),
        );
    // The retained recipe table reserves its existing Inventory/Market slots.
    return math
        .max(
          400,
          math.max(
                header,
                identity + math.max(88, inventory) + math.max(96, market),
              ) +
              28,
        )
        .clamp(400, 520)
        .toDouble();
  }

  Widget ownedEditor() => InventoryCountBadge(
    owned: ownedFor(inputName),
    showLabel: true,
    density: MarketBadgeDensity.comfortable,
  );

  Widget rail() => DecoratedBox(
    decoration: BoxDecoration(
      color: spec.palette.surface.withAlpha(
        spec.brightness == Brightness.light ? 239 : 95,
      ),
      border: Border(
        right: BorderSide(color: spec.palette.trim.withAlpha(100)),
      ),
      image: spec.isSakuraNightGarden
          ? const DecorationImage(
              image: AssetImage(SakuraNightGardenSpec.blackenedCedarAssetPath),
              fit: BoxFit.cover,
              opacity: .30,
            )
          : null,
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, studioTrial ? 20 : 12, 14, 12),
      child: CustomScrollView(
        primary: false,
        slivers: [
          SliverList.list(
            children: [
              const AppBrandLockup(),
              const SizedBox(height: 38),
              viewSwitch(),
              if (!_showImperial &&
                  section == _MarketSection.treasure &&
                  treasure.catalog != null)
                _bowlButton(),
              const SizedBox(height: 22),
              if (section == _MarketSection.browse) ...[
                for (var i = 0; i < categories.length; i++) ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 46),
                    child: quietChoice(
                      active: category == categories[i],
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      onTap: () => change(() {
                        category = categories[i];
                        method = 'All';
                        selected = null;
                        _top();
                      }),
                      child: Row(
                        children: [
                          gameCategory(i),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              categories[i],
                              overflow: TextOverflow.visible,
                              maxLines: 3,
                              style: body.copyWith(
                                fontSize: 15,
                                fontWeight: category == categories[i]
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (category == 'Gathering' && i == 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(36, 4, 0, 9),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final value in methods)
                            SizedBox(
                              height: 32,
                              child: InkWell(
                                onTap: () => change(() {
                                  method = value;
                                  selected = null;
                                  _top();
                                }),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    value == 'All' ? 'All gathering' : value,
                                    style: small.copyWith(
                                      fontSize: 14,
                                      fontWeight: method == value
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 3),
                ],
              ],
              const SizedBox(height: 14),
            ],
          ),
          if (spec.isSakuraNightGarden)
            SliverLayoutBuilder(
              builder: (context, constraints) => SliverToBoxAdapter(
                child: SizedBox(
                  height: math.max(
                    0,
                    constraints.viewportMainAxisExtent -
                        constraints.precedingScrollExtent,
                  ),
                  child: const Align(
                    alignment: Alignment.bottomCenter,
                    child: Opacity(
                      opacity: .8,
                      child: SakuraSidebarBotanicalAsset(),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget browseContent() {
    final entries = filtered;
    final detail = selected == null
        ? null
        : entries.where((r) => r['id'] == selected).firstOrNull;
    return LayoutBuilder(
      builder: (context, bounds) {
        final side = detail != null && bounds.maxWidth >= 800;
        final sideWidth = side
            ? (bounds.maxWidth * .39).clamp(430.0, 540.0) + 20
            : 0.0;
        final columns = bounds.maxWidth - sideWidth >= 730 ? 2 : 1;
        return _MarketFeed(
          key: const ValueKey('calm-market-scroll'),
          controller: feedController,
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              browseHeader(),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Text(
                    !suggested || browseQuery.isNotEmpty
                        ? 'No matching items.'
                        : _request != null
                        ? 'Checking market prices…'
                        : supply != 'any' || method != 'All'
                        ? 'No picks match these filters.'
                        : 'No qualifying prices yet. Refresh prices to check again.',
                    style: small,
                  ),
                ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 10,
                children: [
                  Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        method == 'All' ? category : method,
                        style: body.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        entries.length == 1
                            ? '1 item'
                            : '${entries.length} items',
                        style: small,
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 16,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width:
                            174 *
                            math.max(
                              1.0,
                              MediaQuery.textScalerOf(context).scale(14) / 14,
                            ),
                        child: inset(
                          AppSelect<String>(
                            inline: true,
                            value: supply,
                            items: const ['any', 'sold', 'stock', 'returned'],
                            labelFor: (v) => const {
                              'any': 'Any stock',
                              'sold': 'Out of stock',
                              'stock': 'In stock',
                              'returned': 'Back in stock',
                            }[v]!,
                            onChanged: (v) => change(() {
                              supply = v!;
                              selected = null;
                              _top();
                            }),
                          ),
                          padding: const EdgeInsets.fromLTRB(10, 2, 6, 2),
                        ),
                      ),
                      if (!suggested) manualSort(),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
          count: (entries.length + columns - 1) ~/ columns,
          sideWidth: sideWidth,
          sideId: detail?['id'] as String?,
          side: side ? browseDetail(detail) : null,
          onMotion: _scrollMotion,
          onWindow: (first, end) {
            if (!mounted ||
                !widget.active ||
                section != _MarketSection.browse) {
              return;
            }
            final items = entries.getRange(
              math.min(first * columns, entries.length),
              math.min(end * columns, entries.length),
            );
            final visible = [...items, ?detail];
            // Queue nearby graphs after settling, with the current cards first.
            final ahead = entries
                .skip(math.min(end * columns, entries.length))
                .take(2 * columns);
            final behind = entries
                .skip(math.max(0, (first - 2) * columns))
                .take(math.min(first, 2) * columns);
            _showChartHistory([...visible, ...ahead, ...behind]);
            _readBooks(visible.map((r) => r['name'] as String));
          },
          row: (context, index) {
            final batch = entries
                .getRange(
                  index * columns,
                  math.min(entries.length, (index + 1) * columns),
                )
                .toList();
            return Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var col = 0; col < columns; col++) ...[
                        if (col > 0) const SizedBox(width: 18),
                        Expanded(
                          child: col < batch.length
                              ? decisionCard(batch[col])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                  if (!side && detail != null && batch.contains(detail)) ...[
                    const SizedBox(height: 18),
                    browseDetail(detail),
                  ],
                ],
              ),
            );
          },
          footer: Text(
            selectedGraphs.length == 1 && selectedGraphs.contains('price')
                ? 'Last $period full days'
                : '$startDate – $endDate · BDOLytics & local readings',
            style: small,
          ),
        );
      },
    );
  }

  Widget searchField(double width, {bool browse = false}) => SizedBox(
    key: ValueKey(browse ? 'market-browse-search' : 'centered-market-search'),
    width: width,
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: spec.palette.trimBright.withAlpha(105)),
        ),
      ),
      child: itemSearch(width, browse),
    ),
  );

  Widget toolbar() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final scale = math.max(
        1.0,
        MediaQuery.textScalerOf(context).scale(16) / 16,
      );
      final separateMode = width < 440 * scale;
      final gap = (width * .033).clamp(12.0, 42.0);
      const fullSearchWidth = _searchWidth * _contentScale;
      final inlineSearch = width >= fullSearchWidth + 3 * gap + 400 * scale;
      final choiceHeight = math.max(34.0, 16.5 * scale * 1.25 + 12);
      final captionStyle = small.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
      );

      Widget choices(List<Widget> buttons) => inset(
        studioTrial
            ? Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: buttons,
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: buttons,
              ),
      );

      final graphs = choices([
        for (final value in ['price', 'stock', 'sales'])
          Semantics(
            key: ValueKey('market-graph-toggle-$value'),
            toggled: selectedGraphs.contains(value),
            child: quietChoice(
              active: selectedGraphs.contains(value),
              onTap: () => _toggleGraph(value),
              minHeight: choiceHeight,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Center(
                widthFactor: studioTrial ? 1 : null,
                child: graphLabel(value),
              ),
            ),
          ),
      ]);
      final periods = choices([
        for (final days in [7, 30, 90])
          quietChoice(
            active: period == days,
            onTap: () => change(() => period = days),
            minHeight: choiceHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              '$days days',
              textAlign: TextAlign.center,
              style: small.copyWith(
                fontSize: 15.5,
                fontWeight: period == days ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
      ]);
      final modes = Row(
        mainAxisSize: studioTrial ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Flexible(
            fit: studioTrial ? FlexFit.loose : FlexFit.tight,
            child: choices([
              for (final entry in [(false, 'Manual'), (true, 'Suggested')])
                quietChoice(
                  active: suggested == entry.$1,
                  onTap: () => change(() {
                    suggested = entry.$1;
                    _top();
                    if (selected != null &&
                        !filtered.any((r) => r['id'] == selected)) {
                      selected = null;
                    }
                  }),
                  minHeight: choiceHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Center(
                    widthFactor: studioTrial ? 1 : null,
                    child: Text(
                      entry.$2,
                      style: body.copyWith(
                        fontSize: 16.5,
                        height: 1.25,
                        fontWeight: suggested == entry.$1
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: suggested == entry.$1
                            ? spec.palette.text
                            : spec.palette.textMuted,
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 12),
          AppTooltip(
            message: 'Use inventory · Buy only what’s missing for one craft',
            child: PlannerLightButton(
              key: const ValueKey('market-use-inventory'),
              label: 'Use inventory',
              inventory: true,
              value: useInventory,
              size: PlannerLightControls.buttonSize(context),
              onChanged: setUseInventory,
            ),
          ),
        ],
      );

      if (studioTrial) {
        Widget group(String label, Widget controls) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: captionStyle),
            const SizedBox(height: 5),
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: PlannerLightControls.buttonSize(context),
              ),
              child: Center(widthFactor: 1, heightFactor: 1, child: controls),
            ),
          ],
        );
        return Wrap(
          spacing: 24,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            searchField(math.min(width, 265 * scale), browse: true),
            group('Graphs', graphs),
            group('Period', periods),
            group('Mode', modes),
          ],
        );
      }
      final search = LayoutBuilder(
        builder: (_, available) => Align(
          alignment: Alignment.centerLeft,
          child: scaledMarketContent(
            math.min(fullSearchWidth, available.maxWidth),
            (width) => searchField(width, browse: true),
          ),
        ),
      );
      final groups = [
        if (inlineSearch) ('', search, 1.15),
        ('Graphs', graphs, .80),
        ('Period', periods, .65),
        if (!separateMode) ('Mode', modes, .92),
      ];
      // Share caption and control rows so each shorter control sits on the
      // same centerline as the middle graph and period.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!inlineSearch) ...[search, const SizedBox(height: 18)],
          Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: {
              for (var i = 0; i < groups.length; i++) ...{
                i * 2: inlineSearch && i == 0
                    ? MaxColumnWidth(
                        const FixedColumnWidth(fullSearchWidth),
                        FlexColumnWidth(groups[i].$3),
                      )
                    : FlexColumnWidth(groups[i].$3),
                if (i > 0) i * 2 - 1: FixedColumnWidth(gap),
              },
            },
            children: [
              TableRow(
                children: [
                  for (final group in groups) ...[
                    if (group != groups.first) const SizedBox.shrink(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: group.$1.isEmpty
                          ? const SizedBox.shrink()
                          : Text(group.$1, style: captionStyle),
                    ),
                  ],
                ],
              ),
              TableRow(
                children: [
                  for (final group in groups) ...[
                    if (group != groups.first) const SizedBox.shrink(),
                    group.$2,
                  ],
                ],
              ),
            ],
          ),
          if (separateMode) ...[
            const SizedBox(height: 16),
            Text('Mode', style: captionStyle),
            const SizedBox(height: 8),
            modes,
          ],
        ],
      );
    },
  );

  Widget manualSort() => SizedBox(
    width: 265,
    child: Row(
      children: [
        Text('Sort', style: small),
        const SizedBox(width: 10),
        Expanded(
          child: inset(
            AppSelect<String>(
              inline: true,
              value: sort,
              items: ['profit', ...sortNames.keys],
              labelFor: (v) => v == 'profit'
                  ? studioTrial && useInventory
                        ? 'After purchases'
                        : 'Most profit'
                  : sortNames[v]!,
              onChanged: (v) => change(() => sort = v!),
            ),
            padding: const EdgeInsets.fromLTRB(10, 2, 6, 2),
          ),
        ),
      ],
    ),
  );

  Widget openHeader(double width) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (studioTrial)
        SectionHeader(
          key: const ValueKey('centered-market-title'),
          title: 'Craft or sell',
          prioritizeTitle: true,
          trailing: priceStatus(),
        )
      else
        Stack(
          alignment: Alignment.center,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text(
                  'Craft or sell',
                  key: const ValueKey('centered-market-title'),
                  textAlign: TextAlign.left,
                  style: body.smallCapsHeading.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
              ),
            ),
            Align(alignment: Alignment.centerRight, child: priceStatus()),
          ],
        ),
      const SizedBox(height: studioTrial ? 16 : 30),
      Wrap(
        spacing: 20,
        runSpacing: 14,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          searchField(math.min(_searchWidth, width)),
          if (inputName.isNotEmpty) ownedEditor(),
          if (_trial)
            _Desk(spec, _itemArtwork).action(
              Icons.auto_awesome,
              'Assistant',
              () => _openMarketPage(_MarketSection.assistant, item: inputName),
            ),
          if (studioTrial && inputName.isNotEmpty)
            _Desk(spec, _itemArtwork).action(
              Icons.show_chart_rounded,
              'Price history',
              () => _openMarketPage(_MarketSection.browse, item: inputName),
            ),
          if (previewMarketExchange && inputName.isNotEmpty)
            _tradeLink(inputName),
          if (inputName.isNotEmpty && usesExample)
            Text(
              'Example · ${_MarketWorkspaceState._exampleQuantity} $inputName',
              style: small,
            ),
        ],
      ),
    ],
  );

  Widget _craftStarters(double width) {
    final ui = _Desk(spec, _itemArtwork);
    bool useful(String name) =>
        ids.containsKey(name) && consumers[name]?.any(ids.containsKey) == true;
    final held =
        widget.app.active.state.value.inventory.keys
            .where((name) => ownedFor(name) > 0 && useful(name))
            .toList()
          ..sort((a, b) {
            final order = ownedFor(b).compareTo(ownedFor(a));
            return order != 0 ? order : a.compareTo(b);
          });
    final samples = [
      'Wheat',
      'Iron Ore',
      'Ash Timber',
      'Milk',
      'Wool',
      'Potato',
    ];
    final materials = held.isEmpty ? samples.where(useful) : held.take(6);
    if (materials.isEmpty) return const SizedBox.shrink();
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(16) / 16,
    );
    final columns = (width / (310 * scale)).floor().clamp(1, 3);
    final itemWidth = math.min(
      (width - 12 * (columns - 1)) / columns,
      364 * scale,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(held.isEmpty ? 'Examples' : 'From inventory', style: sectionTitle),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            for (final (i, name) in materials.indexed)
              SizedBox(
                width: itemWidth,
                child: ui.clickable(
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        _itemArtwork(name, 42),
                        const SizedBox(width: 11),
                        Expanded(child: Text(name, style: ui.txt(16))),
                        const SizedBox(width: 8),
                        if (held.isNotEmpty)
                          InventoryCountBadge(owned: ownedFor(name)),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: ui.p.textMuted,
                        ),
                      ],
                    ),
                  ),
                  () => _openMarketPage(_MarketSection.craft, item: name),
                  index: i,
                  key: ValueKey('market-starter-$name'),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget enlargedContent() => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        openHeader(constraints.maxWidth),
        if (inputName.isNotEmpty) ...[
          const SizedBox(height: studioTrial ? 26 : 73 * .85),
          comparisonSections(constraints.maxWidth),
        ] else if (studioTrial) ...[
          const SizedBox(height: 26),
          _craftStarters(constraints.maxWidth),
        ],
      ],
    ),
  );

  Widget comparisonSections(double width) {
    final columns = comparisonColumns();
    if (studioTrial) {
      final ui = _Desk(spec, _itemArtwork);
      final scale = math.max(
        1.0,
        MediaQuery.textScalerOf(context).scale(16) / 16,
      );
      final hasRecipe = recipeFor(route) != null && route != inputName;
      final tableWidth = math.min(columns.total + 42, width);
      final beside = width - tableWidth >= (385 * scale) + 22;
      return Wrap(
        key: beside ? const ValueKey('centered-market-sections-beside') : null,
        spacing: 22,
        runSpacing: 18,
        children: [
          SizedBox(
            width: tableWidth,
            child: ui.surface(
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: comparison(availableWidth: tableWidth - 42),
              ),
            ),
          ),
          if (hasRecipe)
            SizedBox(
              width: math.min(
                beside ? width - tableWidth - 22 : width,
                560 * scale,
              ),
              child: StudioEntrance(
                page: route,
                distance: 6,
                child: ui.surface(recipeSection(), tinted: true),
              ),
            ),
        ],
      );
    }
    final recipeWidth = measureRecipe();
    final naturalGap = width >= columns.total + 80 + recipeWidth;
    final sectionGap = naturalGap ? 80.0 : 32.0;
    final beside = width >= columns.total + sectionGap + 250;
    final visibleRecipeWidth = math.min(
      recipeWidth,
      width - columns.total - sectionGap,
    );
    final hasRecipe = recipeFor(route) != null && route != inputName;
    final comparisonView = SizedBox(
      width: math.min(columns.total, width),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: comparison(),
      ),
    );
    final sections = beside
        ? Row(
            key: const ValueKey('centered-market-sections-beside'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              comparisonView,
              if (hasRecipe) ...[
                SizedBox(width: sectionGap),
                Expanded(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: visibleRecipeWidth,
                      child: recipeSection(),
                    ),
                  ),
                ),
              ],
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              comparisonView,
              if (hasRecipe) ...[
                const SizedBox(height: 32),
                Divider(height: 1, thickness: 1, color: rule),
                const SizedBox(height: 32),
                SizedBox(
                  width: math.min(recipeWidth, width),
                  child: recipeSection(),
                ),
              ],
            ],
          );
    return Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width * .945,
        child: FittedBox(
          fit: BoxFit.fitWidth,
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: sections),
        ),
      ),
    );
  }

  Widget scaledMarketContent(double width, Widget Function(double) buildChild) {
    final unscaledWidth = width / _contentScale;
    return SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.fitWidth,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: unscaledWidth,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(
                MediaQuery.textScalerOf(context).scale(1) *
                    1.15 /
                    _contentScale,
              ),
            ),
            child: buildChild(unscaledWidth),
          ),
        ),
      ),
    );
  }

  Widget pageContent() => LayoutBuilder(
    key: const ValueKey('market-enlarged-content'),
    builder: (_, constraints) =>
        scaledMarketContent(constraints.maxWidth, (_) => enlargedContent()),
  );

  int preorderDays(Map<String, dynamic> row) {
    final orders = window(row)['orders'] as List;
    var days = 0;
    for (var i = orders.length - 1; i > 0; i--) {
      if ((orders[i] as num?) == null || (orders[i] as num) <= 0) break;
      days++;
    }
    return days;
  }

  bool demandSignal(Map<String, dynamic> row) {
    final a = analysis(row);
    return (a['growth'] as num? ?? 0) > 0 ||
        (a['orderChange'] as num? ?? 0) > 0 ||
        preorderDays(row) >= 3;
  }

  bool eligible(Map<String, dynamic> row) {
    final a = analysis(row), name = row['name'] as String;
    if ((a['sales'] as num? ?? 0) <= 0 || !demandSignal(row)) return false;
    if (!recipes.containsKey(name)) return _categoryIsRaw(row);
    return inputsAvailable(name) && (profit(row) ?? 0) > 0;
  }

  bool _categoryIsRaw(Map<String, dynamic> row) =>
      row['category'] == 'Gathering' ||
      row['category'] == 'Hunting' ||
      (row['alsoIn'] as List).any((v) => v == 'Gathering' || v == 'Hunting');

  double preferenceScore(Map<String, dynamic> row, double highestProfit) {
    final a = analysis(row), p = profit(row);
    if (p == null) return 0;
    final previous = a['previousSales'] as num? ?? 0;
    final growth = previous > 0
        ? ((a['growth'] as num? ?? 0) / previous).clamp(0, 1)
        : 0.0;
    final persistence = preorderDays(row) / period;
    return .70 * p / highestProfit + .20 * growth + .10 * persistence;
  }

  bool _stockMatches(Map<String, dynamic> row) {
    if (supply == 'any') return true;
    final stock = stockFor(row['name'] as String);
    return supply == 'sold' && stock == 0 ||
        supply == 'stock' && stock != null && stock > 0 ||
        supply == 'returned' && analysis(row)['returned'] == true;
  }

  List<Map<String, dynamic>> filterRows() {
    final rows = this.rows.values
        .where(_browseMatches)
        .where(_stockMatches)
        .toList();
    if (browseQuery.isNotEmpty && suggested) {
      rows.sort((a, b) {
        final left = a['name'] as String, right = b['name'] as String;
        final order = _searchRank(left).compareTo(_searchRank(right));
        return order != 0 ? order : left.compareTo(right);
      });
      return rows;
    }
    if (suggested) {
      final signals = <String, ({_Pick tier, num strength, String reason})>{};
      _suggestionReasons.clear();
      for (final row in rows) {
        final name = row['name'] as String;
        final key = keyFor(name)!;
        final item = quote(name);
        if (item == null || priceFor(name) == null) continue;
        final orders = item.bookIsFresh(today, _displayAge)
            ? item.preorderCount ?? 0
            : 0;
        final margin = profit(row);
        if (history.hasEarlierDay(key, period, today) && eligible(row)) {
          signals[name] = (
            tier: _Pick.trend,
            strength: margin ?? 0,
            reason: trendReason(row),
          );
        } else if (margin != null && margin > 0 && inputsAvailable(name)) {
          signals[name] = (
            tier: _Pick.craft,
            strength: margin,
            reason: useInventory
                ? 'Earns silver after purchases'
                : 'Profitable to craft',
          );
        } else if (orders > 0) {
          signals[name] = (
            tier: _Pick.preorders,
            strength: orders,
            reason: 'Open preorders',
          );
        } else if (ownedFor(name) > 0) {
          signals[name] = (
            tier: _Pick.owned,
            strength: ownedFor(name) * priceFor(name)!,
            reason: 'In your inventory',
          );
        } else if (item.quoteIsFresh(today, _displayAge) &&
            (item.totalTrades ?? 0) > 0) {
          signals[name] = (
            tier: _Pick.trades,
            strength: item.totalTrades!,
            reason: 'Most traded · all time',
          );
        }
      }
      final hasPicks = signals.values.any(
        (signal) => signal.tier != _Pick.trades,
      );
      rows.removeWhere((row) {
        final signal = signals[row['name']];
        return signal == null || (hasPicks && signal.tier == _Pick.trades);
      });
      final highest = signals.values
          .where((s) => s.tier == _Pick.trend)
          .fold<double>(1, (top, s) => math.max(top, s.strength.toDouble()));
      for (final row in rows) {
        final name = row['name'] as String, signal = signals[name]!;
        _suggestionReasons[name] = signal.reason;
        if (signal.tier == _Pick.trend) {
          signals[name] = (
            tier: _Pick.trend,
            strength: profit(row) != null
                ? 1 + preferenceScore(row, highest)
                : 0.0,
            reason: signal.reason,
          );
        }
      }
      rows.sort((a, b) {
        final nameA = a['name'] as String, nameB = b['name'] as String;
        final x = signals[nameA]!, y = signals[nameB]!;
        final byTier = x.tier.index.compareTo(y.tier.index);
        if (byTier != 0) return byTier;
        final byStrength = y.strength.compareTo(x.strength);
        if (byStrength != 0) return byStrength;
        if (x.tier == _Pick.trend) {
          final sales = (analysis(b)['sales'] as num).compareTo(
            analysis(a)['sales'] as num,
          );
          if (sales != 0) return sales;
        }
        return nameA.compareTo(nameB);
      });
      if (!hasPicks && rows.length > 6) return rows.sublist(0, 6);
    } else {
      final field = {
        'growth': 'growth',
        'sales': 'sales',
        'cover': 'cover',
        'orders': 'orders',
        'priceUp': 'change',
        'priceDown': 'change',
        'volatility': 'volatility',
      }[sort];
      num? value(Map<String, dynamic> r) =>
          sort == 'profit' ? profit(r) : analysis(r)[field] as num?;
      rows.sort((a, b) {
        if (browseQuery.isNotEmpty) {
          final exactA = (a['name'] as String).toLowerCase() == browseQuery;
          final exactB = (b['name'] as String).toLowerCase() == browseQuery;
          if (exactA != exactB) return exactA ? -1 : 1;
        }
        final av = value(a), bv = value(b);
        if (av == null && bv != null) return 1;
        if (av != null && bv == null) return -1;
        if (av != null && bv != null && av != bv) {
          return av.compareTo(bv) *
              (sort == 'cover' || sort == 'priceDown' ? 1 : -1);
        }
        return (a['name'] as String).compareTo(b['name'] as String);
      });
    }
    return rows;
  }

  int _searchRank(String name) {
    final lower = name.toLowerCase();
    return lower == browseQuery
        ? 0
        : lower.startsWith(browseQuery)
        ? 1
        : 2;
  }

  String trendReason(Map<String, dynamic> row) {
    final previous = analysis(row)['previousSales'] as num? ?? 0;
    if (previous > 0 &&
        (analysis(row)['growth'] as num? ?? 0) / previous > .5) {
      return 'Sales rising';
    }
    if (analysis(row)['stock'] == 0 && preorderDays(row) >= 3) {
      return 'Preorders for ${preorderDays(row)} days';
    }
    if ((analysis(row)['growth'] as num? ?? 0) > 0) return 'Sales rising';
    return (analysis(row)['orderChange'] as num? ?? 0) > 0
        ? 'More preorders'
        : 'Steady preorders';
  }
}
