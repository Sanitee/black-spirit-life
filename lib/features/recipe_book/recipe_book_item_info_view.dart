import 'dart:async';
import 'dart:math' as math;

import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:bdo_map_core/bdo_map_core.dart' show BdoGatheringToolIcon;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../domain/catalog/item_name_presentation.dart';
import '../../domain/catalog/temporarily_archived_items.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/gukbap_lab.dart';
import '../../domain/market/shared_market_models.dart';
import '../../domain/models/catalog_models.dart';
import '../../domain/models/craft_mode.dart';
import '../../domain/opportunities/exchange_models.dart';
import '../../domain/opportunities/opportunity_market_models.dart';
import '../../domain/planner/ingredient_quality.dart';
import '../../shared/overlays/anchored_popover.dart';
import '../../visual/components/sculpted_panel.dart';
import '../../visual/visual.dart';
import '../planner/planner_choice_market.dart';
import '../planner/planner_contracts.dart';
import '../planner/planner_map_menu_presentation.dart';
import '../shared/availability_game_icon.dart';
import '../shared/gukbap_knowledge_link.dart';
import '../shared/inventory_count_badge.dart';
import '../shared/item_name_copy_scope.dart';
import '../shared/item_source_navigation_scope.dart';
import '../shared/market_count_badges.dart';
import '../shared/market_region_selector.dart';
import '../shared/mode_item_icon.dart';
import '../shared/npc_source_marker.dart';
import '../shared/profile_game_icon.dart';
import '../shared/quality_grade_button.dart';
import '../shared/shared_silver_amount.dart';
import '../shared/source_availability_badges.dart';
import '../shared/workshop_presentation.dart';
import 'gukbap_usage.dart';
import 'mystic_beast_exchanges.dart';
import 'recipe_book_controller.dart';
import 'recipe_book_item_info.dart';
import 'recipe_book_keys.dart';
import 'recipe_book_preview_routes.dart';
import 'visual_item_source_models.dart';

part 'item_reference_effects.dart';
part 'item_reference_ingredient_sources.dart';
part 'item_reference_joined.dart';
part 'item_reference_lazy_viewport.dart';
part 'item_reference_quality_choices.dart';
part 'item_reference_sources.dart';
part 'item_reference_viewport.dart';
part 'recipe_ingredient_choice_button.dart';
part 'recipe_ingredient_table.dart';
part 'visual_item_sources_view.dart';

/// The Recipe Book's reference preview, without taking over its child's clicks.
class RecipeBookItemInfoHover extends StatelessWidget {
  const RecipeBookItemInfoHover({
    required this.controller,
    required this.name,
    required this.child,
    this.mode,
    this.info,
    this.referenceIcon,
    this.onUseFormula,
    this.beside = false,
    this.interactivePreview = true,
    super.key,
  });

  final RecipeBookController controller;
  final String name;
  final Widget child;
  final CraftMode? mode;
  final RecipeBookItemInfo? info;
  final Widget? referenceIcon;
  final ValueChanged<RecipeBookFormula>? onUseFormula;
  final bool beside;
  final bool interactivePreview;

  @override
  Widget build(BuildContext context) {
    final itemMode = mode ?? controller.modeController.mode;
    if (info != null && !info!.hasBody) return child;
    return TooltipVisibility(
      visible: true,
      child: _RecipeBookItemInfoTooltip(
        controller: controller,
        name: name,
        mode: itemMode,
        info: info,
        referenceIcon: referenceIcon,
        onUseFormula: onUseFormula,
        beside: beside,
        interactivePreview: interactivePreview,
        triggerMode: TooltipTriggerMode.manual,
        child: child,
      ),
    );
  }
}

class _RecipeBookItemInfoTooltip extends StatelessWidget {
  const _RecipeBookItemInfoTooltip({
    required this.controller,
    required this.name,
    required this.mode,
    this.info,
    required this.child,
    this.triggerMode,
    this.referenceIcon,
    this.onUseFormula,
    this.beside = false,
    this.interactivePreview = true,
  });

