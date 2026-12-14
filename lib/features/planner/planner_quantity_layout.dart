import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/formatting/compact_quantity.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/planner/planner_models.dart';
import '../../visual/visual.dart';
import '../shared/inventory_count_badge.dart';
import '../shared/market_count_badges.dart';
import '../shared/missing_count_badge.dart';

/// Main Planner quantities; shared Bonus rows retain their own presentation.
class PlannerQuantityLayout extends InheritedWidget {
  const PlannerQuantityLayout({required super.child, super.key});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlannerQuantityLayout>() !=
      null;

  @override
  bool updateShouldNotify(PlannerQuantityLayout oldWidget) => false;
}

/// Keep exact batch figures available to assistive technology.
class PlannerCraftQuantities extends StatelessWidget {
  const PlannerCraftQuantities({
    required this.step,
    required this.child,
    super.key,
  });
  final PlanStep step;
  final Widget child;

  @override
  Widget build(BuildContext context) => AppTooltip(
    key: ValueKey('planner-step-summary:${step.name}'),
    message: [
      'Craft ${formatQuantity(step.count)}',
      'Results ${formatQuantity(step.produced, fractionDigits: 0)}',
      'Need ${formatQuantity(step.demand)}',
      if (step.batchSize > 1)
        'Mass batches ${formatQuantity(step.batchCount)} ×${step.batchSize}',
    ].join(' · '),
    child: child,
  );
}

/// A quiet, noninteractive backing shared by per-craft and total quantities.
class PlannerQuantityBadge extends StatelessWidget {
  const PlannerQuantityBadge({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!PlannerQuantityLayout.of(context)) return child;
    final spec = context.visualTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: spec.palette.text.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: child,
      ),
    );
  }
}

/// Keep full-size quantities readable when an ingredient row gets narrow.
class PlannerIngredientRowLayout extends StatelessWidget {
  const PlannerIngredientRowLayout({
    required this.icon,
    required this.identity,
    required this.total,
    required this.iconWidth,
    required this.totalRightInset,
    this.showQuantityBadge = true,
    this.editTotal,
    this.ingredientName,
    super.key,
  });

  final Widget icon;
  final Widget identity;
  final Text total;
  final double iconWidth;
  final double totalRightInset;
  final bool showQuantityBadge;
  final String? Function(int units)? editTotal;
  final String? ingredientName;

  @override
  Widget build(BuildContext context) {
    final plannerLayout = PlannerQuantityLayout.of(context);
    final amount = Padding(
      padding: EdgeInsets.only(right: totalRightInset),
      child: editTotal != null
          ? _InlineBatchTotal(
              key: ValueKey(ingredientName),
              label: 'Edit ${ingredientName!} batch total',
              total: total,
              onCommit: editTotal!,
            )
          : plannerLayout
          ? showQuantityBadge
                ? PlannerQuantityBadge(child: total)
                : total
          : SizedBox(
              width: 86,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: total,
              ),
            ),
    );
    final totalWidget = editTotal != null
        ? amount
        : showQuantityBadge
        ? AppTooltip(message: 'Total needed for this craft step', child: amount)
        : Semantics(
            label: '${total.data} total needed for this craft step',
            excludeSemantics: true,
            child: amount,
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        var stackTotal = false;
        var maxTotalWidth = double.infinity;
        if (plannerLayout) {
          final scaler = MediaQuery.textScalerOf(context);
          final painter = TextPainter(
            text: TextSpan(text: total.data, style: total.style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout();
          final amountWidth = editTotal == null
              ? painter.width
              : painter.width.clamp(scaler.scale(80), double.infinity);
          final totalWidth =
              amountWidth + (showQuantityBadge ? 12 : 0) + totalRightInset;
          painter.dispose();
          maxTotalWidth =
              constraints.maxWidth - iconWidth - 21 - scaler.scale(100);
          stackTotal = maxTotalWidth < totalWidth;
        }
        final item = Row(
          children: [
            icon,
            const SizedBox(width: 11),
            Expanded(child: identity),
            if (!stackTotal) ...[
              const SizedBox(width: 10),
              if (editTotal != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxTotalWidth),
                  child: totalWidget,
                )
              else
                totalWidget,
            ],
          ],
        );
        if (!stackTotal) return item;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            item,
            const SizedBox(height: 4),
            Align(alignment: Alignment.centerRight, child: totalWidget),
          ],
        );
      },
    );
  }
}

