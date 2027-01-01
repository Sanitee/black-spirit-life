import 'package:flutter/material.dart';

import '../../domain/catalog/item_name_presentation.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../visual/foundations/theme_spec.dart';

double plannerCommandTextWidth(
  BuildContext context,
  String text,
  TextStyle style,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Match the field's actual weight, grouping separators, padding and caret.
/// A five-digit order can outgrow the compact field at 125% text size.
double plannerAmountFieldWidth(
  BuildContext context,
  num amount, {
  double minimum = 78,
}) {
  final theme = Theme.of(context);
  final base = theme.useMaterial3
      ? theme.textTheme.bodyLarge!
      : theme.textTheme.titleMedium!;
  final width =
      plannerCommandTextWidth(
        context,
        formatGroupedEditableQuantity(amount.toDouble()),
        base.merge(
          context.visualTheme.typography.body.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ) +
      34;
  return width > minimum ? width.ceilToDouble() : minimum;
}

/// Actual TextField font, including Material's inherited letter spacing.
/// Leaves room for padding, the shared clear button, chevron, and caret.
double plannerTargetFieldWidth(BuildContext context, String name) {
  final spec = context.visualTheme;
  final theme = Theme.of(context);
  final base = theme.useMaterial3
      ? theme.textTheme.bodyLarge!
      : theme.textTheme.titleMedium!;
  return plannerCommandTextWidth(
        context,
        itemDisplayName(name),
        base.merge(
          spec.typography.body.copyWith(
            fontSize: spec.usesDenseSplitLayout ? 15 : 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ) +
      96;
}