  final RecipeBookController controller;
  final String name;
  final CraftMode mode;
  final RecipeBookItemInfo? info;
  final Widget child;
  final TooltipTriggerMode? triggerMode;
  final Widget? referenceIcon;
  final ValueChanged<RecipeBookFormula>? onUseFormula;
  final bool beside;
  final bool interactivePreview;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = itemReferenceCardMaxWidth(context);
    // Measure only the hovered icon. A tall card must leave that icon free
    // for both mouse buttons and use the larger side of the viewport.
    double availableWidth() {
      if (!beside || !context.mounted) return width;
      final box = context.findRenderObject();
      final overlay = Overlay.of(context).context.findRenderObject();
      if (box is! RenderBox ||
          !box.hasSize ||
          overlay is! RenderBox ||
          !overlay.hasSize) {
        return width;
      }
      final x = box.localToGlobal(Offset.zero, ancestor: overlay).dx;
      final space = math.max(x, overlay.size.width - x - box.size.width);
      return math.min(width, math.max(280.0, space - 24));
    }

    // The panel scales its own text. Do not also scale the entire WidgetSpan,
    // which would double-enlarge the card and push it outside the viewport.
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.noScaling),
      child: AppTooltip(
        // The user requested rich reference previews on item artwork only.
        approvedHover: true,
        triggerMode: triggerMode,
        waitDuration: const Duration(milliseconds: 350),
        showDuration: const Duration(seconds: 12),
        exitDuration: const Duration(milliseconds: 300),
        preferBelow: false,
        positionDelegate: beside ? _besideArtwork : null,
        ignorePointer: !interactivePreview,
        // Tabs, copying and scrolling inside the preview must not dismiss it.
        enableTapToDismiss: !interactivePreview,
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        padding: EdgeInsets.zero,
        constraints: BoxConstraints(maxWidth: width),
        richMessage: WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: MediaQuery(
            data: media,
            child: AppPopoverTapRegion(
              groupId: this,
              onTapOutside: interactivePreview
                  ? (_) => Tooltip.dismissAllToolTips()
                  : null,
              // Tooltip builds this child only when its overlay is shown.
              // Browsing icons must not project every item's full reference.
              child: Builder(
                builder: (context) {
                  final details =
                      info ?? controller.itemInfoFor(name, mode: mode);
                  if (details == null || !details.hasBody) {
                    return const SizedBox.shrink();
                  }
                  return ItemReferenceCard(
                    key: RecipeBookKeys.itemInfo(name),
                    controller: controller,
                    mode: mode,
                    name: name,
                    info: details,
                    maxWidth: availableWidth(),
                    spec: context.visualTheme,
                    icon: referenceIcon,
                    interactive: interactivePreview,
                    onUseFormula: onUseFormula,
                    onClose: interactivePreview
                        ? () => Tooltip.dismissAllToolTips()
                        : null,
                  );
                },
              ),
            ),
          ),
        ),
        child: MediaQuery(data: media, child: child),
      ),
    );
  }
}

Offset _besideArtwork(TooltipPositionContext position) {
  final view = position.overlaySize;
  final card = position.tooltipSize;
  final target = position.target;
  final space = position.targetSize.width / 2 + 6;
  final x = target.dx < view.width / 2
      ? target.dx + space
      : target.dx - space - card.width;
  return Offset(
    x.clamp(8.0, math.max(8.0, view.width - card.width - 8)),
    (target.dy - card.height / 2).clamp(
      8.0,
      math.max(8.0, view.height - card.height - 8),
    ),
  );
}

double itemReferenceCardMaxWidth(BuildContext context) =>
    math.max(0, MediaQuery.sizeOf(context).width - 48);

double itemReferenceCardWidth(
  BuildContext context, {
  RecipeBookController? controller,
  RecipeBookItemInfo? info,
  CraftMode? mode,
  bool usedFor = false,
  bool includeAllSections = false,
  OpportunityMarketItem? Function(String)? marketFor,
  DateTime? now,
}) {
  var width = ItemDetailStyle.width(context);
  if ((!usedFor || includeAllSections) && info != null) {
    final source = visualItemSourceFor(
      info.title,
      info.acquisitionNotes,
      archived: info.isTemporarilyArchived,
    );
    if (source != null) {
      width = math.max(width, _visualSourceWidth(context, source));
    }
  }
  if (controller != null && info != null) {
    for (final formula in [
      if (!usedFor || includeAllSections) ...info.acquisitionFormulas,
      if (usedFor || includeAllSections)
        for (final use in info.craftUses)
          ..._matchingReferenceFormulas(use, info.title.trim().toLowerCase()),
    ]) {
      width = math.max(
        width,
        _referenceTableWidth(
              context,
              controller,
              formula,
              mode ?? controller.modeController.mode,
              marketFor: marketFor,
              now: now,
            ) +
            34, // Two 16px insets and the card border.
      );
    }
  }
  return math.min(width, itemReferenceCardMaxWidth(context));
}

