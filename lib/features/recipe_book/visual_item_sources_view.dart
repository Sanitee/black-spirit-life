part of 'recipe_book_item_info_view.dart';

double _exchangeCellWidth(BuildContext context) {
  final painter = TextPainter(
    text: TextSpan(
      text: 'Breath of Narcion  ×1',
      style: ItemDetailStyle.body(
        context.visualTheme,
      ).copyWith(fontWeight: FontWeight.w600),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = math.max(144.0, painter.width);
  painter.dispose();
  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return width + 40 + 10 + 12 + 16 + 10 + 32 + 6 + 30 * scale + 40;
}

double _visualSourceWidth(BuildContext context, VisualItemSource source) =>
    source == VisualItemSource.mysticBeasts
    ? _exchangeCellWidth(context) * 2 + 20 + 38
    : 620 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, 1.5);

class _VisualSourcesSection extends StatelessWidget {
  const _VisualSourcesSection({
    required this.source,
    required this.controller,
    required this.mode,
    required this.leadingSpacing,
  });
  final VisualItemSource source;
  final RecipeBookController controller;
  final CraftMode mode;
  final double leadingSpacing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: _itemInfoSpacing(context, leadingSpacing)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _InfoSectionHeading(title: 'How to Obtain', spec: context.visualTheme),
        const SizedBox(height: 13),
        if (source == VisualItemSource.mysticBeasts)
          _MysticBeastExchangeList(controller: controller, mode: mode)
        else
          const _ParchmentVendors(),
      ],
    ),
  );
}

class _MysticBeastExchangeList extends StatefulWidget {
  const _MysticBeastExchangeList({
    required this.controller,
    required this.mode,
  });
  final RecipeBookController controller;
  final CraftMode mode;
  @override
  State<_MysticBeastExchangeList> createState() =>
      _MysticBeastExchangeListState();
}

