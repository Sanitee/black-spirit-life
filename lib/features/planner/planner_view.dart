import 'package:flutter/material.dart';

import '../../app/state/planner_application_controller.dart';
import '../../visual/visual.dart';
import 'planner_command_geometry.dart';
import 'planner_contracts.dart';
import 'planner_estimate_comparison.dart';
import 'planner_keys.dart';
import 'planner_light_controls.dart';
import 'planner_quantity_layout.dart';
import 'planner_shared.dart';

class PlannerView extends StatelessWidget {
  const PlannerView({
    required this.controller,
    required this.externalActions,
    super.key,
  });

  final ModeFeatureController controller;
  final PlannerExternalActions externalActions;

  @override
  Widget build(BuildContext context) {
    final denseLayout = context.visualTheme.usesDenseSplitLayout;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        controller.contentState,
        controller.plan,
        controller.expandedSteps,
      ]),
      builder: (context, _) {
        final plan = controller.plan.value;
        final completedPlan = controller.completedPlan;
        return Semantics(
          container: true,
          explicitChildNodes: true,
          label: '${controller.mode.label} Planner',
          child: PlannerQuantityLayout(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _PlannerCommandBand(
                  controller: controller,
                  externalActions: externalActions,
                ),
                SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(11) > 15
                      ? MediaQuery.textScalerOf(context).scale(11) * 2.5 + 10
                      : denseLayout
                      ? 44
                      : 33,
                  child: controller.marketBatches.isEmpty
                      ? PlannerEstimateComparison(controller: controller)
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: AppTextAction(
                            key: const ValueKey('planner-clear-split'),
                            semanticLabel: 'Return to saved recipe choices',
                            tooltip: 'Return to saved recipe choices',
                            onPressed: () =>
                                controller.setMarketBatches(const []),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Market Picks  ·  ${controller.marketBatches.length} batches',
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.close, size: 16),
                              ],
                            ),
                          ),
                        ),
                ),
                Expanded(
                  child: PlannerPlanColumns(
                    actionKey: PlannerActionKeys.p21,
                    controller: controller,
                    plan: plan,
                    completedPlan: completedPlan,
                    externalActions: externalActions,
                    allowCompletion: true,
                    queueTitle: 'Craft Queue',
                    needTitle: 'Need First',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlannerCommandBand extends StatelessWidget {
  const _PlannerCommandBand({
    required this.controller,
    required this.externalActions,
  });

  final ModeFeatureController controller;
  final PlannerExternalActions externalActions;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final ledger = spec.isIlluminatedLedger;
    final denseLayout = spec.usesDenseSplitLayout;
    final bodyFontSize = spec.typography.body.fontSize ?? 14.0;
    final textScale =
        MediaQuery.textScalerOf(context).scale(bodyFontSize) / bodyFontSize;
    final state = controller.state.value;
    final targetChooser = PlannerTargetChooser(
      controller: controller,
      semanticLabel: 'Choose recipe',
      recentScope: 'main',
      actionKey: PlannerActionKeys.p01,
      controlHeight: denseLayout ? null : plannerStandardCommandControlHeight,
      target: PlannerCommandTarget(
        value: state.target,
        names: controller.craftableNames,
        onSelected: controller.selectTarget,
      ),
    );
    final Widget targetField = denseLayout
        ? targetChooser
        : ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: plannerStandardCommandControlHeight,
            ),
            child: targetChooser,
          );
    final recipes = AppButton(
      key: PlannerActionKeys.p03,
      role: ledger ? AppButtonRole.primary : AppButtonRole.secondary,
      minimumSize: Size(
        denseLayout ? 112 : 102,
        denseLayout ? 48 : plannerStandardCommandControlHeight,
      ),
      semanticLabel: 'Recipes',
      onPressed: () => externalActions.openRecipeBook(
        RecipeBookRequest(
          controller: controller,
          context: RecipeBookCallingContext.planner,
          allowedTargets: controller.craftableNames,
        ),
      ),
      child: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AppVectorGlyph('book', size: 16),
            SizedBox(width: 7),
            Text('Recipes'),
          ],
        ),
      ),
    );
    final amountWidth = plannerAmountFieldWidth(
      context,
      state.want,
      minimum: (denseLayout ? 78 : 86) * (textScale > 1.25 ? textScale : 1),
    );
    final extraAmountWidth = amountWidth - (denseLayout ? 78 : 86);
    final amount = PlannerNumberField(
      value: state.want,
      width: amountWidth,
      semanticLabel: 'Requested amount',
      actionKey: PlannerActionKeys.p02,
      minimumHeight: denseLayout ? null : plannerStandardCommandControlHeight,
      onCommit: controller.commitAmount,
    );
    final rebuild = AppButton(
      key: PlannerActionKeys.p04,
      role: AppButtonRole.primary,
      minimumSize: denseLayout
          ? const Size.square(36)
          : const Size(48, plannerStandardCommandControlHeight),
      padding: EdgeInsets.zero,
      semanticLabel: 'Build or recalculate plan',
      tooltip: 'Recalculate',
      onPressed: () {
        controller.recalculate();
        externalActions.ensurePrices?.call(controller);
      },
      child: const AppVectorGlyph('calc', size: 23),
    );

    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: AppSurface(
        // Dense full themes place authored controls directly on their workspace
        // material. Standard deliberately keeps its surrounding glass band.
        role: denseLayout ? AppSurfaceRole.layout : AppSurfaceRole.commandBand,
        padding: denseLayout
            ? const EdgeInsets.all(12)
            : const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        semanticLabel: 'Planner commands',
        child: LayoutBuilder(
          builder: (context, constraints) {
            final targetWidth = plannerTargetFieldWidth(context, state.target);
            final standardTargetWidth = targetWidth < 390 ? 390.0 : targetWidth;
            final extraTargetWidth = standardTargetWidth - 390;
            final pairWidth = PlannerLightControls.pairWidth(context);
            final buttonSize = PlannerLightControls.buttonSize(context);
            final denseHeight = buttonSize + 18 > 72 ? buttonSize + 18 : 72.0;
            final toggles = PlannerLightControls(
              fullAmount: state.ignoreTargetInventory,
              useInventory: !state.ignoreIngredientInventory,
              onFullAmountChanged: controller.setFullTargetAmount,
              onUseInventoryChanged: (value) =>
                  controller.setIgnoreOwnedIngredients(!value),
              feedbackWidth: constraints.maxWidth < 360
                  ? constraints.maxWidth
                  : 360,
            );
            final rightMinimum = 190 + pairWidth + extraAmountWidth;
            if (denseLayout &&
                constraints.maxWidth >= 820 &&
                constraints.maxWidth >= targetWidth + 186 + 24 + rightMinimum &&
                textScale <= 1.25) {
              final available = constraints.maxWidth - 24;
              final preferred = targetWidth + 186;
              final normal = available * .48;
              final recipeWidth = (preferred > normal ? preferred : normal)
                  .clamp(0.0, available - rightMinimum);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: recipeWidth,
                    child: SizedBox(
                      height: denseHeight,
                      child: LayoutBuilder(
                        builder: (context, leftConstraints) => Stack(
                          children: <Widget>[
                            const Positioned(
                              left: 64,
                              top: 0,
                              child: _CommandLabel('Recipe'),
                            ),
                            Positioned(
                              left: 0,
                              top: 18,
                              width: 54,
                              height: 54,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: PlannerItemIcon(
                                  controller: controller,
                                  name: state.target,
                                  size: 54,
                                ),
                              ),
                            ),
                            Positioned(
                              left: 64,
                              right: 122,
                              top: 18,
                              height: 48,
                              child: targetField,
                            ),
                            Positioned(
                              right: 0,
                              top: 18,
                              width: 112,
                              height: 48,
                              child: recipes,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: SizedBox(
                        height: denseHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Positioned(
                              left: 0,
                              top: 0,
                              width: amountWidth,
                              child: const _CommandLabel('Amount'),
                            ),
                            Positioned(
                              left: 0,
                              top: 18,
                              width: amountWidth + 8,
                              height: 54,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: amountWidth,
                                  height: 38,
                                  child: amount,
                                ),
                              ),
                            ),
                            Positioned(
                              left: amountWidth + 20,
                              top: 18,
                              width: 68,
                              height: 54,
                              child: Center(
                                child: SizedBox(
                                  width: 68,
                                  height: 48,
                                  child: rebuild,
                                ),
                              ),
                            ),
                            Positioned(right: 0, top: 18, child: toggles),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }
            if (!denseLayout &&
                constraints.maxWidth >=
                    786 + extraTargetWidth + extraAmountWidth + pairWidth &&
                textScale <= 1.25) {
              return SizedBox(
                // Labels and the compact controls consume the whole band. The
                // fields also pass this height into InputDecorator, preventing
                // an unpainted lower strip from reading as a drop shadow.
                height: buttonSize + 21 > 70 ? buttonSize + 21 : 70,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    const Positioned(
                      left: 70,
                      top: 1,
                      child: _CommandLabel('Recipe'),
                    ),
                    Positioned(
                      left: 608 + extraTargetWidth,
                      top: 1,
                      child: _CommandLabel('Amount'),
                    ),
                    Positioned(
                      left: 0,
                      top: 23,
                      width: 58,
                      height: plannerStandardCommandControlHeight,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: PlannerItemIcon(
                          controller: controller,
                          name: state.target,
                          size: plannerStandardCommandControlHeight,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 70,
                      top: 23,
                      width: standardTargetWidth,
                      height: plannerStandardCommandControlHeight,
                      child: targetField,
                    ),
                    Positioned(
                      left: 472 + extraTargetWidth,
                      top: 23,
                      width: 102,
                      height: plannerStandardCommandControlHeight,
                      child: recipes,
                    ),
                    Positioned(
                      left: 608 + extraTargetWidth,
                      top: 23,
                      width: amountWidth,
                      height: plannerStandardCommandControlHeight,
                      child: amount,
                    ),
                    Positioned(
                      left: 706 + extraTargetWidth + extraAmountWidth,
                      top: 23,
                      width: 48,
                      height: plannerStandardCommandControlHeight,
                      child: rebuild,
                    ),
                    Positioned(right: 0, top: 21, child: toggles),
                  ],
                ),
              );
            }
            if (constraints.maxWidth >=
                    1100 + extraTargetWidth + extraAmountWidth &&
                textScale <= 1.5) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  PlannerItemIcon(
                    controller: controller,
                    name: state.target,
                    size: 54,
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: standardTargetWidth,
                    child: _LabeledControl(label: 'Recipe', child: targetField),
                  ),
                  const SizedBox(width: 12),
                  recipes,
                  const SizedBox(width: 12),
                  _LabeledControl(label: 'Amount', child: amount),
                  const SizedBox(width: 10),
                  SizedBox(width: 48, height: 48, child: rebuild),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: toggles,
                    ),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PlannerItemIcon(
                      controller: controller,
                      name: state.target,
                      size: 54,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _LabeledControl(
                        label: 'Recipe',
                        child: targetField,
                      ),
                    ),
                    const SizedBox(width: 8),
                    recipes,
                  ],
                ),
                const SizedBox(height: 8),
                if (constraints.maxWidth >= pairWidth + amountWidth + 90)
                  Row(
                    children: <Widget>[
                      _LabeledControl(label: 'Amount', child: amount),
                      const SizedBox(width: 7),
                      rebuild,
                      const SizedBox(width: 9),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: toggles,
                        ),
                      ),
                    ],
                  )
                else ...[
                  Row(
                    children: [
                      Flexible(
                        child: _LabeledControl(label: 'Amount', child: amount),
                      ),
                      const SizedBox(width: 7),
                      rebuild,
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerRight, child: toggles),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LabeledControl extends StatelessWidget {
  const _LabeledControl({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[_CommandLabel(label), const SizedBox(height: 3), child],
  );
}

class _CommandLabel extends StatelessWidget {
  const _CommandLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final ledger = spec.isIlluminatedLedger;
    return Text(
      label.toUpperCase(),
      style: spec.typography.label.copyWith(
        color: ledger
            ? const Color(0xFF6F501F)
            : spec.isWater
            ? spec.palette.primaryBright
            : spec.isSakuraNightGarden
            ? spec.palette.trimBright
            : const Color(0xFFD7C783),
        fontSize: spec.usesDenseSplitLayout ? 11 : 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