List<RecipeBookFormula> _matchingReferenceFormulas(
  RecipeBookCraftUse use,
  String source,
) {
  final matching = use.formulas
      .where(
        (f) => f.ingredients.any(
          (i) => [
            i.name,
            ...i.options,
            ...i.substituteRatios.keys,
          ].any((n) => n.trim().toLowerCase() == source),
        ),
      )
      .toList();
  return _distinctReferenceFormulas(matching.isEmpty ? use.formulas : matching);
}

double itemReferenceCardHeight(BuildContext context) {
  final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
  final screenHeight = MediaQuery.sizeOf(context).height;
  final available = overlay is RenderBox && overlay.hasSize
      ? math.min(screenHeight, overlay.size.height)
      : screenHeight;
  return (available - 32).clamp(0.0, double.infinity);
}

// Let larger type supply its own leading instead of doubling the gaps too.
double _itemInfoSpacing(BuildContext context, double value) => math.min(
  24,
  value * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.5),
);

List<RecipeBookFormula> _distinctReferenceFormulas(
  Iterable<RecipeBookFormula> formulas,
) {
  final seen = <String>{};
  return formulas
      .where((formula) => seen.add(recipeBookPreviewFormulaIdentity(formula)))
      .toList(growable: false);
}

class RecipeBookItemIcon extends StatefulWidget {
  const RecipeBookItemIcon({
    required this.controller,
    required this.name,
    required this.size,
    required this.anchorId,
    this.mode,
    super.key,
  });

  final RecipeBookController controller;
  final String name;
  final double size;
  final String anchorId;
  final CraftMode? mode;

  @override
  State<RecipeBookItemIcon> createState() => _RecipeBookItemIconState();
}

class _RecipeBookItemIconState extends State<RecipeBookItemIcon> {
  late final FocusNode _focusNode = FocusNode(
    debugLabel: 'RecipeBookItemIcon(${widget.anchorId}:${widget.name})',
  );

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final name = widget.name;
    final anchorId = widget.anchorId;
    final itemMode = widget.mode ?? controller.modeController.mode;
    final itemModeController = controller.modeController.owner.modes[itemMode]!;
    final icon = ModeItemIcon(
      controller: itemModeController,
      catalogRepository: controller.catalogRepository,
      name: name,
      size: widget.size,
    );
    final spec = context.visualTheme;
    final panelWidth = itemReferenceCardMaxWidth(context);
    return AnchoredPopover(
      overlayId: 'recipe-book-item-info:$anchorId:$name',
      preferredWidth: panelWidth,
      preferredWidthBuilder: itemReferenceCardMaxWidth,
      contentSizedWidth: true,
      maximumHeight: itemReferenceCardHeight(context),
      alignEnd: false,
      placement: AnchoredPopoverPlacement.beside,
      consumeOutsideTap: true,
      anchorBuilder: (context, toggle, isShowing) => Semantics(
        button: true,
        label: isShowing
            ? 'Close pinned information for $name'
            : 'Pin information for $name',
        child: FocusableActionDetector(
          focusNode: _focusNode,
          mouseCursor: SystemMouseCursors.click,
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                toggle();
                return null;
              },
            ),
          },
          child: GestureDetector(
            key: RecipeBookKeys.itemInfoAnchor(name, anchorId),
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _focusNode.requestFocus(),
            onTap: toggle,
            child: TooltipVisibility(
              visible: !isShowing,
              child: _RecipeBookItemInfoTooltip(
                controller: controller,
                name: name,
                mode: itemMode,
                child: icon,
              ),
            ),
          ),
        ),
      ),
      popoverBuilder: (context, close) {
        final info = controller.itemInfoFor(name, mode: itemMode);
        if (info == null || !info.hasBody) return const SizedBox.shrink();
        return ItemReferenceCard(
          key: RecipeBookKeys.pinnedItemInfo(name, anchorId),
          controller: controller,
          mode: itemMode,
          name: name,
          info: info,
          maxWidth: panelWidth,
          spec: spec,
          onClose: close,
          closeKey: RecipeBookKeys.closePinnedItemInfo(name, anchorId),
        );
      },
    );
  }
}

