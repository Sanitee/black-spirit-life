import 'package:flutter/material.dart';

import '../../domain/formatting/compact_quantity.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/opportunities/opportunity_card_reading.dart';
import '../../visual/components/app_tooltip.dart';
import '../../visual/visual.dart';
import '../opportunities/opportunity_craft_card_material.dart';

/// A shortage uses the same material, type and spacing as availability pills.
class MissingCountBadge extends _QuantityCountBadge {
  const MissingCountBadge({
    required double missing,
    super.textKey,
    super.emphasized,
    super.key,
  }) : super(value: missing);
  double get missing => value;
  @override
  String get title => 'Missing';
  @override
  OpportunityStockTone get tone => missing > 0
      ? OpportunityStockTone.outOfStock
      : OpportunityStockTone.available;
}

class MissingIngredientMark extends StatelessWidget {
  const MissingIngredientMark({required this.hint, super.key});

  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = context.visualTheme;
    final ink = OpportunityCraftCardMaterial.forSpec(
      theme,
      OpportunityStockTone.outOfStock,
    ).badgeInk;
    return AppTooltip(
      message: hint,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.palette.surfaceInset,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.remove_circle_outline, size: 18, color: ink),
      ),
    );
  }
}

/// Required quantity is neutral: it is neither owned nor missing stock.
class NeedCountBadge extends _QuantityCountBadge {
  const NeedCountBadge({required double need, super.emphasized, super.key})
    : super(value: need);
  @override
  String get title => 'Need';
  @override
  OpportunityStockTone get tone => OpportunityStockTone.unknown;
}

/// Keep a shopping quantity exact so the player can enter it in the market.
class BuyCountBadge extends _QuantityCountBadge {
  const BuyCountBadge({required double quantity, super.emphasized, super.key})
    : super(value: quantity);
  @override
  String get title => 'Buy';
  @override
  String get label => '$title ${formatQuantity(value)}';
  @override
  OpportunityStockTone get tone => OpportunityStockTone.unknown;
}

/// An exact quantity to order, distinct from other buyers' existing orders.
class PreorderCountBadge extends BuyCountBadge {
  const PreorderCountBadge({
    required super.quantity,
    super.emphasized,
    super.key,
  });
  @override
  String get title => 'Preorder';
}

abstract class _QuantityCountBadge extends StatelessWidget {
  const _QuantityCountBadge({
    required this.value,
    this.textKey,
    this.emphasized = false,
    super.key,
  });
  final double value;
  final Key? textKey;
  final bool emphasized;
  String get title;
  OpportunityStockTone get tone;

  String get label => '$title ${formatCompactQuantity(value)}';
  TextStyle style(BuildContext context) =>
      context.visualTheme.typography.meta.copyWith(
        fontSize: 14,
        fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
        fontStyle: FontStyle.normal,
      );

  double preferredWidth(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style.merge(style(context)),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 14;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title ${formatQuantity(value)}',
      excludeSemantics: true,
      child: ItemStatusBadge(
        label,
        tone: tone,
        textKey: textKey,
        style: style(context),
      ),
    );
  }
}

/// Short non-numeric item notices share the quantity badge material.
class ItemStatusBadge extends StatelessWidget {
  const ItemStatusBadge(
    this.label, {
    this.tone = OpportunityStockTone.mixed,
    this.textKey,
    this.style,
    super.key,
  });
  final String label;
  final OpportunityStockTone tone;
  final Key? textKey;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) {
    final material = OpportunityCraftCardMaterial.forSpec(
      context.visualTheme,
      tone,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: material.badgeFill,
        border: Border.all(color: material.badgeInk.withAlpha(100)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label,
        key: textKey,
        maxLines: 1,
        softWrap: false,
        style:
            (style ??
                    context.visualTheme.typography.meta.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontStyle: FontStyle.normal,
                    ))
                .copyWith(color: material.badgeInk),
      ),
    );
  }
}