class _MysticBeastExchangeListState extends State<_MysticBeastExchangeList> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _disclosureFocus = FocusNode();
  final _scroll = ScrollController();
  bool _expanded = true;
  List<VisualExchangeItem> _rows = mysticBeastExchanges;

  void _toggle() {
    if (_expanded) _searchFocus.unfocus();
    setState(() => _expanded = !_expanded);
  }

  void _filter(String value) {
    final words = value.toLowerCase().trim().split(RegExp(r'\s+'));
    setState(
      () => _rows = mysticBeastExchanges
          .where(
            (row) =>
                words.every((word) => row.name.toLowerCase().contains(word)),
          )
          .toList(),
    );
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _disclosureFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final p = spec.palette;
    final body = ItemDetailStyle.body(spec);
    final meta = ItemDetailStyle.meta(spec).copyWith(color: p.textMuted);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final receiveWidth = math.max(76.0, 38 + 30 * scale);
    TextSpan label(VisualExchangeItem row) => TextSpan(
      style: body,
      children: [
        TextSpan(
          text: row.name,
          style: body.copyWith(fontWeight: FontWeight.w600),
        ),
        TextSpan(text: '  ×1', style: meta),
      ],
    );
    Widget labels() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      color: p.surfaceInset.withValues(alpha: .38),
      child: Row(
        children: [
          Expanded(child: Text('Give', style: meta)),
          SizedBox(
            width: receiveWidth,
            child: Text('Receive', textAlign: TextAlign.center, style: meta),
          ),
        ],
      ),
    );
    double height(VisualExchangeItem row, double width) {
      final painter =
          TextPainter(
            text: label(row),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(
            maxWidth: math.max(
              1,
              width - 40 - 10 - 12 - 16 - 10 - receiveWidth - 20,
            ),
          );
      final result = math.max(40, painter.height).ceilToDouble() + 26;
      painter.dispose();
      return result;
    }

    Widget exchange(
      VisualExchangeItem row,
      bool stripe,
      double rowHeight,
    ) => Semantics(
      label:
          '${row.name}: exchange 1 for ${row.outputCount} Remnants of Mystic Beasts',
      child: Container(
        key: ValueKey('source-exchange:${row.id}'),
        height: rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: stripe ? p.primary.withValues(alpha: .09) : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: p.trimBright.withValues(alpha: .22)),
          ),
        ),
        child: ExcludeSemantics(
          child: Row(
            children: [
              ItemIconFrame(
                size: 40,
                grade: row.grade,
                child: Image.asset(row.asset, fit: BoxFit.contain),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text.rich(label(row))),
              const SizedBox(width: 12),
              Icon(Icons.arrow_forward_rounded, size: 16, color: p.textMuted),
              const SizedBox(width: 10),
              SizedBox(
                width: receiveWidth,
                child: Row(
                  children: [
                    ModeItemIcon(
                      controller: widget
                          .controller
                          .modeController
                          .owner
                          .modes[widget.mode]!,
                      catalogRepository: widget.controller.catalogRepository,
                      name: 'Remnants of Mystic Beasts',
                      size: 32,
                      showFrame: false,
                      searchAcrossModes: true,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${row.outputCount}',
                        textAlign: TextAlign.right,
                        style: body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AvailabilityGameIcon(
                artwork: AvailabilityArtwork.npc,
                size: 16,
                color: p.textMuted,
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    style: body.copyWith(color: p.textMuted),
                    children: [
                      const TextSpan(text: 'Exchange at '),
                      TextSpan(
                        text: 'Dalishain',
                        style: body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Semantics(
                expanded: _expanded,
                label: '${_expanded ? 'Hide' : 'Show'} exchanges at Dalishain',
                child: QuietIconButton(
                  key: const ValueKey('exchange-disclosure'),
                  focusNode: _disclosureFocus,
                  onPressed: _toggle,
                  padding: const EdgeInsets.all(7),
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(28, 28)),
                    maximumSize: const WidgetStatePropertyAll(Size(28, 28)),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    overlayColor: WidgetStatePropertyAll(
                      p.primaryBright.withValues(alpha: .12),
                    ),
                    shape: const WidgetStatePropertyAll(CircleBorder()),
                    side: WidgetStateProperty.resolveWith(
                      (states) => BorderSide(
                        color: states.contains(WidgetState.focused)
                            ? p.primaryBright
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  icon: ExcludeSemantics(
                    child: AnimatedRotation(
                      turns: _expanded ? .5 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : spec.motion.interactionDuration,
                      curve: Curves.easeOutCubic,
                      child: AppVectorGlyph(
                        'chevron-down',
                        size: 14,
                        color: p.text,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Visibility(
          visible: _expanded,
          maintainState: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              AppTextField(
                key: const ValueKey('exchange-search'),
                controller: _search,
                focusNode: _searchFocus,
                onChanged: _filter,
                textStyle: body,
                hintText:
                    'Search ${mysticBeastExchanges.length} exchange items',
                semanticLabel: 'Search exchange items',
                minimumHeight: 40 + 14 * (scale - 1),
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: AppSearchClear(
                  controller: _search,
                  onClear: () {
                    _search.clear();
                    _filter('');
                  },
                ),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  // Keep the column layout still while filtering. Only its contents change.
                  final two =
                      constraints.maxWidth >=
                      _exchangeCellWidth(context) * 2 + 20 - 1;
                  final columns = two ? 2 : 1;
                  // Reserve the scrollbar gutter in both modes.
                  final cellWidth =
                      (constraints.maxWidth - 10 - (two ? 20 : 0)) / columns;
                  final rowCount = (_rows.length / columns).ceil();
                  double rowHeight(int index) {
                    final first = index * columns;
                    return two && first + 1 < _rows.length
                        ? math.max(
                            height(_rows[first], cellWidth),
                            height(_rows[first + 1], cellWidth),
                          )
                        : height(_rows[first], cellWidth);
                  }

                  // Show five complete rows when they fit. Short searches use only
                  // their actual rows; the reading viewport handles shorter windows.
                  final visibleRows = List.generate(
                    math.min(rowCount, 5),
                    rowHeight,
                  );
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Row(
                          children: [
                            Expanded(child: labels()),
                            if (two) ...[
                              const SizedBox(width: 20),
                              Expanded(child: labels()),
                            ],
                          ],
                        ),
                      ),
                      if (_rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text('No matches', style: meta),
                        )
                      else
                        _ReferenceExchangeViewport(
                          rowHeights: visibleRows,
                          child: Scrollbar(
                            controller: _scroll,
                            thumbVisibility: true,
                            child: ListView.builder(
                              key: const ValueKey('exchange-list'),
                              controller: _scroll,
                              primary: false,
                              padding: const EdgeInsets.only(right: 10),
                              itemCount: rowCount,
                              itemBuilder: (context, index) => Row(
                                children: [
                                  Expanded(
                                    child: exchange(
                                      _rows[index * columns],
                                      index.isEven,
                                      rowHeight(index),
                                    ),
                                  ),
                                  if (two) ...[
                                    const SizedBox(width: 20),
                                    Expanded(
                                      child: index * columns + 1 < _rows.length
                                          ? exchange(
                                              _rows[index * columns + 1],
                                              index.isEven,
                                              rowHeight(index),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Text(
                'Furniture: full durability. Open the received bundle.',
                style: meta,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ParchmentVendors extends StatelessWidget {
  const _ParchmentVendors();
  @override
  Widget build(BuildContext context) {
    final p = context.visualTheme.palette;
    final body = ItemDetailStyle.body(context.visualTheme);
    final meta = ItemDetailStyle.meta(
      context.visualTheme,
    ).copyWith(color: p.textMuted);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final openMap = ItemSourceNavigationScope.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SharedSilverAmount(value: 10000000, style: body, suffix: ' each'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final two = constraints.maxWidth >= 530 * scale;
            final width =
                (constraints.maxWidth - (two ? 16 : 0)) / (two ? 2 : 1);
            return Wrap(
              spacing: 16,
              runSpacing: 0,
              children: [
                for (
                  var index = 0;
                  index < mysticalParchmentVendors.length;
                  index++
                )
                  SizedBox(
                    width: width,
                    child: _VendorLocationRow(
                      vendor: mysticalParchmentVendors[index],
                      stripe: (index ~/ (two ? 2 : 1)).isEven,
                      openMap: openMap,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Text('Talishia is the Mansion Manager in Grána.', style: meta),
      ],
    );
  }
}

class _VendorLocationRow extends StatelessWidget {
  const _VendorLocationRow({
    required this.vendor,
    required this.stripe,
    this.openMap,
  });
  final VisualItemVendor vendor;
  final bool stripe;
  final OpenPlannerMapLookup? openMap;
  void _navigate(BuildContext context) {
    final navigate = openMap;
    if (navigate == null) return;
    final coordinator = AppOverlayCoordinatorScope.maybeOf(context);
    final navigator = Navigator.of(context);
    coordinator?.dismissTop();
    // Close transient item/recipe dialogs before revealing the retained map.
    navigator.popUntil((route) => route is! PopupRoute);
    navigate(
      PlannerMapLookupRequest(
        materialName: 'Mystical Parchment',
        source: PlannerMapLookupSource.npcVendors,
        vendorId: vendor.id,
      ),
    );
  }

  Future<void> _menu(BuildContext context, Offset position) async {
    if (openMap == null) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final chosen = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.place_outlined, size: 19),
              SizedBox(width: 10),
              Text('Show on map'),
            ],
          ),
        ),
      ],
    );
    if (chosen == true && context.mounted) _navigate(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.visualTheme.palette;
    final body = ItemDetailStyle.body(context.visualTheme);
    final meta = ItemDetailStyle.meta(
      context.visualTheme,
    ).copyWith(color: p.textMuted);
    return GestureDetector(
      onSecondaryTapUp: (details) => _menu(context, details.globalPosition),
      child: Container(
        key: ValueKey('source-vendor:${vendor.name}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: stripe ? p.primary.withValues(alpha: .09) : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: p.trimBright.withValues(alpha: .22)),
          ),
        ),
        child: Row(
          children: [
            AvailabilityGameIcon(
              artwork: AvailabilityArtwork.npc,
              size: 18,
              color: p.textMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    vendor.name,
                    style: body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    vendor.town == vendor.region
                        ? vendor.town
                        : '${vendor.town} · ${vendor.region}',
                    style: meta,
                  ),
                ],
              ),
            ),
            if (openMap != null)
              QuietIconButton(
                key: ValueKey('vendor-map:${vendor.name}'),
                onPressed: () => _navigate(context),
                icon: Semantics(
                  label: 'Show ${vendor.name} on map',
                  child: Icon(
                    Icons.place_outlined,
                    size: 18,
                    color: p.textMuted,
                  ),
                ),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: const EdgeInsets.all(6),
              ),
          ],
        ),
      ),
    );
  }
}
