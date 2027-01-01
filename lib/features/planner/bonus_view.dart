import 'package:flutter/material.dart';

import '../../app/state/planner_application_controller.dart';
import '../../domain/models/craft_mode.dart';
import '../../domain/state/state_copy.dart';
import '../../visual/components/studio_finish.dart' show studioTrial;
import '../../visual/visual.dart';
import 'planner_command_geometry.dart';
import 'planner_contracts.dart';
import 'planner_keys.dart';
import 'planner_shared.dart';

class BonusView extends StatefulWidget {
  const BonusView({
    required this.controller,
    required this.externalActions,
    super.key,
  });

  final ModeFeatureController controller;
  final PlannerExternalActions externalActions;

  @override
  State<BonusView> createState() => _BonusViewState();
}

class _BonusViewState extends State<BonusView> {
  int _rebuildRevision = 0;

  bool _selectBonusTarget(String name) {
    final pool = widget.controller.bonusTargets;
    String? match;
    for (final candidate in pool) {
      if (_sameName(candidate, name)) {
        match = candidate;
        break;
      }
    }
    if (match == null) return false;
    widget.controller.updateState(
      (state) => state.copyWith(bonusTarget: match),
      immediate: true,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.mode == CraftMode.processing) {
      return const SizedBox.shrink();
    }
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.controller.state,
        if (studioTrial)
          widget.controller.bonusCompleted
        else
          widget.controller.expandedSteps,
      ]),
      builder: (context, _) {
        final state = widget.controller.state.value;
        final pool = widget.controller.bonusTargets;
        final target = widget.controller.resolveBonusTarget(pool);
        final denseLayout = context.visualTheme.usesDenseSplitLayout;
        final plan = studioTrial
            ? widget.controller.bonusPlan
            : widget.controller.owner.assembly.build(
                catalog: widget.controller.owner.catalog,
                mode: widget.controller.mode,
                state: state,
                targetOverride: target,
                wantOverride: state.bonusWant,
              );
        final planScrollIdentity = (
          _rebuildRevision,
          plan.target.trim().toLowerCase(),
          studioTrial ? null : plan.want,
        );
        return Semantics(
          container: true,
          explicitChildNodes: true,
          label: '${widget.controller.mode.label} Bonus Recipes',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _BonusCommandBand(
                key: const ValueKey<String>('bonus-command-band'),
                controller: widget.controller,
                externalActions: widget.externalActions,
                pool: pool,
                target: target,
                onTargetSelected: _selectBonusTarget,
                onRebuild: () => setState(() => _rebuildRevision += 1),
              ),
              SizedBox(
                key: const ValueKey<String>('bonus-command-gap'),
                height: denseLayout ? 24 : 48,
              ),
              Expanded(
                child: pool.isEmpty
                    ? _BonusEmpty(
                        mode: widget.controller.mode,
                        showEditor: widget.controller.advancedEditorEnabled,
                      )
                    : PlannerPlanColumns(
                        key: const ValueKey<String>('bonus-plan-columns'),
                        actionKey: BonusActionKeys.b07,
                        controller: widget.controller,
                        plan: plan,
                        scrollResetIdentity: planScrollIdentity,
                        externalActions: widget.externalActions,
                        allowCompletion: studioTrial,
                        bonusPlan: true,
                        queueTitle: 'Craft Queue',
                        needTitle: 'Need First',
                        queueCountNoun: plan.steps.length == 1
                            ? 'step'
                            : 'steps',
                        standardQueueFlex: 106,
                        standardNeedFlex: 94,
                        allowMarketActions: false,
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BonusCommandBand extends StatelessWidget {
  const _BonusCommandBand({
    required this.controller,
    required this.externalActions,
    required this.pool,
    required this.target,
    required this.onTargetSelected,
    required this.onRebuild,
    super.key,
  });

  static const _choiceHeight = 56.0;
  static const _choiceGap = 8.0;

  final ModeFeatureController controller;
  final PlannerExternalActions externalActions;
  final List<String> pool;
  final String target;
  final SelectPlannerTarget onTargetSelected;
  final VoidCallback onRebuild;

  // Measure the actual name and frame together. Preserve three direct
  // choices when they fit and the searchable field on narrower screens.
  _BonusChoices? _choices(BuildContext context, double available) {
    if (!studioTrial || pool.length < 2) return null;
    for (final compact in [false, true]) {
      final style = TextStyle(
        fontSize: compact ? 15 : 16,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      );
      final size = compact ? 42.0 : 44.0;
      final gap = compact ? 7.0 : 10.0;
      final padding = compact
          ? const EdgeInsets.only(left: 5, right: 8)
          : const EdgeInsets.only(left: 8, right: 16);
      final widths = [
        for (final name in pool)
          plannerCommandTextWidth(
                context,
                name,
                context.visualTheme.typography.button.merge(style),
              ).ceilToDouble() +
              size +
              gap +
              padding.horizontal +
              3,
      ];
      final total =
          widths.fold(0.0, (a, b) => a + b) + _choiceGap * (pool.length - 1);
      if (total <= available) {
        return (
          widths: widths,
          total: total,
          style: style,
          size: size,
          gap: gap,
          padding: padding,
        );
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final state = controller.state.value;
    final spec = context.visualTheme;
    final ledger = spec.isIlluminatedLedger;
    final denseLayout = spec.usesDenseSplitLayout;
    final compactDenseText =
        denseLayout && MediaQuery.textScalerOf(context).scale(1) <= 1.25;
    final targetField = pool.isEmpty
        ? _NoBonusTarget(mode: controller.mode)
        : PlannerTargetChooser(
            controller: controller,
            semanticLabel: 'Bonus recipe target',
            recentScope: 'bonus',
            actionKey: BonusActionKeys.b01,
            controlHeight: denseLayout
                ? null
                : plannerStandardCommandControlHeight,
            target: PlannerCommandTarget(
              value: target,
              names: pool,
              onSelected: onTargetSelected,
            ),
          );
    final recipes = AppButton(
      key: BonusActionKeys.b03,
      role: ledger ? AppButtonRole.primary : AppButtonRole.secondary,
      minimumSize: const Size(0, plannerStandardCommandControlHeight),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      onPressed: pool.isEmpty
          ? null
          : () => externalActions.openRecipeBook(
              RecipeBookRequest(
                controller: controller,
                context: RecipeBookCallingContext.bonus,
                allowedTargets: List<String>.unmodifiable(pool),
              ),
            ),
      child: _buttonContent('book', 'Recipes', scaleDown: compactDenseText),
    );
    final rebuild = denseLayout
        ? AppButton(
            key: BonusActionKeys.b04,
            role: ledger ? AppButtonRole.primary : AppButtonRole.secondary,
            minimumSize: const Size(0, plannerStandardCommandControlHeight),
            padding: EdgeInsets.zero,
            semanticLabel: 'Rebuild bonus plan',
            tooltip: 'Rebuild bonus plan',
            onPressed: pool.isEmpty ? null : onRebuild,
            child: const AppVectorGlyph('calc', size: 23),
          )
        : AppButton.icon(
            key: BonusActionKeys.b04,
            icon: const AppVectorGlyph('calc', size: 18),
            semanticLabel: 'Rebuild bonus plan',
            tooltip: 'Rebuild bonus plan',
            onPressed: pool.isEmpty ? null : onRebuild,
          );
    final editor = pool.isEmpty && controller.advancedEditorEnabled
        ? AppButton(
            key: BonusActionKeys.b06,
            minimumSize: const Size(0, plannerStandardCommandControlHeight),
            onPressed: () => controller.navigate('editor'),
            child: _buttonContent(
              'edit',
              'Recipe Editor',
              scaleDown: compactDenseText,
            ),
          )
        : null;
    return AppSurface(
      role: AppSurfaceRole.commandBand,
      semanticLabel: 'Bonus recipe commands',
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final enlargedText = textScale > 1.25;
          final fieldWidth = plannerTargetFieldWidth(context, target);
          final fieldGroupWidth = (fieldWidth + 70).clamp(
            490.0,
            double.infinity,
          );
          // Give longer Alchemy names room before falling back to search.
          final compactActions =
              studioTrial &&
              pool.length > 1 &&
              !enlargedText &&
              constraints.maxWidth < 1000;
          final recipesWidth = compactActions ? 108.0 : 122.0;
          final amountFieldWidth = plannerAmountFieldWidth(
            context,
            state.bonusWant,
          );
          final amountColumnWidth = amountFieldWidth + 8;
          final rebuildWidth = compactActions ? 54.0 : 68.0;
          const editorWidth = 206.0;
          final spacing = compactActions ? 9.0 : 13.0;
          final controlsWidth =
              recipesWidth +
              amountColumnWidth +
              rebuildWidth +
              spacing * 3 +
              (editor == null ? 0 : spacing + editorWidth);
          final quick = enlargedText
              ? null
              : _choices(context, constraints.maxWidth - controlsWidth);
          final showQuick = quick != null;
          final controlHeight = showQuick
              ? _choiceHeight
              : plannerStandardCommandControlHeight;
          final targetWidth = quick?.total ?? fieldGroupWidth;
          final referenceWidth = targetWidth + controlsWidth;
          if (enlargedText) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: constraints.maxWidth,
                  child: _targetGroup(context, targetField),
                ),
                const SizedBox(height: 10),
                _amountGroup(
                  context,
                  state.bonusWant,
                  (86 * textScale)
                      .clamp(amountFieldWidth, double.infinity)
                      .clamp(0, constraints.maxWidth)
                      .toDouble(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 112),
                      child: recipes,
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: plannerStandardCommandControlHeight,
                      ),
                      child: rebuild,
                    ),
                    if (editor != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 150),
                        child: editor,
                      ),
                  ],
                ),
              ],
            );
          }
          final denseTargetWidth = fieldWidth + 70 + 122;
          final denseRightWidth =
              8.0 +
              4 +
              amountColumnWidth +
              12 +
              48 +
              (editor == null ? 0 : 12 + 176);
          if (!showQuick &&
              ((editor != null && constraints.maxWidth < 760) ||
                  (denseLayout &&
                      constraints.maxWidth <
                          denseTargetWidth + 24 + denseRightWidth) ||
                  (!denseLayout && constraints.maxWidth < referenceWidth))) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Expanded(child: _targetGroup(context, targetField)),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 106,
                      height: plannerStandardCommandControlHeight,
                      child: recipes,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Flexible(
                      child: SizedBox(
                        width: amountColumnWidth,
                        child: _amountGroup(
                          context,
                          state.bonusWant,
                          amountFieldWidth,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 52,
                      height: plannerStandardCommandControlHeight,
                      child: rebuild,
                    ),
                    if (editor != null) ...[
                      const Spacer(),
                      SizedBox(
                        width: 156,
                        height: plannerStandardCommandControlHeight,
                        child: editor,
                      ),
                    ],
                  ],
                ),
              ],
            );
          }
          if (denseLayout && !showQuick) {
            final available = constraints.maxWidth - 24;
            final normal = available * .48;
            final width =
                (normal > denseTargetWidth ? normal : denseTargetWidth).clamp(
                  0.0,
                  available - denseRightWidth,
                );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: width,
                  child: Column(
                    key: const ValueKey<String>('bonus-command-target'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _fieldLabel(context, 'Bonus Target'),
                      const SizedBox(height: 5),
                      SizedBox(
                        height: _targetIconSize(context),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Expanded(
                              child: _targetControlRow(context, targetField),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 112,
                              height: plannerStandardCommandControlHeight,
                              child: recipes,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8, right: 4),
                    child: Column(
                      key: const ValueKey<String>('bonus-command-amount'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _fieldLabel(context, 'Amount'),
                        const SizedBox(height: 5),
                        SizedBox(
                          height: _targetIconSize(context),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: <Widget>[
                              SizedBox(
                                width: amountColumnWidth,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _amountControl(
                                    context,
                                    state.bonusWant,
                                    amountFieldWidth,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 48,
                                height: plannerStandardCommandControlHeight,
                                child: rebuild,
                              ),
                              if (editor != null) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: SizedBox(
                                      width: 176,
                                      height:
                                          plannerStandardCommandControlHeight,
                                      child: editor,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }
          // Preserve the single desktop command row. Its target field may
          // yield width, but every action must remain inside the viewport.
          final availableRowWidth = constraints.maxWidth < referenceWidth
              ? constraints.maxWidth
              : referenceWidth;
          final referenceControls = SizedBox(
            width: availableRowWidth,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                SizedBox(
                  width: targetWidth - (referenceWidth - availableRowWidth),
                  child: _targetGroup(context, targetField, choices: quick),
                ),
                SizedBox(width: spacing),
                SizedBox(
                  width: recipesWidth,
                  height: controlHeight,
                  child: recipes,
                ),
                SizedBox(width: spacing),
                SizedBox(
                  width: amountColumnWidth,
                  child: _amountGroup(
                    context,
                    state.bonusWant,
                    amountFieldWidth,
                    matchButtonHeight: showQuick,
                  ),
                ),
                SizedBox(width: spacing),
                SizedBox(
                  width: rebuildWidth,
                  height: controlHeight,
                  child: rebuild,
                ),
                if (editor != null) ...[
                  SizedBox(width: spacing),
                  SizedBox(
                    width: editorWidth,
                    height: plannerStandardCommandControlHeight,
                    child: editor,
                  ),
                ],
              ],
            ),
          );
          return Align(
            alignment: Alignment.bottomLeft,
            child: referenceControls,
          );
        },
      ),
    );
  }

  Widget _targetGroup(
    BuildContext context,
    Widget targetField, {
    _BonusChoices? choices,
  }) => Column(
    key: const ValueKey<String>('bonus-command-target'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      _fieldLabel(context, 'Bonus Target'),
      const SizedBox(height: 5),
      if (choices == null)
        _targetControlRow(context, targetField)
      else
        Row(
          key: BonusActionKeys.b01,
          children: [
            for (final (i, name) in pool.indexed) ...[
              if (i > 0) const SizedBox(width: _choiceGap),
              SizedBox(
                height: _choiceHeight,
                width: choices.widths[i],
                child: AppButton(
                  key: ValueKey('bonus-quick:$name'),
                  role: AppButtonRole.modeSelector,
                  selected: name == target,
                  padding: choices.padding,
                  semanticLabel: 'Bonus recipe $name',
                  onPressed: () {
                    if (name != target && onTargetSelected(name)) {
                      controller.rememberRecipeChoice('bonus', name);
                    }
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PlannerItemIcon(
                        controller: controller,
                        name: name,
                        size: choices.size,
                      ),
                      SizedBox(width: choices.gap),
                      Flexible(child: Text(name, style: choices.style)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
    ],
  );

  Widget _targetControlRow(BuildContext context, Widget targetField) => Row(
    children: <Widget>[
      SizedBox(
        width: 58,
        height: _targetIconSize(context),
        child: target.isEmpty
            ? SizedBox.square(dimension: _targetIconSize(context))
            : Align(
                child: PlannerItemIcon(
                  controller: controller,
                  name: target,
                  size: _targetIconSize(context),
                ),
              ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => Align(
            child: SizedBox(
              width: constraints.maxWidth.clamp(
                0.0,
                plannerTargetFieldWidth(
                  context,
                  target,
                ).clamp(390.0, double.infinity),
              ),
              height: _referenceControlHeight(context),
              child: targetField,
            ),
          ),
        ),
      ),
    ],
  );

  Widget _amountGroup(
    BuildContext context,
    num value,
    double width, {
    bool matchButtonHeight = false,
  }) => Column(
    key: const ValueKey<String>('bonus-command-amount'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      _fieldLabel(context, 'Amount'),
      const SizedBox(height: 5),
      Align(
        alignment: Alignment.centerLeft,
        child: _amountControl(
          context,
          value,
          width,
          matchButtonHeight: matchButtonHeight,
        ),
      ),
    ],
  );

  Widget _amountControl(
    BuildContext context,
    num value,
    double width, {
    bool matchButtonHeight = false,
  }) => SizedBox(
    height: matchButtonHeight
        ? _choiceHeight
        : _referenceControlHeight(context),
    child: PlannerNumberField(
      value: value,
      width: width,
      minimumHeight: matchButtonHeight
          ? _choiceHeight
          : context.visualTheme.usesDenseSplitLayout
          ? null
          : plannerStandardCommandControlHeight,
      semanticLabel: 'Bonus requested amount',
      actionKey: BonusActionKeys.b02,
      onCommit: (next) => controller.commitAmount(next, bonus: true),
    ),
  );

  double? _referenceControlHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.25
      ? null
      : context.visualTheme.usesDenseSplitLayout
      ? 38
      : plannerStandardCommandControlHeight;

  double _targetIconSize(BuildContext context) =>
      context.visualTheme.usesDenseSplitLayout
      ? 54
      : plannerStandardCommandControlHeight;

  Widget _fieldLabel(BuildContext context, String label) => Text(
    label.toUpperCase(),
    maxLines: 1,
    style: context.visualTheme.typography.label.copyWith(
      color: context.visualTheme.isIlluminatedLedger
          ? const Color(0xFF806633)
          : context.visualTheme.isIllustrated
          ? context.visualTheme.palette.trimBright
          : const Color(0xffd7c783),
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
    ),
  );

  Widget _buttonContent(String glyph, String label, {bool scaleDown = false}) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        AppVectorGlyph(glyph, size: 16),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
        ),
      ],
    );
    return scaleDown
        ? FittedBox(fit: BoxFit.scaleDown, child: content)
        : content;
  }
}

typedef _BonusChoices = ({
  List<double> widths,
  double total,
  TextStyle style,
  double size,
  double gap,
  EdgeInsets padding,
});

class _NoBonusTarget extends StatelessWidget {
  const _NoBonusTarget({required this.mode});

  final CraftMode mode;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final ledger = spec.isIlluminatedLedger;
    final sakura = spec.isSakuraNightGarden;
    final standard = context.standardVisual;
    return Semantics(
      liveRegion: true,
      label: 'No usable ${mode.label} bonus quest recipes',
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          gradient: ledger || spec.isWater
              ? spec.materials.surfaceRaised
              : sakura
              ? SakuraNightGardenSpec.raisedSurfaceGradient
              : StandardSpec.accentGlass(
                  standard.accentHue,
                  topAlpha: 54,
                  bottomAlpha: 18,
                  neon: standard.neon,
                ),
          borderRadius: BorderRadius.circular(
            ledger
                ? 2
                : sakura
                ? spec.geometry.fieldRadius
                : 6,
          ),
          border: Border.all(
            color: ledger
                ? spec.palette.trim.withAlpha(136)
                : sakura || spec.isWater
                ? spec.palette.trim.withAlpha(176)
                : StandardSpec.accentBrush(
                    standard.accentHue,
                    alpha: .32,
                    neon: standard.neon,
                  ),
          ),
        ),
        child: Text(
          'No bonus quest recipe data',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: spec.typography.body.copyWith(
            color: spec.palette.textMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _BonusEmpty extends StatelessWidget {
  const _BonusEmpty({required this.mode, required this.showEditor});

  final CraftMode mode;
  final bool showEditor;

  String get _pathMessage => switch (mode) {
    CraftMode.cooking => 'No bonus quest recipe matches the current filters.',
    CraftMode.processing =>
      'Bonus recipes are only available for Alchemy and Cooking.',
    CraftMode.alchemy =>
      'No alchemy bonus quest formulas are present in the current recipe '
          'data.${showEditor ? ' Add the quest recipe in Recipe Editor to plan it here.' : ''}',
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final denseLayout = context.visualTheme.usesDenseSplitLayout;
      final path = _BonusEmptyPanel(
        key: const ValueKey<String>('bonus-empty-path'),
        semanticLabel: 'Craft queue is empty',
        message: _pathMessage,
      );
      const missing = _BonusEmptyPanel(
        key: ValueKey<String>('bonus-empty-need'),
        semanticLabel: 'Need first is empty',
        message:
            'Bonus quest materials will appear here once a bonus quest recipe '
            'is available.',
      );
      if (constraints.maxWidth < 760) {
        return Column(
          children: <Widget>[
            Expanded(child: path),
            const SizedBox(height: 12),
            const Expanded(child: missing),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            flex: denseLayout ? 96 : 106,
            child: Padding(
              padding: EdgeInsets.only(right: denseLayout ? 12 : 0),
              child: path,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: denseLayout ? 104 : 94,
            child: Padding(
              padding: EdgeInsets.only(left: denseLayout ? 20 : 0),
              child: missing,
            ),
          ),
        ],
      );
    },
  );
}

class _BonusEmptyPanel extends StatelessWidget {
  const _BonusEmptyPanel({
    required this.semanticLabel,
    required this.message,
    super.key,
  });

  final String semanticLabel;
  final String message;

  @override
  Widget build(BuildContext context) => AppSurface(
    role: AppSurfaceRole.layout,
    semanticLabel: semanticLabel,
    padding: const EdgeInsets.all(12),
    child: Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: context.visualTheme.typography.body.copyWith(
          color: context.visualTheme.palette.textMuted,
        ),
      ),
    ),
  );
}

bool _sameName(String left, String right) =>
    left.trim().toLowerCase() == right.trim().toLowerCase();
