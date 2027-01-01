import 'dart:async';
import 'dart:math' as math;

import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_number_input/bdo_number_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/formatting/planner_formatters.dart';
import '../../visual/components/studio_finish.dart' show studioTrial;
import '../shared/npc_source_marker.dart';
import '../shared/shared_silver_amount.dart';
import 'recipe_worker_adjustment.dart';
import 'recipe_worker_catalog.dart';
import 'recipe_worker_controller.dart';
import 'recipe_worker_preview.dart';
import 'recipe_worker_walk.dart';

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
    this.planRail = false,
    this.separateSidebar = false,
    super.key,
  });
  final bool planRail, separateSidebar;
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
  late int _lastBudget = widget.controller.budget;
  bool _pickerOpen = false, _investedOpen = false;
  bool _recipesExpanded = false;
  bool? _npcExpanded;
  double _workerOffset = 0;
  String _recipeQuery = '';
  final _recipeSearchText = TextEditingController();
  late final _itemSearchText = TextEditingController(
    text: widget.controller.itemQuery,
  );
  String? _editingRecipe;
  final _collapsedGroups = <String>{};
  final _materialOpen = <String, bool>{};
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
    if (widget.planRail) {
      _recipesExpanded = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.controller.load());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _advanceGuard?.cancel();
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
  Widget build(BuildContext context) => LayoutBuilder(builder: _panel);

  Widget _panel(BuildContext context, BoxConstraints bounds) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      if (_lastBudget != c.budget) {
        _debounce?.cancel();
        _pendingBudget = false;
        _lastBudget = c.budget;
        if (parseWholeQuantity(_budget.text) != c.budget) {
          _budget.text = formatQuantity(c.budget.toDouble());
        }
      }
      if (widget.planRail) return _planSidebar(context);
      final p = context.mapChrome;
      final page = widget.checklist ? RecipeWorkerPage.recipe : c.page;
      final purchases = {
        if (!widget.checklist && page == RecipeWorkerPage.recipe)
          for (final leaf in c.leaves)
            if (leaf.vendor) leaf.name,
      };
      final showPurchases =
          purchases.isNotEmpty && (_npcExpanded ?? c.demands.isEmpty);
      final walk =
          widget.separateSidebar ||
              widget.checklist ||
              page != RecipeWorkerPage.recipe ||
              widget.onNode == null
          ? null
          : c.walkNode;
      // On short screens keep the tour controls in reach while long names
      // wrap. The budget and recipe actions remain available in the list.
      final compactWalk =
          walk != null &&
          bounds.maxHeight < 360 * MediaQuery.textScalerOf(context).scale(1);
      final scrollControls =
          compactWalk ||
          (!widget.checklist &&
              c.lodging != null &&
              page == RecipeWorkerPage.recipe &&
              bounds.maxHeight <
                  310 * MediaQuery.textScalerOf(context).scale(1));
      final controls = _planControls(
        context,
        page,
        purchases.length,
        showPurchases,
        showFocus: !compactWalk,
      );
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
            if (!scrollControls)
              controls
            else if (c.focusLabel case final label? when compactWalk)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _clearFocus(context, label),
              ),
            if (walk != null) _walkControls(context, walk),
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
                  if (scrollControls) ...[controls, const SizedBox(height: 6)],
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
                                  child: Builder(
                                    builder: (context) => _itemWithShop(
                                      r.name,
                                      Text(
                                        r.name,
                                        style: TextStyle(
                                          color: p.text,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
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
                    if (showPurchases) _npcList(context, purchases),
                    for (final group in c.groups) _group(context, group),
                  ],
                  if (page == RecipeWorkerPage.recipe &&
                      !c.busy &&
                      (widget.checklist
                          ? manual.isEmpty && !_pickerOpen && c.error == null
                          : c.targets.isNotEmpty &&
                                c.demands.isEmpty &&
                                !showPurchases))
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

  void _commitBudget() {
    if (!mounted || !_pendingBudget) return;
    _debounce?.cancel();
    final value = parseWholeQuantity(_budget.text);
    setState(() => _pendingBudget = false);
    if (value == null || value < 0 || value > 999999) {
      _budget.text = formatQuantity(widget.controller.budget.toDouble());
      return;
    }
    unawaited(widget.controller.setBudget(value));
  }

  Widget _budgetInput(BuildContext context, TextStyle numberStyle) {
    final p = context.mapChrome;
    return TextField(
      key: const ValueKey('recipe-workers-budget'),
      controller: _budget,
      textAlign:
          widget.hosted && widget.controller.page == RecipeWorkerPage.recipe
          ? TextAlign.end
          : TextAlign.start,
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
        widget.controller.clearAdjustment();
        _debounce?.cancel();
        setState(() => _pendingBudget = true);
        final value = parseWholeQuantity(text);
        if (value != null && value >= 0 && value <= 999999) {
          _debounce = Timer(const Duration(milliseconds: 300), _commitBudget);
        }
      },
      onSubmitted: (_) => _commitBudget(),
      onTapOutside: (_) {
        FocusScope.of(context).unfocus();
        _commitBudget();
      },
    );
  }

  String _walkProgress(RecipeWorkerController c) {
    if (c.walkCount == 0) return '0 nodes';
    final left = c.walkRemaining;
    return left == 0 ? 'All checked' : '$left left';
  }

  Widget _planSidebar(BuildContext context) {
    final c = widget.controller, p = context.mapChrome;
    final enabled = !c.busy && !_pendingBudget;
    final guide = c.walkNode;
    final ready = enabled && c.walkCount > 0;
    final style = Theme.of(context).textTheme.labelLarge!.copyWith(
      color: p.text,
      fontSize: 16,
      fontWeight: FontWeight.w600,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (guide != null)
          _walkControls(context, guide)
        else if (c.demands.isNotEmpty)
          ResourceMapPill(
            child: TextButton(
              key: const ValueKey('recipe-walk-start'),
              style: TextButton.styleFrom(
                foregroundColor: p.text,
                iconColor: p.accent,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: style,
              ),
              onPressed: !ready
                  ? null
                  : () {
                      if (c.page != RecipeWorkerPage.recipe) c.back();
                      _stepWalk(1);
                    },
              child: Row(
                children: [
                  const Icon(Icons.route_outlined, size: 21),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Node guide'),
                        if (enabled)
                          Text(
                            _walkProgress(c),
                            style: style.copyWith(color: p.muted, fontSize: 14),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 20),
                ],
              ),
            ),
          ),
        if (c.demands.isNotEmpty) const SizedBox(height: 12),
        if (c.targets.isNotEmpty || _pickerOpen)
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  expanded: _recipesExpanded || _pickerOpen,
                  child: InkWell(
                    key: const ValueKey('recipe-workers-summary'),
                    onTap: _toggleRecipes,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text('Planned recipes', style: style),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _recipesExpanded || _pickerOpen
                                ? Icons.expand_less
                                : Icons.expand_more,
                            color: p.muted,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              QuietIconButton(
                key: const ValueKey('recipe-workers-picker'),
                tooltip: _pickerOpen ? 'Close recipe choices' : 'Add recipe',
                onPressed: enabled && c.catalog != null
                    ? _openRecipePicker
                    : null,
                icon: Icon(
                  _pickerOpen ? Icons.close : Icons.add,
                  color: p.accent,
                  size: 22,
                ),
              ),
            ],
          ),
        if (_pickerOpen)
          _recipePicker(context)
        else if (c.targets.isNotEmpty && _recipesExpanded)
          _expandedRecipes(context)
        else if (c.targets.isEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('recipe-workers-picker'),
              onPressed: enabled && c.catalog != null
                  ? _openRecipePicker
                  : null,
              icon: const Icon(Icons.add),
              label: const Text('Add recipe'),
            ),
          ),
        const SizedBox(height: 8),
        ValueListenableBuilder(
          valueListenable: c.adjustment,
          builder: (context, change, _) => _sideBudget(context, change),
        ),
      ],
    );
  }

  Widget _sideBudget(BuildContext context, RecipeWorkerAdjustment? change) {
    final c = widget.controller, p = context.mapChrome;
    final plan = c.plan;
    final pending = c.busy || _pendingBudget;
    final left = plan?.remaining ?? c.budget;
    final style = TextStyle(
      fontWeight: FontWeight.w600,
      fontSize: 16,
      color: p.text,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 0, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text('CP budget', style: style)),
                SizedBox(
                  width:
                      64 *
                      MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.8),
                  child: _budgetInput(context, style.copyWith(fontSize: 19)),
                ),
                const SizedBox(width: 6),
                QuietIconButton(
                  key: const ValueKey('resource-map-worker-settings'),
                  tooltip: 'Worker settings',
                  onPressed: widget.onSetup,
                  icon: Icon(Icons.settings_outlined, size: 19, color: p.muted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _costLine(
              context,
              'nodes',
              Icons.route_outlined,
              'Nodes',
              pending ? '…' : '${plan?.nodeCp ?? 0}',
              pending ? null : () => c.showPage(RecipeWorkerPage.nodes),
              change?.nodeDelta,
            ),
            if (c.lodging != null &&
                plan != null &&
                (plan.paths.isNotEmpty || change != null))
              _costLine(
                context,
                'lodging',
                null,
                'Lodging',
                pending ? '…' : '${plan.lodgingCp}',
                pending
                    ? null
                    : () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            _LodgingBreakdown(plan: plan, lodging: c.lodging!),
                      ),
                change?.lodgingDelta,
              ),
            Divider(height: 13, color: p.divider),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              children: [
                Text(
                  pending
                      ? '… CP'
                      : change != null
                      ? '$left → ${change.remaining} CP left'
                      : left < 0
                      ? '${-left} CP over'
                      : '$left CP left',
                  key: const ValueKey('recipe-workers-remaining'),
                  style: style.copyWith(
                    color: (change?.remaining ?? left) < 0
                        ? p.error
                        : change == null
                        ? p.text
                        : p.accent,
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('recipe-workers-auto'),
                  style: TextButton.styleFrom(
                    backgroundColor: p.accent.withValues(alpha: .1),
                    foregroundColor: p.text,
                    iconColor: p.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: pending || c.targets.isEmpty
                      ? null
                      : () => unawaited(c.reset()),
                  icon: const Icon(Icons.restart_alt, size: 20),
                  label: const Text('Auto'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _costLine(
    BuildContext context,
    String key,
    IconData? icon,
    String label,
    String amount,
    VoidCallback? onTap,
    int? delta,
  ) {
    final p = context.mapChrome;
    final style = TextStyle(
      fontSize: 16,
      color: p.text,
      fontWeight: FontWeight.w600,
    );
    return InkWell(
      key: ValueKey('recipe-workers-$key'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Row(
          children: [
            if (icon != null)
              Icon(icon, size: 20, color: p.accent)
            else
              const HouseUseIcon(typeId: 1, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text(label, style: style),
                  Text.rich(
                    TextSpan(
                      text: '$amount CP',
                      children: [
                        if (delta != null && delta != 0)
                          TextSpan(
                            text: '  ${RecipeWorkerAdjustment.signed(delta)}',
                            style: style.copyWith(
                              color: delta > 0 ? p.warning : p.error,
                            ),
                          ),
                      ],
                    ),
                    style: style,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: p.accent, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _planControls(
    BuildContext context,
    RecipeWorkerPage page,
    int npcCount,
    bool showPurchases, {
    required bool showFocus,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final c = widget.controller, p = context.mapChrome;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final hasRecipes = page == RecipeWorkerPage.recipe;
      final plan = c.plan;
      final lodging = c.lodging;
      final includeLodging =
          lodging != null && plan != null && plan.paths.isNotEmpty;
      if (widget.separateSidebar && !hasRecipes) {
        final label = c.focusLabel;
        return label == null
            ? const SizedBox.shrink()
            : Align(
                alignment: AlignmentDirectional.centerStart,
                child: _clearFocus(context, label),
              );
      }
      if (hasRecipes && widget.separateSidebar) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan != null && !c.busy && !_pendingBudget)
              _lodgingWarning(context, plan),
            _planActions(
              context,
              npcCount: npcCount,
              showPurchases: showPurchases,
              showFocus: showFocus,
            ),
          ],
        );
      }
      final count = includeLodging ? 3 : 2;
      const recipeWidth = 76.0, gap = 12.0;
      final inlineRecipes =
          hasRecipes &&
          constraints.maxWidth >= count * (68 * scale + gap) + recipeWidth;
      final width = math.min(
        94 * scale,
        (constraints.maxWidth -
                (count - 1) * gap -
                (inlineRecipes ? recipeWidth + gap : 0)) /
            count,
      );
      final pending = c.busy || _pendingBudget;
      final remaining = pending
          ? '…'
          : (plan?.remaining ?? c.budget).toString();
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
            _budgetInput(context, numberStyle),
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
                          style:
                              includeLodging && !pending && plan.remaining < 0
                              ? numberStyle.copyWith(color: p.error)
                              : numberStyle,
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
        if (includeLodging) ...[
          const SizedBox(width: gap),
          SizedBox(
            width: width,
            child: Semantics(
              button: true,
              label: pending
                  ? 'Calculating lodging'
                  : 'New lodging ${plan.lodgingCp} CP, view breakdown',
              child: InkWell(
                key: const ValueKey('recipe-workers-lodging'),
                borderRadius: BorderRadius.circular(8),
                onTap: pending
                    ? null
                    : () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            _LodgingBreakdown(plan: plan, lodging: lodging),
                      ),
                child: _cpField(
                  context,
                  'Lodging CP',
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const HouseUseIcon(typeId: 1, size: 20),
                        const SizedBox(width: 4),
                        Text(
                          pending ? '…' : '${plan.lodgingCp}',
                          style: numberStyle,
                        ),
                        Icon(Icons.chevron_right, size: 17, color: p.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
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
          if (includeLodging && !pending && hasRecipes)
            _lodgingWarning(context, plan),
          if (hasRecipes) ...[
            const SizedBox(height: 12),
            _planActions(
              context,
              npcCount: npcCount,
              showPurchases: showPurchases,
              showFocus: showFocus,
              recipePicker: inlineRecipes ? null : _recipeSummary(context),
            ),
          ] else if (c.focusLabel case final label?) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _clearFocus(context, label),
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

  Widget _planActions(
    BuildContext context, {
    required int npcCount,
    required bool showPurchases,
    required bool showFocus,
    Widget? recipePicker,
  }) {
    final c = widget.controller, p = context.mapChrome;
    final style = TextButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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
          if (!widget.separateSidebar)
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
          if (npcCount > 0)
            Semantics(
              expanded: showPurchases,
              child: TextButton(
                key: const ValueKey('recipe-workers-npc'),
                style: style.copyWith(
                  padding: WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 6),
                  ),
                  backgroundColor: showPurchases
                      ? WidgetStatePropertyAll(p.accent.withValues(alpha: .10))
                      : null,
                ),
                onPressed: () => _toggleNpc(!showPurchases),
                child: Semantics(
                  label:
                      'Buy from NPC, $npcCount ${npcCount == 1 ? 'ingredient' : 'ingredients'}, 0 CP',
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const NpcSourceMarker(),
                      const SizedBox(width: 5),
                      Text('$npcCount'),
                      Icon(
                        showPurchases ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (!widget.separateSidebar &&
              widget.onNode != null &&
              c.demands.isNotEmpty &&
              c.walkNode == null)
            AppTooltip(
              message: 'Node guide',
              child: TextButton(
                key: const ValueKey('recipe-walk-start'),
                style: style.copyWith(
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 4),
                  ),
                ),
                onPressed: c.walkCount == 0 || c.busy || _pendingBudget
                    ? null
                    : () => _stepWalk(1),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.route_outlined, size: 21),
                    Text(
                      c.busy || _pendingBudget ? '…' : _walkProgress(c),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          // Compact map sheets have no desktop Plan header.
          if (widget.onSetup != null)
            QuietIconButton(
              tooltip: 'Worker settings',
              onPressed: widget.onSetup,
              icon: const Icon(Icons.settings_outlined, size: 21),
            ),
          if (c.focusLabel case final label? when showFocus)
            _clearFocus(context, label),
        ],
      ),
    );
  }

  Widget _clearFocus(BuildContext context, String label) {
    final p = context.mapChrome, c = widget.controller;
    final title = c.walkCount == 0 ? '$label · 0 nodes' : label;
    return TextButton(
      key: const ValueKey('recipe-focus-clear'),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: p.accent.withValues(alpha: .13),
        foregroundColor: p.text,
        iconColor: p.accent,
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: c.clearFocus,
      child: Semantics(
        label: 'Showing $title. Show all routes',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.visibility_rounded, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.close, size: 18),
          ],
        ),
      ),
    );
  }

  // The next node reuses this checkbox immediately. Ignore an accidental
  // double-click until the next step settles, but never block Undo or arrows.
  Timer? _advanceGuard;
  void _markWalkNode(String id) {
    _advanceGuard = Timer(const Duration(milliseconds: 350), () {});
    final next = widget.controller.completeWalkNode(id);
    if (next != null) widget.onNode?.call(next);
  }

  void _stepWalk(int delta) {
    _advanceGuard?.cancel();
    final id = widget.controller.stepWalk(delta);
    if (id != null) widget.onNode?.call(id);
  }

  Widget _walkButton(
    String action,
    String hint,
    IconData icon,
    VoidCallback? onPressed,
  ) => QuietIconButton(
    key: ValueKey('recipe-walk-$action'),
    tooltip: hint,
    style: const ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(34, 40)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    padding: EdgeInsets.zero,
    color: context.mapChrome.accent,
    onPressed: onPressed,
    icon: Icon(icon, size: 21),
  );

  Widget _walkControls(BuildContext context, BdoWorkerNode node) {
    final c = widget.controller;
    final step = !c.busy && !_pendingBudget && c.walkCount > 1;
    final plot = workerFarmPlot(c.data!, node);
    final name = plot == null ? node.name : '${plot.label} · ${node.siteName}';
    final site = _sourceSite(
      context,
      node,
      () => widget.onNode?.call(node.id),
      key: const ValueKey('recipe-walk-recenter'),
      // Outside farming keep the full node name, including drying yard numbers.
      title: plot?.label ?? node.name,
      subtitle: plot == null ? null : node.siteName,
      item: plot?.item,
      showCp: true,
      workerTown: _workerTown(node),
      selected: true,
      trailing: AppTooltip(
        message: c.investedNodeIds.contains(node.id)
            ? 'Mark as not invested'
            : c.walkRemaining > 1
            ? 'Mark as invested and continue'
            : 'Mark as invested',
        child: Checkbox(
          key: const ValueKey('recipe-walk-invested'),
          visualDensity: VisualDensity.compact,
          semanticLabel: '$name invested',
          value: c.investedNodeIds.contains(node.id),
          onChanged: c.busy || _pendingBudget
              ? null
              : (checked) {
                  if (_advanceGuard?.isActive ?? false) return;
                  if (checked == true) {
                    _markWalkNode(node.id);
                  } else {
                    c.toggleInvested(node.id);
                  }
                },
        ),
      ),
    );
    // Anchor navigation above variable-height names. Keep the same slots
    // even when Undo appears or the progress text gains a second line.
    final controls = SizedBox(
      height: math.max(40.0, MediaQuery.textScalerOf(context).scale(36)),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: c.canUndoWalk
                ? _walkButton(
                    'undo',
                    'Undo',
                    Icons.undo,
                    c.busy || _pendingBudget
                        ? null
                        : () {
                            _advanceGuard?.cancel();
                            final id = c.undoWalk();
                            if (id != null) widget.onNode?.call(id);
                          },
                  )
                : null,
          ),
          _walkButton(
            'previous',
            'Previous planned node',
            Icons.chevron_left,
            step ? () => _stepWalk(-1) : null,
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${c.walkPosition}/${c.walkCount}',
                    semanticsLabel: 'Node ${c.walkPosition} of ${c.walkCount}',
                    style: TextStyle(
                      color: context.mapChrome.text,
                      fontSize: 14,
                    ),
                  ),
                  if (c.walkRemaining < c.walkCount)
                    Text(
                      _walkProgress(c),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.mapChrome.muted,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
          ),
          _walkButton(
            'next',
            'Next planned node',
            Icons.chevron_right,
            step ? () => _stepWalk(1) : null,
          ),
          _walkButton('close', 'Close node guide', Icons.close, c.endWalk),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ResourceMapPill(
        highlightAsUnit: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [controls, site],
        ),
      ),
    );
  }

  Widget _focusEye(
    String key,
    String label,
    bool selected,
    VoidCallback onPressed,
  ) {
    final p = context.mapChrome;
    return QuietIconButton(
      key: ValueKey('recipe-focus-$key'),
      tooltip: selected ? 'Show all routes' : 'Show only $label routes',
      isSelected: selected,
      style: IconButton.styleFrom(
        minimumSize: const Size(34, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: selected ? p.accent : p.muted,
        backgroundColor: selected ? p.accent.withValues(alpha: .14) : null,
      ),
      padding: EdgeInsets.zero,
      onPressed: widget.controller.busy || _pendingBudget ? null : onPressed,
      icon: Icon(
        selected ? Icons.visibility_rounded : Icons.visibility_outlined,
        size: 19,
      ),
    );
  }

  Widget _groupEye(RecipeWorkerGroup group, {bool shelf = false}) => _focusEye(
    '${shelf ? 'shelf' : 'group'}-${group.id}',
    group.title,
    widget.controller.isGroupFocused(group),
    () => widget.controller.toggleGroupFocus(group),
  );

  void _toggleNpc(bool open) {
    final scroll = _scrolls[RecipeWorkerPage.recipe.name];
    if (open) {
      _workerOffset = scroll != null && scroll.hasClients ? scroll.offset : 0;
    }
    setState(() {
      _npcExpanded = open;
      if (open) {
        _recipesExpanded = false;
        _pickerOpen = false;
        _editingRecipe = null;
      }
    });
    _revealRecipeControls(offset: open ? 0 : _workerOffset);
  }

  String _shop(String name) {
    final c = widget.controller;
    final source = c.catalog!.sourceFor(name);
    final label = [
      source.vendor ?? source.role,
      source.location,
    ].whereType<String>().join(' · ');
    if (label.isNotEmpty) return label;
    // Common supplies are sold in many towns. Prefer a familiar shop type
    // over listing dozens of NPCs or implying a single town is required.
    final roles = {for (final npc in c.data!.vendorNpcsForItem(name)) npc.role};
    for (final role in const [
      'Food Vendor',
      'General Goods Vendor',
      'Material Vendor',
    ]) {
      if (roles.contains(role)) return role;
    }
    return roles.length == 1 ? roles.single : 'Other shops';
  }

  Widget _itemWithShop(String name, Widget label) {
    final catalog = widget.controller.catalog;
    if (catalog == null || catalog.sourceFor(name).npcPrice <= 0) return label;
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        label,
        NpcSourceMarker(vendorHint: _shop(name)),
      ],
    );
  }

  Widget _npcList(BuildContext context, Set<String> names) {
    final p = context.mapChrome;
    final byShop = <String, List<String>>{};
    for (final name in names) {
      (byShop[_shop(name)] ??= []).add(name);
    }
    return Padding(
      key: const ValueKey('recipe-workers-npc-list'),
      padding: const EdgeInsets.only(bottom: 10),
      child: ResourceMapPill(
        highlightAsUnit: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Text(
                  'Buy from NPC · 0 CP',
                  style: TextStyle(
                    color: p.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final shop in byShop.entries) ...[
                Divider(height: 1, color: p.divider),
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    shop.key,
                    style: TextStyle(
                      color: p.accent,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final name in shop.value) _npcRow(context, name),
                const SizedBox(height: 5),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _npcRow(BuildContext context, String name) {
    final p = context.mapChrome;
    final source = widget.controller.catalog!.sourceFor(name);
    return Padding(
      key: ValueKey('recipe-workers-npc-$name'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          ExcludeSemantics(child: widget.artwork(name, 36)),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (source.npcPrice > 0)
                  SharedSilverAmount(
                    value: source.npcPrice,
                    suffix: ' each',
                    style: TextStyle(color: p.text, fontSize: 14),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebarRecipe(BuildContext context, String name, bool enabled) {
    final c = widget.controller, p = context.mapChrome;
    final group = c.groupForRecipe(name);
    final selected = group != null && c.isGroupFocused(group);
    final label = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: Row(
        children: [
          widget.artwork(name, 32),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                color: selected ? p.accent : p.text,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (group != null) ...[
            const SizedBox(width: 3),
            Icon(
              selected ? Icons.visibility_rounded : Icons.visibility_outlined,
              size: 19,
              color: selected ? p.accent : p.muted,
            ),
          ],
        ],
      ),
    );
    if (group == null) return label;
    return AppTooltip(
      message: selected ? 'Show all routes' : 'Show only $name routes',
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          key: ValueKey('recipe-focus-shelf-${group.id}'),
          onTap: enabled ? () => c.toggleGroupFocus(group) : null,
          child: label,
        ),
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
              leadingWidth: widget.planRail ? 40 : 52,
              child: Row(
                key: ValueKey('recipe-shelf-$name'),
                children: [
                  if (widget.planRail)
                    Expanded(child: _sidebarRecipe(context, name, enabled))
                  else ...[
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
                    if (c.groupForRecipe(name) case final group?)
                      _groupEye(group, shelf: true),
                  ],
                  Padding(
                    padding: EdgeInsets.only(right: widget.planRail ? 0 : 4),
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
    final remaining = c.walkRemaining;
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
                        ? 'Invested ${c.walkCount - remaining}'
                        : 'To invest $remaining',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _revealRecipeControls({bool picker = false, double offset = 0}) {
    if (widget.checklist || widget.planRail && !picker) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final search = _recipeSearchAnchor.currentContext;
      if (picker && search != null) {
        unawaited(Scrollable.ensureVisible(search));
        return;
      }
      final scroll = _scrolls[RecipeWorkerPage.recipe.name];
      if (scroll != null && scroll.hasClients) {
        scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
      }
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
      if (widget.planRail && _pickerOpen) _recipesExpanded = true;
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
              autofocus: widget.planRail,
              decoration: InputDecoration(
                hintText: 'Find a recipe',
                isDense: widget.planRail ? true : null,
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
                    if (!widget.planRail)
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
          else if (widget.planRail && choices.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('No matches'),
            )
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
                    contentPadding: widget.planRail
                        ? const EdgeInsets.symmetric(horizontal: 4)
                        : null,
                    horizontalTitleGap: widget.planRail ? 6 : null,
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
                padding: const EdgeInsets.symmetric(vertical: 8),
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
                    _groupEye(group),
                    const SizedBox(width: 4),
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
            ResourceMapPill(
              highlightAsUnit: false,
              child: Column(
                children: [
                  for (final (index, demand) in group.demands.indexed) ...[
                    if (index > 0)
                      Divider(
                        height: 1,
                        indent: 8,
                        endIndent: 8,
                        color: p.divider,
                      ),
                    _workerRow(context, demand),
                  ],
                ],
              ),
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

  String? _workerTown(BdoWorkerNode node) {
    final controller = widget.controller;
    final root = controller.plan?.paths[node.id]?.rootNodeId;
    return controller.lodging?.townsByNodeId[root]?.name;
  }

  Widget _nodeRow(BuildContext context, BdoWorkerNode node) {
    final c = widget.controller;
    final p = context.mapChrome;
    final plot = workerFarmPlot(c.data!, node);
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
              semanticLabel: plot == null
                  ? '${node.name} invested'
                  : '${plot.label} · ${node.siteName} invested',
              value: c.investedNodeIds.contains(node.id),
              onChanged: (_) => c.toggleInvested(node.id),
            ),
            if (plot != null &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.4) ...[
              ExcludeSemantics(child: widget.artwork(plot.item, 32)),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plot?.label ?? node.name,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      plot == null
                          ? (primaryOutputs.isEmpty
                                ? node.nodeType
                                : primaryOutputs)
                          : node.siteName,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                    if (_workerTown(node) case final town?)
                      AppTooltip(
                        message: 'Worker from $town',
                        child: Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 15,
                              color: p.accent,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                town,
                                style: TextStyle(color: p.accent, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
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
    final available = c.available(demand.id);
    final choices = c.materialChoices(demand);
    // On a multi-recipe plan keep long alternatives one click away.
    // Always retain a deliberate choice after adding or removing targets.
    final open =
        _materialOpen[demand.id] ??
        (c.targets.length < 2 || choices.length < 4);
    final used = [
      if (!open)
        for (final choice in choices)
          if (c.selected(demand.id, resourceId: choice.resource.id) > 0) choice,
    ];
    final name = Text(
      demand.name,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: p.text,
      ),
    );
    final title = Row(
      children: [
        SizedBox(
          width: 52,
          height: 52,
          child: Center(
            child: widget.artwork(
              used.firstOrNull?.resource.name ??
                  choices.firstOrNull?.resource.name ??
                  demand.name,
              40,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                demand.id.startsWith('extra:')
                    ? _itemWithShop(demand.name, name)
                    : name,
                if (available == 0)
                  Text(
                    'No node data',
                    style: TextStyle(fontSize: 14, color: p.muted),
                  )
                else if (used.length == 1)
                  Text(
                    used.single.label,
                    style: TextStyle(fontSize: 14, color: p.muted),
                  )
                else if (used.length > 1)
                  AppTooltip(
                    message: used.map((choice) => choice.label).join(', '),
                    approvedHover: true,
                    child: Text(
                      '${used.first.label} +${used.length - 1}',
                      style: TextStyle(fontSize: 14, color: p.muted),
                    ),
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
                _materialOpen[demand.id] = !open;
              }),
              child: title,
            ),
          );
    return _DeniedCard(
      attempt: _denied[demand.id] ?? 0,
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
          // The total remains clickable when its alternatives are folded.
          _sourceDetails(context, demand, null),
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
                            ExcludeSemantics(child: widget.artwork(r.name, 36)),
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
                      _nodeControls(context, demand, resource: r, label: label),
                    ),
                    _sourceDetails(context, demand, r),
                  ],
                ],
              ),
            ),
        ],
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
    Widget siteRow(BdoWorkerNode site, {Widget? trailing}) {
      final plot = workerFarmPlot(c.data!, site);
      // Only show a crop where the farm name alone leaves a choice.
      final mixed = resource == null && demand.resourceUnits.length > 1;
      return _sourceSite(
        context,
        site,
        () => _visitSource(demand, resource, nodeId: site.id),
        item: mixed ? plot?.item : null,
        subtitle: plot != null && (mixed || plot.item != plot.label)
            ? plot.label
            : null,
        selected: preview.focused && site.id == preview.node.id,
        trailing: trailing,
      );
    }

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
          ? LayoutBuilder(
              builder: (context, bounds) {
                final sites = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, site) in preview.sites.indexed)
                      siteRow(site, trailing: position(index + 1)),
                  ],
                );
                if (bounds.maxWidth <
                    150 * MediaQuery.textScalerOf(context).scale(1)) {
                  return Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: controls,
                      ),
                      sites,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: sites),
                    const SizedBox(width: 2),
                    Column(mainAxisSize: MainAxisSize.min, children: controls),
                  ],
                );
              },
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
    Key? key,
    String? title,
    String? subtitle,
    String? item,
    bool showCp = false,
    String? workerTown,
    required bool selected,
    Widget? trailing,
  }) {
    final p = context.mapChrome;
    final radius = BorderRadius.circular(4);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: key ?? ValueKey('recipe-worker-focus-${node.id}'),
        onTap: onTap,
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: !selected
                ? null
                : showCp
                ? p.controlInset.withValues(alpha: p.materialOpacity * .65)
                : p.accent.withValues(alpha: .15),
            borderRadius: radius,
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final stacked =
                  trailing != null &&
                  bounds.maxWidth <
                      150 * MediaQuery.textScalerOf(context).scale(1);
              final icon = item != null
                  ? ExcludeSemantics(child: widget.artwork(item, 32))
                  : BdoNodeTypeImage(
                      sourceIconType:
                          node.supportedSourceIconType ??
                          bdoWorkerActivitySourceIconType(node.activity),
                      size: 30,
                    );
              final leading = <Widget>[
                Container(
                  width: 3,
                  height: 22,
                  margin: EdgeInsetsDirectional.only(
                    end: 3,
                    top: showCp && !stacked ? 9 : 0,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? p.accent : null,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(top: showCp && !stacked ? 5 : 0),
                  child: workerTown == null
                      ? icon
                      : AppTooltip(
                          message: 'Worker from $workerTown',
                          child: icon,
                        ),
                ),
                const SizedBox(width: 6),
              ];
              final name = Text(
                title ?? node.siteName,
                style: TextStyle(
                  color: p.text,
                  fontSize: showCp ? 15 : 16,
                  fontWeight: FontWeight.w600,
                ),
              );
              final titleBlock = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showCp)
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        name,
                        Text(
                          '${node.contributionPoints} CP',
                          style: TextStyle(
                            color: p.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  else
                    name,
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: TextStyle(color: p.text, fontSize: 14),
                    ),
                ],
              );
              final end = [
                if (trailing != null)
                  Padding(
                    padding: showCp
                        ? EdgeInsets.zero
                        : const EdgeInsetsDirectional.only(start: 4, end: 6),
                    child: trailing,
                  ),
              ];
              if (stacked) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [...leading, const Spacer(), ...end]),
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: titleBlock,
                      ),
                    ],
                  ),
                );
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 42),
                child: Row(
                  crossAxisAlignment: showCp
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    ...leading,
                    Expanded(
                      child: showCp
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: titleBlock,
                            )
                          : titleBlock,
                    ),
                    ...end,
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _materialLine(BuildContext context, Widget label, Widget controls) =>
      LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              272 * MediaQuery.textScalerOf(context).scale(1)) {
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

    Widget preview(bool add, QuietIconButton button) {
      if (!studioTrial) return button;
      return WorkerAdjustmentTrigger(
        key: ValueKey((scope, add)),
        controller: c,
        demand: demand,
        resourceId: r,
        add: add,
        child: button,
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _focusEye(
          'demand-$scope',
          name,
          c.isDemandFocused(id, r),
          () => c.toggleDemandFocus(id, r),
        ),
        preview(
          false,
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
        ),
        _sourceLink(
          demand,
          resource,
          AppTooltip(
            message: '$selected of $available $name nodes selected',
            excludeFromSemantics: true,
            approvedHover: true,
            child: Semantics(
              label: '$selected of $available $name nodes selected',
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: 42 * MediaQuery.textScalerOf(context).scale(1),
                ),
                child: Text.rich(
                  TextSpan(
                    text: '$selected',
                    children: [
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
          ),
          count: true,
          label: label,
          enabled: available > 0,
        ),
        GestureDetector(
          onTap: !_pendingBudget && !c.busy && !canAdd && selected < available
              ? () => _deny(id)
              : null,
          child: preview(
            true,
            QuietIconButton(
              key: ValueKey('recipe-workers-plus-$scope'),
              tooltip: canAdd
                  ? 'Add $name node'
                  : selected == available
                  ? 'All available nodes selected'
                  : c.lodging != null
                  ? 'No route fits the available CP and lodging'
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
        text: TextSpan(
          text: widget.controller.lodging == null ? 'CP budget' : 'Lodging CP',
          style: style,
        ),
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
                message: switch (label) {
                  'Lodging CP' =>
                    'New lodging and required houses, included in CP spent.',
                  'CP budget' when widget.controller.lodging != null =>
                    'CP for nodes, connections and new lodging.',
                  'CP budget' =>
                    'CP for production nodes and their connections. Worker lodging is separate in Worker settings.',
                  _ when widget.controller.lodging != null =>
                    'CP left after nodes, connections and new lodging.',
                  _ => 'CP remaining after these nodes and connections.',
                },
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

Widget _lodgingWarning(BuildContext context, BdoRecipeWorkerPlan plan) {
  final missing = plan.missingBeds, remaining = plan.remaining;
  if (missing == 0 && remaining >= 0) return const SizedBox.shrink();
  final reasons = [
    if (missing > 0) '$missing ${missing == 1 ? 'bed' : 'beds'} short',
    if (remaining < 0) '${-remaining} CP over',
  ];
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      "${reasons.join(' · ')}. Replan with Auto.",
      key: const ValueKey('recipe-workers-lodging-warning'),
      style: TextStyle(
        color: context.mapChrome.warning,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _LodgingBreakdown extends StatelessWidget {
  const _LodgingBreakdown({required this.plan, required this.lodging});
  final BdoRecipeWorkerPlan plan;
  final LodgingDataset lodging;

  @override
  Widget build(BuildContext context) {
    final p = context.mapChrome;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final towns = plan.lodgingByTown.values.toList()
      ..sort((a, b) {
        final short = b.capacityShortfall.compareTo(a.capacityShortfall);
        if (short != 0) return short;
        return lodging.townsByNodeId[a.townNodeId]!.name.compareTo(
          lodging.townsByNodeId[b.townNodeId]!.name,
        );
      });
    // Attribute each shared connection to the first path that needs it.
    final seen = <String>{};
    final nodeCp = <String, int>{};
    for (final path in plan.paths.values) {
      for (final id in path.orderedNodeIds) {
        if (!seen.add(id)) continue;
        final root = path.rootNodeId;
        nodeCp[root] = (nodeCp[root] ?? 0) + (plan.costs[id] ?? 0);
      }
    }
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 424 * scale.clamp(1, 1.4),
        child: ResourceMapGlassPane(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const HouseUseIcon(typeId: 1, size: 23),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'CP breakdown',
                        style: TextStyle(
                          color: p.text,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    QuietIconButton(
                      key: const ValueKey('recipe-workers-lodging-close'),
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, color: p.text, size: 21),
                    ),
                  ],
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          for (final label in [
                            'Nodes ${plan.nodeCp} CP',
                            'New lodging ${plan.lodgingCp} CP',
                          ])
                            Text(
                              label,
                              style: TextStyle(
                                color: p.accent,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      _lodgingWarning(context, plan),
                      for (final entry in towns)
                        _town(context, entry, nodeCp[entry.townNodeId] ?? 0),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _town(BuildContext context, LodgingPlan entry, int nodeCp) {
    final p = context.mapChrome;
    final town = lodging.townsByNodeId[entry.townNodeId]!;
    final workers = entry.requiredCapacity;
    final missing = entry.capacityShortfall;
    final newlyRequired = entry.newlyRequiredHouseIds.toSet();
    final houses = <LodgingHouse>[];
    // House IDs aren't guaranteed to be in purchase order.
    void addHouse(String? id) {
      if (id == null || !newlyRequired.remove(id)) return;
      final house = town.housesById[id]!;
      addHouse(house.prerequisiteHouseId);
      houses.add(house);
    }

    for (final id in entry.newlyRequiredHouseIds) {
      addHouse(id);
    }
    final muted = TextStyle(color: p.muted, fontSize: 14);
    final label = TextStyle(
      color: p.text,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ResourceMapPill(
        highlightAsUnit: false,
        child: ExpansionTile(
          key: PageStorageKey('recipe-lodging-${town.townNodeId}'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 10),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: p.accent,
          collapsedIconColor: p.muted,
          title: Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(town.name, style: label),
              Text(
                '$workers ${workers == 1 ? 'worker' : 'workers'}',
                style: muted,
              ),
              if (missing > 0)
                Text(
                  '$missing ${missing == 1 ? 'bed' : 'beds'} short',
                  style: muted.copyWith(color: p.warning),
                ),
            ],
          ),
          subtitle: Wrap(
            spacing: 12,
            children: [
              Text('Nodes $nodeCp CP', style: muted),
              Text(
                'Lodging ${entry.incrementalContributionPoints} CP',
                style: muted,
              ),
            ],
          ),
          children: [
            Divider(height: 12, color: p.divider),
            Text(
              'Existing beds ${entry.existingCapacity} · New beds ${entry.addedCapacity}',
              style: muted,
            ),
            for (final house in houses)
              Padding(
                key: ValueKey('recipe-lodging-house-${house.id}'),
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(house.name, style: label),
                    if (entry.selectedLodgingHouseIds.contains(house.id))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const HouseUseIcon(typeId: 1, size: 16),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '+${house.lodgingSpaces} ${house.lodgingSpaces == 1 ? 'bed' : 'beds'}',
                              style: muted,
                            ),
                          ),
                        ],
                      )
                    else
                      Text('Buy first', style: muted.copyWith(color: p.accent)),
                    Text('${house.contributionPoints} CP', style: muted),
                  ],
                ),
              ),
          ],
        ),
      ),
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
