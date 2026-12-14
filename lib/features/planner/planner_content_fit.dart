import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/state/planner_application_controller.dart';
import '../../domain/formatting/compact_quantity.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../visual/visual.dart';

/// Content-dependent layout boundaries in unscaled Planner-body coordinates.
///
/// Call when the plan, theme, inventory or OS text settings change, not from
/// the zoom notifier. All queue steps and Need rows participate, including
/// lazily unmounted cards and collapsed ingredients. This never assembles a plan.
List<double> plannerQueueFitBreakpoints(
  BuildContext context,
  ModeFeatureController controller,
) {
  final spec = context.visualTheme;
  final dense = spec.usesDenseSplitLayout;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  final thresholds = <double>{};

  // PlannerPlanColumns: 12px central gap; queue flex 96/200 or 108/200.
  // Ingredient bands have 12px horizontal padding in all appearances.
  final queueFraction = dense ? .48 : .54;
  final queueInsets = dense ? 12 + 24 + 8 + 24 + 2.0 : 24 + 24.0;
  double bodyWidth(double cardContentWidth) =>
      12 + (cardContentWidth + queueInsets) / queueFraction;
  void addCardBoundary(double width) => thresholds.add(bodyWidth(width));

  final inherited = dense
      ? DefaultTextStyle.of(context).style.merge(spec.typography.body)
      : DefaultTextStyle.of(context).style;
  // Text widgets inherit Material's remaining metrics (notably letterSpacing),
  // while the ingredient/owned layout probes deliberately use raw TextSpans.
  final ingredientValueStyle = spec.typography.meta.copyWith(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    fontStyle: FontStyle.normal,
    color: spec.palette.text,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  final measurements = <(String, TextStyle), double>{};
  double measure(String text, TextStyle style) =>
      measurements.putIfAbsent((text, style), () {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: direction,
          textScaler: scaler,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      });

  final gradeAvailability = <(String, String), bool>{};
  for (final step in controller.plan.value.steps) {
    // The compact action bar has 8px card padding on each side, while
    // ingredient bands have 12px. Its batch heading stacks at 350 logical px.
    addCardBoundary(scaler.scale(350) - 8);
    for (final ingredient in step.ingredients) {
      final icon = dense ? 40.0 : 46.0;
      final rightInset = spec.isSakuraNightGarden
          ? SakuraQueueCornerAsset.authoredSize.width - 8
          : 18.0;
      final totalWidth =
          measure(formatQuantity(ingredient.need), ingredientValueStyle) +
          rightInset;
      // Planner's shared rows use plain quantities (showQuantityBadge: false).
      // Reserving the old badge's 12px could place the computed threshold above
      // an already-inline row, skip that boundary, then reflow it during zoom.
      // PlannerIngredientRowLayout's exact stacked-total branch.
      final totalBoundary = icon + 21 + scaler.scale(100) + totalWidth;
      addCardBoundary(totalBoundary);
      final hasGrades = gradeAvailability.putIfAbsent(
        (ingredient.parentName, ingredient.baseName),
        () => controller
            .availableIngredientGrades(
              parentName: ingredient.parentName,
              selectedName: ingredient.baseName,
            )
            .isNotEmpty,
      );
      if (!hasGrades) continue;
      // Identity receives the remaining Row width. A stacked total no longer
      // reserves its 10px gap or amount width on the identity's line.
      final renderedTotalWidth =
          measure(
            formatQuantity(ingredient.need),
            inherited.merge(ingredientValueStyle),
          ) +
          rightInset;
      final inlineBoundary = icon + 21 + renderedTotalWidth + scaler.scale(330);
      addCardBoundary(inlineBoundary);
      final stackedInlineBoundary = icon + 11 + scaler.scale(330);
      if (stackedInlineBoundary < totalBoundary) {
        addCardBoundary(stackedInlineBoundary);
      }
    }
  }
  // Need First uses the other column, a 48px icon and its 12px identity gap.
  // Its row padding/border is 22px dense or 30px Standard. Market accents are
  // paint-only and never change these insets.
  final needFraction = dense ? .52 : .46;
  final needInsets = dense ? 20 + 24 + 8 + 22.0 : 24 + 30.0;
  void addNeedBoundary(double width) =>
      thresholds.add(12 + (width + needInsets) / needFraction);
  // _OwnedDraftActions: fixed field, gap, and content-sized Add button. The
  // button replaces (does not merge) DefaultTextStyle; its child is a 13px
  // glyph, 4px gap and Add. Its default border is 1.15px for Sakura primary.
  final addWidth = math.max(
    dense ? 72.0 : 78.0,
    13 +
        4 +
        measure('Add', spec.typography.button) +
        24 +
        (spec.isSakuraNightGarden ? 2.3 : 2),
  );
  final actionsWidth = (dense ? 82 + 8 : 92 + 10) + addWidth;
  final sideBySide = 60 + scaler.scale(350);
  final rows = controller.plan.value.missing;
  if (rows.isNotEmpty) addNeedBoundary(sideBySide);
  final missingStyle = inherited.merge(
    spec.typography.body.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
  );
  for (final row in rows) {
    final width = measure(
      'Missing ${formatCompactQuantity(row.missing)}',
      missingStyle,
    );
    if (width + 60 < sideBySide) addNeedBoundary(width + 60);
    final inline = width + 60 + 16 + actionsWidth;
    if (inline >= sideBySide) addNeedBoundary(inline);
  }
  return thresholds.toList()..sort();
}