/// Plain text until activated. Enter or leaving the number applies one edit.
class _InlineBatchTotal extends StatefulWidget {
  const _InlineBatchTotal({
    required this.label,
    required this.total,
    required this.onCommit,
    super.key,
  });
  final String label;
  final Text total;
  final String? Function(int units) onCommit;

  @override
  State<_InlineBatchTotal> createState() => _InlineBatchTotalState();
}

class _InlineBatchTotalState extends State<_InlineBatchTotal> {
  final _text = TextEditingController();
  final _feedbackKey = GlobalKey();
  late final _focus = FocusNode(
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        _finish(cancel: true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
  )..addListener(_onFocusChange);
  bool _editing = false;
  String _initial = '';

  void _start() {
    if (_feedbackKey.currentContext != null) {
      ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    }
    _initial = widget.total.data!;
    _text.value = TextEditingValue(
      text: _initial,
      selection: TextSelection(baseOffset: 0, extentOffset: _initial.length),
    );
    setState(() => _editing = true);
    _focus.requestFocus();
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) _finish();
  }

  void _finish({bool cancel = false}) {
    if (!mounted || !_editing) return;
    setState(() => _editing = false);
    if (cancel || _text.text.trim() == _initial) return;
    final text = _text.text.trim();
    final valid =
        RegExp(r'^\d+$').hasMatch(text) ||
        RegExp(r'^\d{1,3}([., ])\d{3}(?:\1\d{3})*$').hasMatch(text);
    final units = valid
        ? int.tryParse(text.replaceAll(RegExp(r'[., ]'), ''))
        : null;
    final error = units == null
        ? 'Enter a whole number of items.'
        : widget.onCommit(units);
    if (error != null && mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(key: _feedbackKey, content: Text(error)));
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.visualTheme.palette;
    if (!_editing) {
      return Semantics(
        label: '${widget.label}, ${widget.total.data}',
        button: true,
        excludeSemantics: true,
        onTap: _start,
        child: InkWell(
          onTap: _start,
          hoverColor: palette.text.withAlpha(8),
          focusColor: palette.text.withAlpha(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 34),
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: 1,
              child: widget.total,
            ),
          ),
        ),
      );
    }
    return IntrinsicWidth(
      child: Semantics(
        label: widget.label,
        child: TextField(
          controller: _text,
          focusNode: _focus,
          style: widget.total.style,
          textAlign: TextAlign.right,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _finish(),
          onTapOutside: (_) => _focus.unfocus(),
          cursorColor: palette.textMuted,
          decoration: InputDecoration(
            isCollapsed: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: palette.text.withAlpha(52)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep the quantity slots aligned across the current Need First list.
class PlannerNeedBadgeColumns extends StatelessWidget {
  const PlannerNeedBadgeColumns({
    required this.rows,
    required this.child,
    super.key,
  });
  final List<MissingMaterial> rows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (PlannerQuantityLayout.of(context)) return child;
    var need = 0.0;
    var inventory = 0.0;
    for (final row in rows) {
      final width = NeedCountBadge(need: row.need).preferredWidth(context);
      if (width > need) need = width;
      final owned = InventoryCountBadge(
        owned: row.have,
        density: MarketBadgeDensity.comfortable,
      ).preferredWidth(context);
      if (owned > inventory) inventory = owned;
    }
    return _NeedBadgeWidths(need: need, inventory: inventory, child: child);
  }
}

class _NeedBadgeWidths extends InheritedWidget {
  const _NeedBadgeWidths({
    required this.need,
    required this.inventory,
    required super.child,
  });
  final double need, inventory;
  @override
  bool updateShouldNotify(_NeedBadgeWidths oldWidget) =>
      need != oldWidget.need || inventory != oldWidget.inventory;
}

/// Displays existing plan values unchanged; Need is total demand, not Missing.
class PlannerNeedQuantities extends StatelessWidget {
  const PlannerNeedQuantities({
    required this.stableId,
    required this.need,
    required this.have,
    required this.missing,
    required this.leading,
    required this.identity,
    required this.actions,
    this.marketDetails,
    this.marketPrices,
    super.key,
  });

  final String stableId;
  final double need;
  final double have;
  final double missing;
  final Widget leading;
  final Widget identity;
  final Widget actions;
  final Widget? marketDetails;
  final Widget? marketPrices;

  Widget _emphasized(BuildContext context) {
    final widths = context
        .dependOnInheritedWidgetOfExactType<_NeedBadgeWidths>();
    final details =
        'Needed ${formatQuantity(need)} · In inventory ${formatQuantity(have)} · Missing ${formatQuantity(missing)}';
    final item = Column(
      key: ValueKey('planner-need-info:$stableId'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        identity,
        const SizedBox(height: 8),
        if (PlannerQuantityLayout.of(context))
          AppTooltip(
            message: details,
            child: Semantics(
              label: details,
              excludeSemantics: true,
              child: Text(
                'Missing ${formatCompactQuantity(missing)}',
                key: ValueKey('planner-need-quantity:$stableId:Missing'),
                style: context.visualTheme.typography.body.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color.lerp(
                    context.visualTheme.palette.primary,
                    context.visualTheme.palette.text,
                    .45,
                  ),
                ),
              ),
            ),
          )
        else
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 6,
            children: [
              SizedBox(
                width: widths?.need,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: NeedCountBadge(
                    key: ValueKey('planner-need-quantity:$stableId:Need'),
                    need: need,
                  ),
                ),
              ),
              SizedBox(
                width: widths?.inventory,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InventoryCountBadge(
                    key: ValueKey('planner-need-quantity:$stableId:Have'),
                    owned: have,
                    semanticLabel:
                        'Inventory counted for this plan: ${formatQuantity(have)}',
                    density: MarketBadgeDensity.comfortable,
                  ),
                ),
              ),
              MissingCountBadge(
                key: ValueKey('planner-need-quantity:$stableId:Missing'),
                missing: missing,
              ),
            ],
          ),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        KeyedSubtree(
          key: ValueKey('planner-need-leading:$stableId'),
          child: leading,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Keep the item details together; move only the Add controls below
              // when the column or enlarged text needs the extra room.
              final purchase = KeyedSubtree(
                key: ValueKey('planner-need-purchase:$stableId'),
                child: actions,
              );
              Widget withPrices(Widget header) => Column(
                key: ValueKey('planner-need-body:$stableId'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  if (marketDetails != null || marketPrices != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [?marketDetails, ?marketPrices],
                      ),
                    ),
                ],
              );
              final sideBySideWidth = MediaQuery.textScalerOf(
                context,
              ).scale(350);
              if (constraints.maxWidth < sideBySideWidth) {
                return withPrices(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      item,
                      const SizedBox(height: 12),
                      Align(alignment: Alignment.centerRight, child: purchase),
                    ],
                  ),
                );
              }
              return withPrices(
                Row(
                  children: [
                    Expanded(child: item),
                    const SizedBox(width: 16),
                    purchase,
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => _emphasized(context);
}

/// Keep names and quality actions intact beside the more readable quantity.
class PlannerIngredientIdentity extends StatelessWidget {
  const PlannerIngredientIdentity({
    required this.name,
    this.quantity,
    this.quality,
    super.key,
  });

  final Widget name;
  final Widget? quantity;
  final Widget? quality;

  @override
  Widget build(BuildContext context) {
    // Bonus and other shared ingredient hosts need the same narrow/enlarged
    // reflow as Planner; quality controls must not squeeze the name to zero.
    return LayoutBuilder(
      builder: (context, constraints) {
        final inlineQuality =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(330);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(child: name),
                if (quantity != null) ...[const SizedBox(width: 6), quantity!],
                if (inlineQuality && quality != null) ...[
                  const SizedBox(width: 6),
                  quality!,
                ],
              ],
            ),
            if (!inlineQuality && quality != null) ...[
              const SizedBox(height: 5),
              quality!,
            ],
          ],
        );
      },
    );
  }
}

class CompactPlannerAction extends StatelessWidget {
  const CompactPlannerAction({
    required this.label,
    required this.icon,
    required this.expanded,
    required this.onPressed,
    this.tooltip,
    super.key,
  });
  final String label;
  final Widget icon;
  final bool expanded;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = context.visualTheme;
    final button = Semantics(
      expanded: expanded,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: theme.palette.text,
          iconColor: theme.palette.primary,
          backgroundColor: expanded
              ? Color.alphaBlend(
                  theme.palette.primary.withAlpha(35),
                  theme.palette.surfaceRaised,
                )
              : theme.palette.surfaceInset.withAlpha(155),
          side: BorderSide(
            color: expanded
                ? theme.palette.primary.withAlpha(155)
                : theme.palette.trimBright.withAlpha(110),
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: theme.typography.body.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: icon,
        label: Text(label),
        onPressed: onPressed,
      ),
    );
    return tooltip == null
        ? button
        : AppTooltip(message: tooltip!, child: button);
  }
}
