import 'package:flutter/material.dart';

import '../../app/state/planner_application_controller.dart';
import '../../domain/catalog/item_name_presentation.dart';
import '../../domain/formatting/planner_formatters.dart';
import '../../domain/planner/planner_models.dart';
import '../../shared/overlays/anchored_popover.dart';
import '../../visual/visual.dart';
import 'planner_shared.dart';

typedef _Input = ({String name, int? owned, int? quantity});
typedef _Change = ({_Input quote, PlanStepIngredient? planned});

/// Compare direct ingredients only. Earlier steps can consume the same item
/// again, so their totals in Need First are not interchangeable with these.
List<_Change> _changes(PlannerInputEstimate estimate, PlanResult plan) {
  final step = plan.steps.where((s) => s.name == plan.target).firstOrNull;
  if (step == null) return const [];
  final rows = {for (final item in step.ingredients) item.original: item};
  final result = <_Change>[];
  for (final entry in estimate.inputs.entries) {
    final quote = entry.value;
    final planned = rows[entry.key];
    if (planned == null ||
        planned.name != quote.name ||
        (quote.quantity != null && quote.quantity != planned.need) ||
        (quote.owned != null &&
            quote.owned != planned.need - planned.missing) ||
        (planned.craftable && planned.missing > 0)) {
      result.add((quote: quote, planned: planned));
    }
  }
  return result;
}

class PlannerEstimateComparison extends StatelessWidget {
  const PlannerEstimateComparison({required this.controller, super.key});

  final ModeFeatureController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.inputEstimate,
    builder: (context, estimate, _) {
      if (estimate == null) return const SizedBox.shrink();
      final changes = _changes(estimate, controller.plan.value);
      if (changes.isEmpty) return const SizedBox.shrink();
      final spec = context.visualTheme;
      final source = estimate.source;
      final summary = changes.length == 1
          ? '1 ingredient differs'
          : '${changes.length} ingredients differ';
      return Align(
        alignment: Alignment.centerLeft,
        child: AnchoredPopover(
          overlayId: 'planner-estimate:${controller.mode.key}',
          alignEnd: false,
          preferredWidth: ItemDetailStyle.width(context) * 1.18,
          maximumHeight: 540,
          anchorBuilder: (context, toggle, showing) => AppTextAction(
            key: const ValueKey('compare-planner-estimate'),
            semanticLabel: 'Compare $source with Planner. $summary.',
            color: ItemDetailStyle.accent(spec),
            onPressed: toggle,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.compare_arrows_rounded, size: 19),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$source  ·  $summary',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(showing ? Icons.expand_less : Icons.expand_more, size: 18),
              ],
            ),
          ),
          popoverBuilder: (context, close) => AppSurface(
            key: const ValueKey('planner-estimate-detail'),
            role: AppSurfaceRole.tooltip,
            padding: const EdgeInsets.all(16),
            semanticLabel: 'Compare $source with Planner',
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: AnchoredPopoverDragRegion(
                          child: Text(
                            itemDisplayName(controller.plan.value.target),
                            style: ItemDetailStyle.title(spec),
                          ),
                        ),
                      ),
                      AppTextAction(
                        semanticLabel: 'Close comparison',
                        onPressed: close,
                        child: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _pair(
                    Text(
                      '$source estimate',
                      style: ItemDetailStyle.section(spec),
                    ),
                    Text('Planner', style: ItemDetailStyle.section(spec)),
                  ),
                  for (final change in changes) ...[
                    Divider(color: spec.palette.trim.withAlpha(96), height: 20),
                    _pair(
                      _quoted(context, change.quote),
                      _planned(context, change.planned),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    '$source used saved EU prices. Planner keeps your recipe settings.'
                    '${controller.plan.value.steps.length > 1 ? ' Need First also counts materials for earlier steps.' : ''}'
                    '${controller.state.value.ignoreIngredientInventory && changes.any((row) => (row.quote.owned ?? 0) > 0) ? ' Turn on Use inventory to count owned ingredients.' : ''}',
                    style: ItemDetailStyle.body(spec),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _pair(Widget left, Widget right) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: left),
      const SizedBox(width: 16),
      Expanded(child: right),
    ],
  );

  Widget _quoted(BuildContext context, _Input input) {
    final quantity = input.quantity, owned = input.owned;
    return _item(context, input.name, [
      if (owned != null && owned > 0) 'Use ${formatQuantity(owned.toDouble())}',
      if (quantity != null && owned == null)
        'Total ${formatQuantity(quantity.toDouble())}'
      else if (quantity != null && owned != null && quantity > owned)
        'Buy ${formatQuantity((quantity - owned).toDouble())}',
    ]);
  }

  Widget _planned(BuildContext context, PlanStepIngredient? item) {
    if (item == null) return const Text('—');
    return _item(context, item.name, [
      if (item.need > item.missing)
        'Use ${formatQuantity(item.need - item.missing)}',
      if (item.missing > 0)
        '${item.craftable ? 'Craft' : 'Need'} ${formatQuantity(item.missing)}',
    ]);
  }

  Widget _item(BuildContext context, String name, List<String> details) {
    final spec = context.visualTheme;
    return Row(
      children: [
        PlannerItemIcon(controller: controller, name: name, size: 34),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                itemDisplayName(name),
                style: ItemDetailStyle.ingredient(spec),
              ),
              if (details.isNotEmpty)
                Text(details.join(' · '), style: ItemDetailStyle.meta(spec)),
            ],
          ),
        ),
      ],
    );
  }
}
