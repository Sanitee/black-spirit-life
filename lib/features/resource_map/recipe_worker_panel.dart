import 'dart:async';
import 'dart:math' as math;

import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_number_input/bdo_number_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/formatting/planner_formatters.dart';
import 'recipe_worker_catalog.dart';
import 'recipe_worker_controller.dart';

typedef RecipeItemArtwork = Widget Function(String name, double size);

class RecipeWorkerPanel extends StatefulWidget {
  const RecipeWorkerPanel({
    required this.controller,
    required this.artwork,
    this.checklist = false,
    this.hasSpot,
    this.onSpot,
    this.onClose,
    this.onSetup,
    this.onNode,
    this.hosted = false,
    super.key,
  });
  final RecipeWorkerController controller;
  final RecipeItemArtwork artwork;
  final bool checklist;
  final bool Function(String name)? hasSpot;
  final ValueChanged<String>? onSpot;
  final VoidCallback? onClose, onSetup;
  final ValueChanged<String>? onNode;
  final bool hosted;
  @override
  State<RecipeWorkerPanel> createState() => _RecipeWorkerPanelState();
}

class _RecipeWorkerPanelState extends State<RecipeWorkerPanel> {
  late final _budget = TextEditingController(
    text: formatQuantity(widget.controller.budget.toDouble()),
  );
  Timer? _debounce;
  bool _pendingBudget = false;
  bool _pickerOpen = false, _investedOpen = false;
  bool _recipesExpanded = false;
  String _recipeQuery = '';
  final _recipeSearchText = TextEditingController();
  late final _itemSearchText = TextEditingController(
    text: widget.controller.itemQuery,
  );
  String? _editingRecipe;
  final _collapsedGroups = <String>{};
  final _collapsedMaterials = <String>{};
  final _scrolls = <String, ScrollController>{};
  final _recipeSearchAnchor = GlobalKey();
  final _denied = <String, int>{};
  ScrollController _scroll(String key) => _scrolls.putIfAbsent(key, () {
    final value = ScrollController(
      initialScrollOffset: widget.controller.scrollOffsets[key] ?? 0,
    );
    value.addListener(
      () => widget.controller.scrollOffsets[key] = value.offset,
    );
    return value;
  });
  void _deny(String key) =>
      setState(() => _denied[key] = (_denied[key] ?? 0) + 1);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.controller.load());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _budget.dispose();
    _recipeSearchText.dispose();
    _itemSearchText.dispose();
    for (final controller in _scrolls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  RecipeWorkerResources? _resources;

  bool _isManual(RecipeWorkerLeaf leaf) {
    final data = widget.controller.data;
    if (data == null) return false;
    if (_resources?.data != data) _resources = RecipeWorkerResources(data);
    return _resources!.handGathered(leaf, widget.hasSpot);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final p = context.mapChrome;
      final page = widget.checklist ? RecipeWorkerPage.recipe : c.page;
      final manual = widget.checklist
          ? c.leaves.where(_isManual).toList()
          : const <RecipeWorkerLeaf>[];
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.checklist ||
              (!widget.hosted && page != RecipeWorkerPage.recipe)) ...[
            _header(context, page, manual),
            const SizedBox(height: 10),
          ],
          if (!widget.checklist) ...[
            _planControls(context, page),
            SizedBox(height: page == RecipeWorkerPage.recipe ? 6 : 12),
          ],
          // These controls are outside the scrolling list, even in long plans.
          if (!widget.checklist && page == RecipeWorkerPage.nodes) ...[
            _investmentTabs(context),
            const SizedBox(height: 10),
          ],
          Flexible(
            fit: FlexFit.loose,
            child: ResourceMapGlassPane.navigationViewport(
              context,
              sideInset: 14,
              child: ListView(
                key: ValueKey(
                  'recipe-panel-${widget.checklist ? 'checklist' : page.name}-${page == RecipeWorkerPage.nodes ? _investedOpen : ''}',
                ),
                controller: _scroll(
                  widget.checklist
                      ? 'checklist'
                      : page == RecipeWorkerPage.nodes
                      ? 'nodes-$_investedOpen'
                      : page.name,
                ),
                shrinkWrap: true,
                primary: false,
                padding: const EdgeInsets.all(4),
                children: [
                  if (page == RecipeWorkerPage.recipe) ...[
                    if (widget.checklist)
                      _recipeShelf(context)
                    else if (_recipesExpanded)
                      _expandedRecipes(context),
                    if (_pickerOpen) _recipePicker(context),
                    if (widget.checklist || _recipesExpanded || _pickerOpen)
                      const SizedBox(height: 12),
                  ],
                  if (c.busy && c.plan == null)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (c.error case final error?) ...[
                    Text(error, style: TextStyle(color: p.error)),
                    TextButton.icon(
                      onPressed: c.busy ? null : () => unawaited(c.reset()),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Try again'),
                    ),
                  ],
                  if (!widget.checklist && page == RecipeWorkerPage.items) ...[
                    TextField(
                      key: const ValueKey('recipe-workers-item-search'),
                      controller: _itemSearchText,
                      decoration: InputDecoration(
                        hintText: 'Search items',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: MapSearchClear(
                          controller: _itemSearchText,
                          onClear: () {
                            _itemSearchText.clear();
                            setState(() => c.itemQuery = '');
                          },
                        ),
                      ),
                      onChanged: (v) => setState(() => c.itemQuery = v),
                    ),
                    const SizedBox(height: 10),
                    for (final r in c.addableItems.where(
                      (r) => r.name.toLowerCase().contains(
                        c.itemQuery.toLowerCase(),
                      ),
                    ))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _DeniedCard(
                          attempt: _denied[r.id] ?? 0,
                          child: _frame(
                            context,
                            child: Row(
                              children: [
                                _bay(context, r.name),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    r.name,
                                    style: TextStyle(
                                      color: p.text,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                QuietIconButton(
                                  key: ValueKey('recipe-extra-${r.id}'),
                                  tooltip: 'Add ${r.name} node',
                                  onPressed:
                                      c.busy || _pendingBudget || c.plan == null
                                      ? null
                                      : () async {
                                          final added = await c.addItem(r.id);
                                          if (mounted && !added) _deny(r.id);
                                        },
                                  icon: const Icon(
                                    Icons.add_circle_outline,
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ] else if (!widget.checklist &&
                      page == RecipeWorkerPage.nodes) ...[
                    for (final node in c.investmentNodes.where(
                      (n) => c.investedNodeIds.contains(n.id) == _investedOpen,
                    ))
                      _nodeRow(context, node),
                    if (!c.busy &&
                        !c.investmentNodes.any(
                          (n) =>
                              c.investedNodeIds.contains(n.id) == _investedOpen,
                        ))
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _investedOpen
                              ? 'No invested nodes.'
                              : c.investmentNodes.isEmpty
                              ? 'No nodes selected.'
                              : 'All checked.',
                          style: TextStyle(color: p.muted),
                        ),
                      ),
                  ] else if (widget.checklist)
                    for (final leaf in manual) _gatherRow(context, leaf)
                  else ...[
                    for (final group in c.groups) _group(context, group),
                  ],
                  if (page == RecipeWorkerPage.recipe &&
                      !c.busy &&
                      (widget.checklist
                          ? manual.isEmpty && !_pickerOpen && c.error == null
                          : c.targets.isNotEmpty && c.demands.isEmpty))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        widget.checklist
                            ? 'Add a recipe to see what to gather.'
                            : 'No worker-node ingredients.',
                        style: TextStyle(color: p.muted, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _header(
    BuildContext context,
    RecipeWorkerPage page,
    List<RecipeWorkerLeaf> manual,
  ) {
    final c = widget.controller, p = context.mapChrome;
    return Row(
      children: [
        if (page != RecipeWorkerPage.recipe)
          QuietIconButton(
            tooltip: 'Back',
            onPressed: c.back,
            icon: const Icon(Icons.arrow_back, size: 20),
          )
        else
          Icon(Icons.checklist_rounded, size: 21, color: p.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            widget.checklist ? 'Checklist' : c.pageTitle,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: p.text,
            ),
          ),
        ),
        if (widget.checklist && manual.isNotEmpty)
          Text(
            '${manual.where((l) => c.checkedItems.contains(l.name)).length} / ${manual.length}',
            style: TextStyle(fontSize: 13, color: p.muted),
          ),
        if (widget.checklist && widget.onClose != null)
          QuietIconButton(
            tooltip: 'Close checklist',
            onPressed: widget.onClose,
            icon: const Icon(Icons.close, size: 20),
          ),
      ],
    );
  }

  Widget _planControls(
    BuildContext context,
    RecipeWorkerPage page,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final c = widget.controller, p = context.mapChrome;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final hasRecipes = page == RecipeWorkerPage.recipe;
      const recipeWidth = 76.0, gap = 12.0;
      final inlineRecipes =
          hasRecipes &&
          constraints.maxWidth >= 2 * 68 * scale + 2 * gap + recipeWidth;
      final width = math.min(
        94 * scale,
        (constraints.maxWidth - gap - (inlineRecipes ? recipeWidth + gap : 0)) /
            2,
      );
      final remaining = c.busy || _pendingBudget
          ? '…'
          : (c.plan?.remaining ?? c.budget).toString();
      final numberStyle = TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: p.text,
      );
      final fields = <Widget>[
        SizedBox(
          width: width,
          child: _cpField(
            context,
            'CP budget',
            TextField(
              key: const ValueKey('recipe-workers-budget'),
              controller: _budget,
              textAlignVertical: TextAlignVertical.center,
              keyboardType: TextInputType.number,
              inputFormatters: groupedNumberFormatters([
                FilteringTextInputFormatter.allow(RegExp(r'[0-9., ]')),
                LengthLimitingTextInputFormatter(7),
              ]),
              style: numberStyle,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: p.muted.withValues(alpha: .5)),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: p.accent, width: 2),
                ),
                filled: false,
              ),
              onChanged: (text) {
                _debounce?.cancel();
                setState(() => _pendingBudget = true);
                final value = parseWholeQuantity(text);
                if (value != null && value >= 0 && value <= 999999) {
                  _debounce = Timer(const Duration(milliseconds: 300), () {
                    if (!mounted) return;
                    setState(() => _pendingBudget = false);
                    unawaited(c.setBudget(value));
                  });
                }
              },
              onTapOutside: (_) {
                if (_budget.text.isEmpty) {
                  _budget.text = formatQuantity(c.budget.toDouble());
                  setState(() => _pendingBudget = false);
                }
              },
            ),
          ),
        ),
        const SizedBox(width: gap),
        SizedBox(
          width: width,
          child: _cpField(
            context,
            'CP left',
            Semantics(
              label: hasRecipes ? 'CP left, view planned nodes' : 'CP left',
              child: InkWell(
                key: const ValueKey('recipe-workers-nodes'),
                onTap: hasRecipes
                    ? () => c.showPage(RecipeWorkerPage.nodes)
                    : null,
                child: Row(
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          remaining,
                          key: const ValueKey('recipe-workers-remaining'),
                          style: numberStyle,
                        ),
                      ),
                    ),
                    if (hasRecipes) ...[
                      const SizedBox(width: 3),
                      Icon(Icons.chevron_right, size: 17, color: p.muted),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ...fields,
              const Spacer(),
              if (inlineRecipes) _recipeSummary(context),
            ],
          ),
          if (hasRecipes) ...[
            const SizedBox(height: 12),
            _planActions(
              context,
              recipePicker: inlineRecipes ? null : _recipeSummary(context),
            ),
          ],
        ],
      );
    },
  );

  Widget _recipeSummary(BuildContext context) {
    final c = widget.controller, p = context.mapChrome;
    final label = c.targets.isEmpty
        ? 'No recipes selected'
        : _recipesExpanded
        ? 'Hide recipes'
        : 'Show recipes';
    final enabled = c.catalog != null && !c.busy && !_pendingBudget;
    final buttonStyle = TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: p.accent,
    );
    return SizedBox(
      key: const ValueKey('recipe-workers-framed-pair'),
      width: 76,
      child: ResourceMapPill(
        selected: _recipesExpanded,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              expanded: _recipesExpanded,
              child: AppTooltip(
                message: [label, ...c.targets].join('\n'),
                child: SizedBox(
                  height: 41,
                  child: TextButton(
                    key: const ValueKey('recipe-workers-summary'),
                    style: buttonStyle.copyWith(
                      shape: const WidgetStatePropertyAll(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(7),
                          ),
                        ),
                      ),
                    ),
                    onPressed: c.targets.isEmpty ? null : _toggleRecipes,
                    child: Semantics(
                      label: [label, ...c.targets].join(', '),
                      excludeSemantics: true,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (c.targets.isEmpty)
                                Icon(
                                  Icons.menu_book_outlined,
                                  color: p.accent,
                                  size: 24,
                                ),
                              for (
                                var i = 0;
                                i < math.min(2, c.targets.length);
                                i++
                              ) ...[
                                if (i != 0) const SizedBox(width: 4),
                                widget.artwork(
                                  c.targets[i],
                                  c.targets.length == 1 ? 38 : 32,
                                ),
                              ],
                            ],
                          ),
                          if (c.targets.length > 2)
                            Positioned(
                              right: 1,
                              bottom: 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: p.controlInset,
                                  border: Border.all(color: p.accent),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  child: Text(
                                    '+${c.targets.length - 2}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.text,
                                    ),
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
            ),
            Divider(height: 1, thickness: 1, color: p.divider),
            AppTooltip(
              message: 'Add recipe',
              child: SizedBox(
                height: 22,
                child: TextButton(
                  key: const ValueKey('recipe-workers-picker'),
                  style: buttonStyle.copyWith(
                    shape: const WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(7),
                        ),
                      ),
                    ),
                  ),
                  onPressed: enabled ? _openRecipePicker : null,
                  child: const Icon(
                    Icons.add,
                    size: 17,
                    semanticLabel: 'Add recipe',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _planActions(BuildContext context, {Widget? recipePicker}) {
    final c = widget.controller, p = context.mapChrome;
    final style = TextButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: p.text,
      iconColor: p.accent,
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    );
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        key: const ValueKey('recipe-workers-actions'),
        alignment: recipePicker == null
            ? WrapAlignment.start
            : WrapAlignment.spaceBetween,
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            key: const ValueKey('recipe-workers-auto'),
            style: style.copyWith(
              backgroundColor: WidgetStatePropertyAll(
                p.accent.withValues(alpha: .10),
              ),
            ),
            onPressed: c.busy || _pendingBudget || c.targets.isEmpty
                ? null
                : () => unawaited(c.reset()),
            icon: const Icon(Icons.restart_alt, size: 22),
            label: const Text('Auto'),
          ),
          ?recipePicker,
          TextButton.icon(
            key: const ValueKey('recipe-workers-add-items'),
            style: style,
            onPressed: c.plan == null || c.busy || _pendingBudget
                ? null
                : () => c.showPage(RecipeWorkerPage.items),
            icon: const Icon(Icons.add, size: 22),
            label: const Text('Add items'),
          ),
          // Compact map sheets have no desktop Plan header.
          if (widget.onSetup != null)
            QuietIconButton(
              tooltip: 'Worker settings',
              onPressed: widget.onSetup,
              icon: const Icon(Icons.settings_outlined, size: 21),
            ),
        ],
      ),
    );
  }

  Widget _expandedRecipes(BuildContext context) {
    final c = widget.controller, p = context.mapChrome;
    final enabled = c.catalog != null && !c.busy && !_pendingBudget;
    return Column(
      key: const ValueKey('recipe-workers-expanded'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final name in c.targets)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _frame(
              context,
              child: Row(
                key: ValueKey('recipe-shelf-$name'),
                children: [
                  _bay(context, name),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Text(
                        name,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: QuietIconButton(
                      key: ValueKey('recipe-remove-$name'),
                      tooltip: 'Remove $name from selection',
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: const EdgeInsets.all(6),
                      onPressed: enabled
                          ? () {
                              setState(() {
                                _pickerOpen = false;
                                _editingRecipe = null;
                                if (c.targets.length == 1) {
                                  _recipesExpanded = false;
                                }
                              });
                              unawaited(c.removeRecipe(name));
                            }
                          : null,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _investmentTabs(BuildContext context) {
    final c = widget.controller;
    final done = c.investmentNodes
        .where((n) => c.investedNodeIds.contains(n.id))
        .length;
    return Row(
      children: [
        for (final invested in [false, true])
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: invested ? 0 : 6),
              child: ResourceMapPill(
                selected: _investedOpen == invested,
                child: TextButton(
                  key: ValueKey(
                    invested
                        ? 'recipe-workers-invested'
                        : 'recipe-workers-to-invest',
                  ),
                  onPressed: () => setState(() => _investedOpen = invested),
                  child: Text(
                    invested
                        ? 'Invested $done'
                        : 'To invest ${c.investmentNodes.length - done}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _revealRecipeControls({bool picker = false}) {
    if (widget.checklist) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final search = _recipeSearchAnchor.currentContext;
      if (picker && search != null) {
        unawaited(Scrollable.ensureVisible(search));
        return;
      }
      final scroll = _scrolls[RecipeWorkerPage.recipe.name];
      if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  void _toggleRecipes() {
    setState(() {
      _recipesExpanded = !_recipesExpanded;
      _pickerOpen = false;
      _editingRecipe = null;
    });
    if (_recipesExpanded) _revealRecipeControls();
  }

  void _openRecipePicker([String? replacing]) {
    setState(() {
      _pickerOpen = !_pickerOpen || _editingRecipe != replacing;
      _editingRecipe = replacing;
      _recipeQuery = '';
      _recipeSearchText.clear();
    });
    if (_pickerOpen) _revealRecipeControls(picker: true);
  }

  Widget _recipeShelf(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final c = widget.controller, p = context.mapChrome;
      final visibleTargets = c.targets
          .where((name) => c.leavesByTarget[name]?.any(_isManual) == true)
          .toList();
      final columns =
          (constraints.maxWidth /
                  (108 * MediaQuery.textScalerOf(context).scale(1)))
              .floor()
              .clamp(1, 3);
      final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
      final enabled =
          c.catalog != null && c.data != null && !c.busy && !_pendingBudget;
      final labelStyle = TextStyle(
        color: p.text,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      );
      var labelHeight = 0.0;
      for (final name in visibleTargets) {
        final measure = TextPainter(
          text: TextSpan(
            text: name,
            style: DefaultTextStyle.of(context).style.merge(labelStyle),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: width - 16);
        labelHeight = math.max(labelHeight, measure.height);
        measure.dispose();
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visibleTargets.isNotEmpty) ...[
            Divider(height: 12, color: p.divider),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in visibleTargets)
                  SizedBox(
                    width: width,
                    child: _frame(
                      context,
                      leadingWidth: null,
                      child: Stack(
                        children: [
                          InkWell(
                            key: ValueKey('recipe-shelf-$name'),
                            onTap: enabled
                                ? () => _openRecipePicker(name)
                                : null,
                            borderRadius: BorderRadius.circular(7),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  decoration: BoxDecoration(
                                    color: p.accent.withValues(
                                      alpha: .12 * p.materialOpacity,
                                    ),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(7),
                                    ),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  alignment: Alignment.center,
                                  child: widget.artwork(name, 34),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    8,
                                    8,
                                    10,
                                  ),
                                  child: SizedBox(
                                    height: labelHeight,
                                    child: Center(
                                      child: Text(
                                        name,
                                        textAlign: TextAlign.center,
                                        style: labelStyle,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: QuietIconButton(
                              key: ValueKey('recipe-remove-$name'),
                              tooltip: 'Remove $name',
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: const EdgeInsets.all(4),
                              onPressed: enabled
                                  ? () {
                                      setState(() => _pickerOpen = false);
                                      unawaited(c.removeRecipe(name));
                                    }
                                  : null,
                              icon: const Icon(Icons.close, size: 15),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: math.min(
                168 * MediaQuery.textScalerOf(context).scale(1),
                constraints.maxWidth,
              ),
              child: OutlinedButton.icon(
                key: const ValueKey('recipe-workers-picker'),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
                onPressed: enabled ? _openRecipePicker : null,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add recipe'),
              ),
            ),
          ),
          Divider(height: 20, color: p.divider),
        ],
      );
    },
  );

  Widget _recipePicker(BuildContext context) {
    final c = widget.controller;
    if (!widget.checklist) return _recipeChoices(context);
    return FutureBuilder<Map<String, List<RecipeWorkerLeaf>>>(
      future: c.checklistCandidates,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text('Could not load gathering recipes.');
        }
        return _recipeChoices(context, candidates: snapshot.data);
      },
    );
  }

  Widget _recipeChoices(
    BuildContext context, {
    Map<String, List<RecipeWorkerLeaf>>? candidates,
  }) {
    final c = widget.controller;
    final selected = c.targets.toSet();
    final choices = (c.catalog?.targets ?? <String>[])
        .where(
          (name) =>
              (!selected.contains(name) || name == _editingRecipe) &&
              name.toLowerCase().contains(_recipeQuery.toLowerCase()) &&
              (!widget.checklist || candidates?[name]?.any(_isManual) == true),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            key: _recipeSearchAnchor,
            child: TextField(
              key: const ValueKey('recipe-workers-recipe-search'),
              controller: _recipeSearchText,
              decoration: InputDecoration(
                hintText: 'Find a recipe',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MapSearchClear(
                      controller: _recipeSearchText,
                      onClear: () {
                        _recipeSearchText.clear();
                        setState(() => _recipeQuery = '');
                      },
                    ),
                    QuietIconButton(
                      tooltip: 'Close recipe choices',
                      onPressed: () => setState(() => _pickerOpen = false),
                      icon: const Icon(Icons.expand_less),
                    ),
                  ],
                ),
              ),
              onChanged: (v) => setState(() => _recipeQuery = v),
            ),
          ),
          if (widget.checklist && candidates == null)
            const LinearProgressIndicator(minHeight: 2)
          else if (widget.checklist && choices.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No matching recipes with gathering tasks.'),
            )
          else
            SizedBox(
              height: math.min(
                240,
                choices.length *
                    64.0 *
                    MediaQuery.textScalerOf(context).scale(1),
              ),
              child: ListView.builder(
                key: const ValueKey('recipe-workers-inline-recipes'),
                primary: false,
                itemCount: choices.length,
                itemBuilder: (context, index) {
                  final name = choices[index];
                  return ListTile(
                    leading: widget.artwork(name, 32),
                    title: Text(name),
                    onTap: c.busy || _pendingBudget
                        ? null
                        : () {
                            final oldName = _editingRecipe;
                            setState(() => _pickerOpen = false);
                            unawaited(
                              oldName == null
                                  ? c.addRecipe(name)
                                  : c.replaceRecipe(oldName, name),
                            );
                          },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, RecipeWorkerGroup group) {
    final p = context.mapChrome;
    final collapsed = _collapsedGroups.contains(group.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            expanded: !collapsed,
            child: InkWell(
              key: ValueKey('recipe-group-${group.id}'),
              onTap: () => setState(() {
                if (!_collapsedGroups.remove(group.id)) {
                  _collapsedGroups.add(group.id);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    if (group.id.startsWith('recipe:'))
                      widget.artwork(group.title, 40)
                    else
                      Icon(
                        group.id == 'shared'
                            ? Icons.layers_outlined
                            : Icons.add,
                        size: 21,
                        color: p.accent,
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        group.title,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (group.id == 'shared')
                      Flexible(
                        child: Wrap(
                          spacing: 3,
                          runSpacing: 3,
                          children: [
                            for (final name in group.recipes)
                              AppTooltip(
                                message: name,
                                child: widget.artwork(name, 23),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(
                      '${group.demands.length}',
                      style: TextStyle(color: p.muted, fontSize: 14),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      collapsed ? Icons.chevron_right : Icons.expand_more,
                      color: p.muted,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, color: p.divider),
          if (!collapsed) ...[
            const SizedBox(height: 8),
            for (final demand in group.demands)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _workerRow(context, demand),
              ),
          ],
        ],
      ),
    );
  }

  Widget _gatherRow(BuildContext context, RecipeWorkerLeaf leaf) {
    final c = widget.controller, p = context.mapChrome;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _frame(
        context,
        child: Row(
          children: [
            _bay(context, leaf.name),
            Checkbox(
              value: c.checkedItems.contains(leaf.name),
              onChanged: (_) => c.toggle(leaf.name),
            ),
            Expanded(
              child: Text(
                leaf.name,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
            ),
            if (_gardenNotes.containsKey(leaf.name))
              QuietIconButton(
                tooltip: 'Plant in garden',
                approvedHover: true,
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(leaf.name),
                    content: Text(_gardenNotes[leaf.name]!),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
                icon: Image.asset(
                  'assets/app/gardening-reference.png',
                  width: 23,
                  height: 23,
                ),
              ),
            QuietIconButton(
              tooltip: widget.hasSpot?.call(leaf.name) == true
                  ? 'Show gathering spot'
                  : 'No mapped spot',
              onPressed: widget.hasSpot?.call(leaf.name) == true
                  ? () => widget.onSpot?.call(leaf.name)
                  : null,
              icon: const Icon(Icons.location_on_outlined, size: 20),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nodeRow(BuildContext context, BdoWorkerNode node) {
    final c = widget.controller;
    final p = context.mapChrome;
    final primaryOutputs = node.outputs
        .where((o) => o.isPrimary)
        .map((o) => o.name)
        .join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _frame(
        context,
        leadingWidth: null,
        child: Row(
          children: [
            Checkbox(
              key: ValueKey('recipe-invest-${node.id}'),
              value: c.investedNodeIds.contains(node.id),
              onChanged: (_) => c.toggleInvested(node.id),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      primaryOutputs.isEmpty ? node.nodeType : primaryOutputs,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              '${node.contributionPoints} CP',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
            if (widget.onNode != null)
              QuietIconButton(
                tooltip: 'Show node',
                onPressed: () => widget.onNode!(node.id),
                icon: const Icon(Icons.location_on_outlined, size: 20),
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  Widget _workerRow(BuildContext context, BdoWorkerRecipeDemand demand) {
    final c = widget.controller, p = context.mapChrome;
    final grouped = demand.resourceUnits.length > 1;
    final available = c.available(demand.id);
    final choices = c.materialChoices(demand);
    final open = !_collapsedMaterials.contains(demand.id);
    final title = Row(
      children: [
        _bay(context, choices.firstOrNull?.resource.name ?? demand.name),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  demand.name,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                if (available == 0 || !grouped)
                  Text(
                    available == 0
                        ? 'No baseline data'
                        : '$available nodes available',
                    style: TextStyle(fontSize: 14, color: p.muted),
                  ),
              ],
            ),
          ),
        ),
        if (choices.isNotEmpty)
          Icon(
            open ? Icons.expand_more : Icons.chevron_right,
            size: 18,
            color: p.muted,
          ),
        const SizedBox(width: 4),
      ],
    );
    final header = choices.isEmpty
        ? _sourceLink(demand, null, title, enabled: available > 0)
        : Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              key: ValueKey('recipe-material-group-${demand.id}'),
              onTap: () => setState(() {
                if (!_collapsedMaterials.remove(demand.id)) {
                  _collapsedMaterials.add(demand.id);
                }
              }),
              child: title,
            ),
          );
    return _DeniedCard(
      attempt: _denied[demand.id] ?? 0,
      child: ResourceMapPill(
        highlightAsUnit: false,
        leadingWidth: grouped ? null : 52,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: _materialLine(
                context,
                header,
                _nodeControls(context, demand),
              ),
            ),
            if (open || choices.isEmpty) _sourceDetails(context, demand, null),
            if (open && choices.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 5, 5),
                child: Column(
                  children: [
                    Divider(height: 1, color: p.divider),
                    for (final (resource: r, :label) in choices) ...[
                      _materialLine(
                        context,
                        _sourceLink(
                          demand,
                          r,
                          Row(
                            children: [
                              ExcludeSemantics(
                                child: widget.artwork(r.name, 36),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: p.text,
                                    decoration: widget.onNode == null
                                        ? null
                                        : TextDecoration.underline,
                                    decorationStyle: TextDecorationStyle.dotted,
                                    decorationColor: p.muted.withValues(
                                      alpha: .55,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          label: label,
                        ),
                        _nodeControls(
                          context,
                          demand,
                          resource: r,
                          label: label,
                        ),
                      ),
                      _sourceDetails(context, demand, r),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _visitSource(
    BdoWorkerRecipeDemand demand,
    BdoResourceDefinition? resource, {
    String? nodeId,
  }) {
    final id = widget.controller.visitSource(
      demand.id,
      resource?.id,
      mapCenter: BdoResourceMap.visibleCenterOf(context),
      nodeId: nodeId,
    );
    if (id != null) widget.onNode?.call(id);
  }

  Widget _sourceLink(
    BdoWorkerRecipeDemand demand,
    BdoResourceDefinition? resource,
    Widget child, {
    bool enabled = true,
    bool count = false,
    String? label,
  }) {
    if (!enabled || widget.onNode == null) return child;
    final id = resource?.id, name = label ?? resource?.name ?? demand.name;
    final open = widget.controller.sourcePreview(demand.id, id) != null;
    return Semantics(
      button: true,
      expanded: open,
      label: '$name worker locations',
      child: InkWell(
        key: ValueKey(
          'worker-source-${count ? 'count' : 'label'}-${demand.id}/$id',
        ),
        borderRadius: BorderRadius.circular(4),
        onTap: open
            ? () => widget.controller.closeSourcePreview(demand.id, id)
            : () => _visitSource(demand, resource),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 42),
          child: Align(
            alignment: count ? Alignment.center : Alignment.centerLeft,
            widthFactor: 1,
            child: count
                ? child
                : Row(
                    children: [
                      Expanded(child: child),
                      Icon(
                        open ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                        color: context.mapChrome.muted,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _sourceDetails(
    BuildContext context,
    BdoWorkerRecipeDemand demand,
    BdoResourceDefinition? resource,
  ) {
    final c = widget.controller;
    final preview = c.sourcePreview(demand.id, resource?.id);
    if (preview == null || widget.onNode == null) {
      return const SizedBox.shrink();
    }
    final p = context.mapChrome;
    Widget position(int number) => Text(
      '$number/${preview.total}',
      semanticsLabel: 'Node $number of ${preview.total}',
      maxLines: 1,
      style: TextStyle(color: p.muted, fontSize: 14),
    );
    Widget siteRow(BdoWorkerNode site, {Widget? trailing}) => _sourceSite(
      context,
      site,
      () => _visitSource(demand, resource, nodeId: site.id),
      selected: preview.focused && site.id == preview.node.id,
      trailing: trailing,
    );

    final controls = [
      if (preview.total > 1) ...[
        Semantics(
          button: true,
          expanded: preview.expanded,
          label: 'Worker node list',
          child: InkWell(
            key: const ValueKey('recipe-worker-source-list'),
            onTap: () => c.toggleSourceList(demand.id, resource?.id),
            borderRadius: BorderRadius.circular(4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 38, minHeight: 42),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!preview.expanded) position(preview.number),
                  Icon(
                    preview.expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: p.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        QuietIconButton(
          key: const ValueKey('recipe-worker-next-source'),
          tooltip: 'Next worker node',
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(38, 42)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          padding: EdgeInsets.zero,
          onPressed: () => _visitSource(demand, resource),
          icon: const Icon(Icons.chevron_right, size: 18),
        ),
      ],
    ];
    return Container(
      key: ValueKey('recipe-worker-sources-${demand.id}/${resource?.id}'),
      margin: const EdgeInsets.fromLTRB(2, 2, 4, 5),
      padding: const EdgeInsetsDirectional.fromSTEB(2, 0, 2, 0),
      decoration: BoxDecoration(
        color: p.accent.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(5),
      ),
      child: preview.expanded && preview.total > 1
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, site) in preview.sites.indexed)
                        siteRow(site, trailing: position(index + 1)),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                Column(mainAxisSize: MainAxisSize.min, children: controls),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: siteRow(
                    preview.node,
                    trailing: preview.total == 1 ? position(1) : null,
                  ),
                ),
                ...controls,
              ],
            ),
    );
  }

  Widget _sourceSite(
    BuildContext context,
    BdoWorkerNode node,
    VoidCallback onTap, {
    required bool selected,
    Widget? trailing,
  }) {
    final p = context.mapChrome;
    final radius = BorderRadius.circular(4);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('recipe-worker-focus-${node.id}'),
        onTap: onTap,
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? p.accent.withValues(alpha: .15) : null,
            borderRadius: radius,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 42),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 22,
                  margin: const EdgeInsetsDirectional.only(end: 3),
                  decoration: BoxDecoration(
                    color: selected ? p.accent : null,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                BdoNodeTypeImage(
                  sourceIconType:
                      node.supportedSourceIconType ??
                      bdoWorkerActivitySourceIconType(node.activity),
                  size: 30,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    node.siteName,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (trailing != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, end: 6),
                    child: trailing,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _materialLine(BuildContext context, Widget label, Widget controls) =>
      LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              220 * MediaQuery.textScalerOf(context).scale(1)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                Align(alignment: Alignment.centerRight, child: controls),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: label),
              controls,
            ],
          );
        },
      );

  Widget _nodeControls(
    BuildContext context,
    BdoWorkerRecipeDemand demand, {
    BdoResourceDefinition? resource,
    String? label,
  }) {
    final c = widget.controller, p = context.mapChrome;
    final id = demand.id, r = resource?.id;
    final name = label ?? resource?.name ?? demand.name;
    final scope = r == null ? id : '$id/$r';
    final selected = c.selected(id, resourceId: r),
        available = c.available(id, resourceId: r);
    final canAdd = c.canAdd(id, resourceId: r);
    final grouped = demand.resourceUnits.length > 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        QuietIconButton(
          key: ValueKey('recipe-workers-minus-$scope'),
          tooltip: 'Remove $name node',
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(34, 42)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          padding: EdgeInsets.zero,
          onPressed: !_pendingBudget && c.canRemove(id, resourceId: r)
              ? () => unawaited(c.adjust(id, add: false, resourceId: r))
              : null,
          icon: const Icon(Icons.remove, size: 20),
        ),
        _sourceLink(
          demand,
          resource,
          Semantics(
            label: '$selected of $available $name nodes selected',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth:
                    (grouped ? 36 : 26) *
                    MediaQuery.textScalerOf(context).scale(1),
              ),
              child: Text.rich(
                TextSpan(
                  text: '$selected',
                  children: [
                    if (grouped)
                      TextSpan(
                        text: ' / $available',
                        style: TextStyle(
                          color: p.muted,
                          fontSize: 14,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                  ],
                ),
                textAlign: TextAlign.center,
                key: ValueKey('recipe-workers-count-$scope'),
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
            ),
          ),
          count: true,
          label: label,
          enabled: available > 0,
        ),
        GestureDetector(
          onTap: !_pendingBudget && !c.busy && !canAdd && selected < available
              ? () => _deny(id)
              : null,
          child: QuietIconButton(
            key: ValueKey('recipe-workers-plus-$scope'),
            tooltip: canAdd
                ? 'Add $name node'
                : selected == available
                ? 'All available nodes selected'
                : 'Not enough CP for another node',
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(34, 42)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            padding: EdgeInsets.zero,
            onPressed: !_pendingBudget && canAdd
                ? () => unawaited(c.adjust(id, add: true, resourceId: r))
                : null,
            icon: const Icon(Icons.add, size: 20),
          ),
        ),
      ],
    );
  }

  Widget _cpField(
    BuildContext context,
    String label,
    Widget value,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(
        context,
      ).style.copyWith(fontSize: 14, color: context.mapChrome.muted);
      final measure = TextPainter(
        text: TextSpan(text: 'CP budget', style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: constraints.maxWidth);
      final labelHeight = measure.height;
      measure.dispose();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: labelHeight,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: AppTooltip(
                message: label == 'CP budget'
                    ? 'CP for production nodes and their connections. Worker lodging is separate in Worker settings.'
                    : 'CP remaining after these nodes and connections.',
                child: Text(label, style: style),
              ),
            ),
          ),
          SizedBox(
            key: ValueKey('recipe-workers-cp-field-$label'),
            height: 38 * MediaQuery.textScalerOf(context).scale(1),
            child: Align(alignment: Alignment.centerLeft, child: value),
          ),
        ],
      );
    },
  );
  Widget _frame(
    BuildContext context, {
    required Widget child,
    double? leadingWidth = 52,
  }) => ResourceMapPill(leadingWidth: leadingWidth, child: child);

  Widget _bay(BuildContext context, String name) {
    return Container(
      width: 52,
      constraints: const BoxConstraints(minHeight: 58),
      alignment: Alignment.center,
      child: widget.artwork(name, 44),
    );
  }
}

const _gardenNotes = {
  'Amanita Mushroom': 'Plant Amanita Mushroom Hypha in a fenced garden.',
  'Ancient Mushroom': 'Plant Ancient Mushroom Hypha in a fenced garden.',
  'Bluffer Mushroom': 'Plant Bluffer Mushroom Hypha in a fenced garden.',
  'Hump Mushroom': 'Plant Hump Mushroom Hypha in a fenced garden.',
  'Truffle Mushroom':
      'Plant Truffle Mushroom Hypha in a fenced garden. Harvest only; this crop cannot be bred for more hypha.',
};

class _DeniedCard extends StatelessWidget {
  const _DeniedCard({required this.attempt, required this.child});
  final int attempt;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(attempt),
    tween: Tween(begin: attempt == 0 ? 0 : 1, end: 0),
    duration: const Duration(milliseconds: 360),
    child: child,
    builder: (context, value, child) => Transform.translate(
      offset: Offset(
        MediaQuery.disableAnimationsOf(context)
            ? 0
            : math.sin(value * math.pi * 6) * value * 3,
        0,
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.mapChrome.error.withValues(alpha: value),
            width: 1.5,
          ),
        ),
        child: child,
      ),
    ),
  );
}
