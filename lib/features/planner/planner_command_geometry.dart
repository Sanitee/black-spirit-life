import 'package:flutter/material.dart';

import '../../domain/catalog/item_name_presentation.dart';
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