/// One item-reference surface for previews and pinned views in every workspace.
class ItemReferenceCard extends StatelessWidget {
  const ItemReferenceCard({
    required this.controller,
    required this.mode,
    required this.name,
    required this.info,
    required this.maxWidth,
    required this.spec,
    this.onClose,
    this.closeKey,
    this.headerDragKey,
    this.onCopyItemName,
    this.onUseFormula,
    this.icon,
    this.interactive = true,
    super.key,
  });

  final RecipeBookController controller;
  final CraftMode mode;
  final String name;
  final RecipeBookItemInfo info;
  final double maxWidth;
  final ThemeSpec spec;
  final VoidCallback? onClose;
  final Key? closeKey;
  final Key? headerDragKey;
  final ValueChanged<String>? onCopyItemName;
  final ValueChanged<RecipeBookFormula>? onUseFormula;
  final Widget? icon;

  /// Passive previews show all sections without unusable tabs or actions.
  final bool interactive;

  @override
  Widget build(BuildContext context) => ThemeSpecScope(
    // Overlay hosts can retain another ambient theme. The explicitly supplied
    // card finish must also own its headings, actions and availability badges.
    spec: spec,
    child: NotificationListener<ScrollNotification>(
      // Hover overlays retain their anchor ancestry, just like pinned popovers.
      // Do not let their scrolling dismiss or move a containing recipe panel.
      onNotification: (_) => true,
      child: IgnorePointer(
        ignoring: !interactive,
        child: ExcludeFocus(
          excluding: !interactive,
          child: AppOverlayCoordinatorHost(
            onEscapeUnhandled:
                onClose ??
                () => AppOverlayCoordinatorScope.maybeOf(context)?.dismissTop(),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => _JoinedItemReference(card: this),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The same structured item facts used by hover and pinned reference cards,
/// without adding a second header, surface, scroll view or empty-state copy.
class ItemReferenceSections extends StatelessWidget {
  const ItemReferenceSections({
    required this.controller,
    required this.mode,
    required this.name,
    required this.info,
    required this.spec,
    this.onCopyItemName,
    this.onRecipeActivated,
    this.onUseFormula,
    super.key,
  });

  final RecipeBookController controller;
  final CraftMode mode;
  final String name;
  final RecipeBookItemInfo info;
  final ThemeSpec spec;
  final ValueChanged<String>? onCopyItemName;

  /// Dismiss the enclosing view before the existing recipe activation runs.
  final VoidCallback? onRecipeActivated;

  /// Hosts with their own navigation may route the action instead of invoking
  /// the reference controller. The default close-then-activate path is retained
  /// when no override is provided.
  final ValueChanged<RecipeBookFormula>? onUseFormula;

  @override
  Widget build(BuildContext context) => AppOverlayCoordinatorHost(
    onEscapeUnhandled: () =>
        AppOverlayCoordinatorScope.maybeOf(context)?.dismissTop(),
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildSections(context),
    ),
  );

  Widget _buildSections(BuildContext context) {
    final children = _itemReferenceSectionWidgets(
      context,
      controller: controller,
      mode: mode,
      name: name,
      info: withReadableRecipeBookSections(info),
      spec: spec,
    );
    if (children.isEmpty) return const SizedBox.shrink();
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_ItemReferenceCopyScope>();
    return ThemeSpecScope(
      spec: spec,
      child: _ItemReferenceCopyScope(
        onCopyItemName: onCopyItemName ?? inherited?.onCopyItemName,
        onRecipeActivated: onRecipeActivated ?? inherited?.onRecipeActivated,
        onUseFormula: onUseFormula ?? inherited?.onUseFormula,
        child: DefaultTextStyle(
          style: ItemDetailStyle.body(spec),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

List<Widget> _itemReferenceSectionWidgets(
  BuildContext context, {
  required RecipeBookController controller,
  required CraftMode mode,
  required String name,
  required RecipeBookItemInfo info,
  required ThemeSpec spec,
}) {
  final body = ItemDetailStyle.body(spec);
  return <Widget>[
    if (info.summary.trim().isNotEmpty) ...<Widget>[
      SizedBox(height: _itemInfoSpacing(context, 24)),
      _InfoSectionHeading(title: 'Description', spec: spec),
      SizedBox(height: _itemInfoSpacing(context, 8)),
      Text(info.summary, style: body),
    ],
    if (info.effects.isNotEmpty)
      _InfoSection(
        title: info.effectsTitle,
        values: info.effects,
        style: body,
        meal: GukbapLab.find(name),
      ),
    if (GukbapLab.find(name) != null)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: GukbapKnowledgeLink(name: name),
      ),
    if (info.acquisitionNotes.isNotEmpty)
      _AcquisitionSection(
        controller: controller,
        mode: mode,
        name: name,
        info: info,
        style: body,
      ),
    if (info.acquisitionFormulas.isNotEmpty)
      _FormulaSection(
        controller: controller,
        mode: mode,
        title: 'Recipe & materials',
        formulas: info.acquisitionFormulas,
        style: body,
      ),
    if (info.uses.isNotEmpty || info.craftUses.isNotEmpty)
      _UsedForSection(
        controller: controller,
        mode: mode,
        sourceName: name,
        values: info.uses,
        craftUses: info.craftUses,
        style: body,
      ),
    if (info.example?.trim().isNotEmpty ?? false)
      _InfoSection(
        title: 'Example',
        values: <String>[info.example!.trim()],
        style: body,
      ),
    if (info.notes.isNotEmpty)
      _InfoSection(title: 'Notes', values: info.notes, style: body),
  ];
}

class _ReferenceSelection extends StatelessWidget {
  const _ReferenceSelection({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      enabled ? SelectionArea(child: child) : child;
}

class _ItemReferenceCopyScope extends InheritedWidget {
  const _ItemReferenceCopyScope({
    required this.onCopyItemName,
    required this.onRecipeActivated,
    this.onUseFormula,
    required super.child,
  });

  final ValueChanged<String>? onCopyItemName;
  final VoidCallback? onRecipeActivated;
  final ValueChanged<RecipeBookFormula>? onUseFormula;

  @override
  bool updateShouldNotify(_ItemReferenceCopyScope oldWidget) =>
      onCopyItemName != oldWidget.onCopyItemName ||
      onRecipeActivated != oldWidget.onRecipeActivated ||
      onUseFormula != oldWidget.onUseFormula;
}

class _ReferenceItemName extends StatelessWidget {
  const _ReferenceItemName({
    required this.name,
    required this.style,
    this.label,
  });
  final String name;
  final TextStyle style;
  final String? label;

  @override
  Widget build(BuildContext context) => _ReferenceCopyAction(
    name: name,
    label: label,
    child: Text(itemDisplayLabel(name, label), style: style),
  );
}

class _ReferenceCopyAction extends StatelessWidget {
  const _ReferenceCopyAction({
    required this.name,
    required this.child,
    this.label,
  });
  final String name;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Copy ${itemDisplayName(name)}',
    value: label != null && label != name ? label : null,
    child: InkWell(
      key: ValueKey('item-reference-copy:$name'),
      hoverColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      borderRadius: BorderRadius.circular(4),
      onTap: () {
        final copy = context
            .dependOnInheritedWidgetOfExactType<_ItemReferenceCopyScope>()
            ?.onCopyItemName;
        if (copy != null) {
          copy(itemDisplayName(name));
        } else {
          unawaited(_copyReferenceName(context, name));
        }
      },
      child: ExcludeSemantics(child: child),
    ),
  );
}

Future<void> _copyReferenceName(BuildContext context, String name) async {
  final copy = ItemNameCopyScope.maybeOf(context);
  if (copy != null) {
    await copy(itemDisplayName(name));
    return;
  }
  try {
    await Clipboard.setData(ClipboardData(text: itemDisplayName(name)));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Copied ${itemDisplayName(name)}'),
        duration: const Duration(milliseconds: 1350),
      ),
    );
  } on Object {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Could not copy the name. Try again.')),
    );
  }
}

class _RecipeBookItemInfoScrollBehavior extends AppScrollBehavior {
  const _RecipeBookItemInfoScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class _FormulaSection extends StatelessWidget {
  const _FormulaSection({
    required this.controller,
    required this.mode,
    required this.title,
    required this.formulas,
    required this.style,
  });

  final RecipeBookController controller;
  final CraftMode mode;
  final String title;
  final List<RecipeBookFormula> formulas;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final formulas = _distinctReferenceFormulas(this.formulas);
    final routeIds = formulas
        .map((formula) => (formula.routeId ?? formula.routeLabel ?? '').trim())
        .where((value) => value.isNotEmpty)
        .map((value) => value.toLowerCase())
        .toSet();
    final showRouteLabel = routeIds.length > 1;
    final showBatchLabel = formulas.any(
      (formula) => formula.batchMultiplier != 1,
    );
    return Padding(
      padding: EdgeInsets.only(top: _itemInfoSpacing(context, 20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _InfoSectionHeading(title: title, spec: spec),
          SizedBox(height: _itemInfoSpacing(context, 8)),
          for (var index = 0; index < formulas.length; index++) ...<Widget>[
            if (index > 0) SizedBox(height: _itemInfoSpacing(context, 12)),
            _FormulaCard(
              controller: controller,
              mode: mode,
              formula: formulas[index],
              style: style,
              showRouteLabel: showRouteLabel,
              showBatchLabel: showBatchLabel,
            ),
          ],
        ],
      ),
    );
  }
}

class _FormulaCard extends StatelessWidget {
  const _FormulaCard({
    required this.controller,
    required this.mode,
    required this.formula,
    required this.style,
    required this.showRouteLabel,
    required this.showBatchLabel,
  });

  final RecipeBookController controller;
  final CraftMode mode;
  final RecipeBookFormula formula;
  final TextStyle style;
  final bool showRouteLabel;
  final bool showBatchLabel;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final formulaMode = formula.mode ?? mode;
    final canActivate =
        formula.mode != null && controller.canActivateFormula(formula);
    final routeLabel = formula.routeLabel?.trim() ?? '';
    final tags = <String>[
      if (showRouteLabel && routeLabel.isNotEmpty) routeLabel,
      if (showBatchLabel) '${formula.batchMultiplier}× batch',
    ];
    final meta = ItemDetailStyle.meta(spec);
    final output = _formulaOutputLabel(formula);
    return _ReferenceFormulaMarket(
      book: controller,
      mode: formulaMode,
      formula: formula,
      child: LayoutBuilder(
        builder: (context, constraints) => Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: math.min(
              constraints.maxWidth,
              _formulaContentWidth(
                context,
                controller,
                formulaMode,
                formula,
                style,
                meta,
                showUseRecipe: canActivate,
              ),
            ),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: ItemDetailGroup(
                key: RecipeBookKeys.itemInfoFormula(
                  formula.outputName,
                  formula.variantId,
                  formula.batchMultiplier,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Semantics(
                      label: <String>[
                        formula.method,
                        ...tags,
                        output,
                      ].join(', '),
                      explicitChildNodes: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            formula.method,
                            style: ItemDetailStyle.ingredient(spec),
                          ),
                          SizedBox(height: _itemInfoSpacing(context, 6)),
                          Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            children: [
                              for (final tag in tags) Text(tag, style: meta),
                              _ReferenceItemName(
                                name: formula.outputName,
                                label: output,
                                style: ItemDetailStyle.output(spec),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: _itemInfoSpacing(context, 12)),
                    _ReferenceIngredientsTable(
                      book: controller,
                      formula: formula,
                      mode: formulaMode,
                      marketFor: _ReferenceFormulaMarketData.of(
                        context,
                      ).marketFor,
                      now: _ReferenceFormulaMarketData.of(context).now,
                    ),
                    if (canActivate) ...<Widget>[
                      SizedBox(height: _itemInfoSpacing(context, 14)),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AppButton(
                          key: ValueKey<String>(
                            'item-info-use-recipe:${formulaMode.key}:'
                            '${formula.outputName}:${formula.variantId ?? 'base'}:'
                            '${formula.batchMultiplier}',
                          ),
                          role: AppButtonRole.optionPill,
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          semanticLabel:
                              '${controller.callingContext.targetLabel} · ${formula.outputName}, ${formula.method}'
                              '${tags.isEmpty ? '' : ', ${tags.join(', ')}'}',
                          onPressed: () {
                            if (!controller.canActivateFormula(formula)) return;
                            final scope = context
                                .dependOnInheritedWidgetOfExactType<
                                  _ItemReferenceCopyScope
                                >();
                            Tooltip.dismissAllToolTips();
                            final onUseFormula = scope?.onUseFormula;
                            if (onUseFormula != null) {
                              onUseFormula(
                                controller.referenceFormulaForActivation(
                                  formula,
                                ),
                              );
                            } else {
                              scope?.onRecipeActivated?.call();
                              controller.activateFormula(
                                controller.referenceFormulaForActivation(
                                  formula,
                                ),
                              );
                            }
                          },
                          child: Text(controller.callingContext.targetLabel),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _formulaContentWidth(
  BuildContext context,
  RecipeBookController controller,
  CraftMode mode,
  RecipeBookFormula formula,
  TextStyle style,
  TextStyle meta, {
  required bool showUseRecipe,
}) => _referenceTableWidth(context, controller, formula, mode) + 28;

final class _FormulaAlternative {
  const _FormulaAlternative({required this.name, required this.quantity});

  final String name;
  final double quantity;
}

List<_FormulaAlternative> _formulaAlternatives(
  Ingredient ingredient, {
  required Map<String, Recipe> recipes,
}) {
  final candidates = <String>[
    ...ingredient.options,
    ...ingredient.substituteRatios.keys,
  ];
  final seen = <String>{ingredient.name.trim().toLowerCase()};
  final result = <_FormulaAlternative>[];
  for (final candidate in candidates) {
    final name = candidate.trim();
    final identity = name.toLowerCase();
    if (name.isEmpty ||
        isTemporarilyArchivedItem(name, itemId: recipes[name]?.marketId) ||
        !seen.add(identity)) {
      continue;
    }
    result.add(
      _FormulaAlternative(name: name, quantity: ingredient.unitsPerCraft(name)),
    );
  }
  return result;
}

String _formulaOutputLabel(RecipeBookFormula formula) {
  final outputLabel = formula.outputEstimated ? 'Estimated output' : 'Output';
  final minimum = formula.outputMinimum;
  final maximum = formula.outputMaximum;
  if (minimum != null && maximum != null) {
    if (minimum == maximum) {
      return '$outputLabel ×${_displayQuantity(minimum)}';
    }
    return '$outputLabel ×${_displayQuantity(minimum)}–'
        '${_displayQuantity(maximum)}';
  }
  final prefix =
      !formula.outputEstimated && formula.type.trim().toLowerCase() == 'alchemy'
      ? 'Base output'
      : outputLabel;
  return '$prefix ×${_displayQuantity(formula.baseOutput)}';
}

String _displayQuantity(double value) =>
    formatGroupedEditableQuantity(value, fractionDigits: 3);

class _UsedForSection extends StatelessWidget {
  const _UsedForSection({
    required this.controller,
    required this.mode,
    required this.sourceName,
    required this.values,
    required this.craftUses,
    required this.style,
  });

  final RecipeBookController controller;
  final CraftMode mode;
  final String sourceName;
  final List<String> values;
  final List<RecipeBookCraftUse> craftUses;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final readable = values.where((value) => value.trim().isNotEmpty).toList();
    if (readable.isEmpty && craftUses.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: _itemInfoSpacing(context, 20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _InfoSectionHeading(title: 'Used for', spec: spec),
          SizedBox(height: _itemInfoSpacing(context, 8)),
          for (final value in readable)
            _InfoBullet(
              value: value,
              style: style,
              leadingFor: (line) =>
                  _sourceArtwork(context, controller, mode, line),
            ),
          for (var index = 0; index < craftUses.length; index++)
            _CraftUseEntry(
              controller: controller,
              mode: mode,
              sourceName: sourceName,
              craftUse: craftUses[index],
              style: style,
              topSpacing: index == 0 && values.isEmpty
                  ? 0
                  : _itemInfoSpacing(context, 16),
            ),
        ],
      ),
    );
  }
}

class _CraftUseEntry extends StatelessWidget {
  const _CraftUseEntry({
    required this.controller,
    required this.mode,
    required this.sourceName,
    required this.craftUse,
    required this.style,
    required this.topSpacing,
  });

  final RecipeBookController controller;
  final CraftMode mode;
  final String sourceName;
  final RecipeBookCraftUse craftUse;
  final TextStyle style;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final source = sourceName.trim().toLowerCase();
    final matching = craftUse.formulas
        .where(
          (formula) => formula.ingredients.any(
            (ingredient) => [
              ingredient.name,
              ...ingredient.options,
              ...ingredient.substituteRatios.keys,
            ].any((name) => name.trim().toLowerCase() == source),
          ),
        )
        .toList(growable: false);
    // Curated indirect uses may have no exact input match; keep those intact.
    // Direct material references should not lead with a batch using another item.
    final formulas = _distinctReferenceFormulas(
      matching.isEmpty ? craftUse.formulas : matching,
    );
    final outputInfo = controller.itemInfoFor(craftUse.output, mode: mode);
    final effects = outputInfo?.effects ?? const <String>[];
    final effectHeading = outputInfo?.effectsTitle ?? 'Effects';
    final description =
        outputInfo == null || (effects.isNotEmpty && effectHeading == 'Effects')
        ? ''
        : recipeBookUseDescription(outputInfo);
    final example = outputInfo?.example?.trim() ?? '';
    final contextStyle = ItemDetailStyle.meta(spec);
    final routeIds = formulas
        .map((formula) => (formula.routeId ?? formula.routeLabel ?? '').trim())
        .where((value) => value.isNotEmpty)
        .map((value) => value.toLowerCase())
        .toSet();
    final showRouteLabel = routeIds.length > 1;
    final showBatchLabel = formulas.any(
      (formula) => formula.batchMultiplier != 1,
    );
    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              ModeItemIcon(
                controller: controller.modeController.owner.modes[mode]!,
                catalogRepository: controller.catalogRepository,
                name: craftUse.output,
                size: ItemDetailStyle.recipeIcon,
                searchAcrossModes: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ReferenceItemName(
                  name: craftUse.output,
                  style: ItemDetailStyle.recipe(spec),
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...<Widget>[
            SizedBox(height: _itemInfoSpacing(context, 6)),
            Text(description, style: contextStyle),
          ],
          if (effects.isNotEmpty)
            _InfoSection(
              title: effectHeading,
              values: effects,
              meal: GukbapLab.find(craftUse.output),
              style: style,
              leadingSpacing: 8,
            ),
          if (example.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(
                    text: 'Example: ',
                    style: contextStyle.copyWith(
                      color: spec.palette.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: example, style: contextStyle),
                ],
              ),
            ),
          ],
          if (formulas.isNotEmpty)
            SizedBox(height: _itemInfoSpacing(context, 12)),
          for (var index = 0; index < formulas.length; index++) ...<Widget>[
            if (index > 0) SizedBox(height: _itemInfoSpacing(context, 12)),
            _FormulaCard(
              controller: controller,
              mode: mode,
              formula: formulas[index],
              style: style,
              showRouteLabel: showRouteLabel,
              showBatchLabel: showBatchLabel,
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({
    required this.title,
    required this.values,
    required this.style,
    this.leadingSpacing = ItemDetailStyle.sectionGap,
    this.meal,
  });

  final GukbapMeal? meal;
  final String title;
  final List<String> values;
  final TextStyle style;
  // Joined windows supply their own section insets. Embedded prose does not.
  final double leadingSpacing;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final readable = values.where((value) => value.trim().isNotEmpty).toList();
    if (readable.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: _itemInfoSpacing(context, leadingSpacing)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _InfoSectionHeading(title: title, spec: spec),
          SizedBox(height: _itemInfoSpacing(context, 8)),
          if (meal case final dish?
              when readable.first ==
                  '${dish.fitnessLevel} · ${dish.fitnessExperience}') ...[
            GukbapUsage(meal: dish, style: style),
            const SizedBox(height: 4),
            for (final note in readable.skip(1)) Text(note, style: style),
          ] else if (title == 'Effects')
            _EffectColumns(effects: readable, style: style)
          else
            for (final value in readable)
              _InfoBullet(value: value, style: style),
        ],
      ),
    );
  }
}

class _InfoSectionHeading extends StatelessWidget {
  const _InfoSectionHeading({required this.title, required this.spec});

  final String title;
  final ThemeSpec spec;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          Flexible(child: Text(title, style: ItemDetailStyle.section(spec))),
          const SizedBox(width: 12),
          const Expanded(child: WorkshopSectionRule()),
        ],
      ),
    );
  }
}

class _InfoBullet extends StatelessWidget {
  const _InfoBullet({
    required this.value,
    required this.style,
    this.leadingFor,
  });

  final Widget? Function(String line)? leadingFor;
  Widget leading(String line) =>
      leadingFor?.call(line) ?? Text('\u2022', style: style);

  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final lines = value
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length > 1) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Semantics(
          container: true,
          label: lines.join(', '),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    leading(lines.first),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        lines.first,
                        style: style.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final line in lines.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(left: 18, bottom: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        leading(line),
                        const SizedBox(width: 6),
                        Expanded(child: Text(line, style: style)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        container: true,
        label: lines.isEmpty ? value : lines.single,
        child: ExcludeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              leading(value),
              const SizedBox(width: 6),
              Expanded(
                child: Text(lines.isEmpty ? value : lines.single, style: style),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
