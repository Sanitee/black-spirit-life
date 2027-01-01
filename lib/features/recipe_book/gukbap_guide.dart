import 'package:flutter/material.dart';

import '../../domain/formatting/planner_formatters.dart';
import '../../domain/gukbap_lab.dart';
import '../../domain/models/craft_mode.dart';
import '../../shared/overlays/anchored_popover.dart';
import '../../visual/components/sculpted_panel.dart';
import '../../visual/visual.dart';
import '../planner/planner_map_quick_lookup.dart';
import '../shared/mode_item_icon.dart';
import '../shared/profile_game_icon.dart';
import 'recipe_book_controller.dart';
import 'recipe_book_item_info.dart';
import 'recipe_book_item_info_view.dart';

/// The icon owns the reference hover. The entire bowl accepts a right-click.
/// Special bowls can occur in two modes, so follow the Recipe Book's route.
class GukbapActions {
  const GukbapActions({
    required this.controller,
    required this.onTarget,
    this.onUseFormula,
    this.anchorKey,
  });

  final RecipeBookController controller;
  final void Function(String, CraftMode) onTarget;
  final ValueChanged<RecipeBookFormula>? onUseFormula;

  final Key? Function(String name, bool hero)? anchorKey;

  Widget artwork(String name, double size, {bool hero = false}) =>
      RecipeBookItemInfoHover(
        controller: controller,
        name: name,
        mode: CraftMode.cooking,
        onUseFormula: onUseFormula,
        beside: true,
        child: ModeItemIcon(
          key: anchorKey?.call(name, hero),
          controller: controller.modeController.owner.modes[CraftMode.cooking]!,
          name: name,
          size: size,
          catalogRepository: controller.catalogRepository,
        ),
      );

  Widget menu(String name, Widget child, {Key? key}) {
    final route = controller.previewRoutesFor(name).firstOrNull;
    if (route == null) return child;
    return PlannerMapQuickLookupRegion(
      key: key ?? ValueKey('gukbap-target:$name'),
      stableId: 'gukbap-target:$name',
      materialName: name,
      externalActions: null,
      onSetPlannerTarget: () => onTarget(name, route.mode),
      child: child,
    );
  }
}

class GukbapGuideButton extends StatelessWidget {
  const GukbapGuideButton({
    required this.controller,
    required this.onTarget,
    super.key,
  });
  final RecipeBookController controller;
  final void Function(String, CraftMode) onTarget;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    Widget icon(String name, double size) => ModeItemIcon(
      controller: controller.modeController.owner.modes[CraftMode.cooking]!,
      name: name,
      size: size,
      catalogRepository: controller.catalogRepository,
    );
    return AnchoredPopover(
      overlayId: 'gukbap-guide',
      preferredWidth: 498 * scale.clamp(1.0, 1.65),
      maximumHeight: MediaQuery.sizeOf(context).height * .87,
      consumeOutsideTap: true,
      anchorBuilder: (context, toggle, showing) => AppButton(
        key: const ValueKey('gukbap-guide-open'),
        role: AppButtonRole.ingredientToggle,
        onPressed: toggle,
        selected: showing,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon('Bukpo Gukbap', 26),
            const SizedBox(width: 7),
            const Text('Gukbap guide'),
          ],
        ),
      ),
      popoverBuilder: (context, close) => SculptedPanel(
        title: 'Gukbap guide',
        translucent: true,
        onClose: close,
        body: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: GukbapLevelTable(
            actions: GukbapActions(
              controller: controller,
              onTarget: (name, mode) {
                close();
                onTarget(name, mode);
              },
            ),
            hitButton: (i, child) {
              final name = GukbapLab.meals[i].name;
              return Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: ValueKey('gukbap-guide:$name'),
                  borderRadius: BorderRadius.circular(9),
                  onTap: () {
                    final route = controller.previewRoutesFor(name).firstOrNull;
                    if (route == null) return;
                    close();
                    controller.openPreview(name, mode: route.mode);
                  },
                  child: child,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One level chart for item search and the Recipe Book. Each surface keeps
/// its own focus, navigation and scroll behaviour.
class GukbapLevelTable extends StatelessWidget {
  const GukbapLevelTable({
    required this.hitButton,
    required this.actions,
    this.selected,
    this.selectedKey,
    super.key,
  });

  final Widget Function(int, Widget) hitButton;
  final GukbapActions actions;
  final int? selected;
  final Key? selectedKey;

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final p = spec.palette;
    final meals = GukbapLab.meals;
    final stats = meals.map((meal) => meal.stat).toSet().length;
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final label = spec.typography.body.copyWith(
      fontSize: 13,
      color: p.text,
      fontWeight: FontWeight.w700,
      height: 1.18,
    );
    final fine = spec.typography.meta.copyWith(
      fontSize: 12,
      color: p.textMuted,
      height: 1.2,
    );
    Widget heading(String name, String note) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        children: [
          Text(name, style: label, textAlign: TextAlign.center),
          const SizedBox(height: 2),
          Text(note, style: fine, textAlign: TextAlign.center),
        ],
      ),
    );
    Widget cell(int i) {
      final meal = meals[i];
      final amount = '+${formatQuantity(meal.xp.toDouble())}';
      return actions.menu(
        meal.name,
        hitButton(
          i,
          Semantics(
            key: i == selected ? selectedKey : null,
            label: '${meal.name}, ${meal.stat} ${meal.levels}, $amount EXP',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
              child: Column(
                children: [
                  actions.artwork(meal.name, 40),
                  const SizedBox(height: 3),
                  Text(
                    meal.baseName.replaceFirst(' Gukbap', ''),
                    textAlign: TextAlign.center,
                    style: label,
                  ),
                  Text(amount, style: label.copyWith(color: p.primaryBright)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Fitness EXP',
              style: spec.typography.section.copyWith(
                fontSize: 19,
                color: p.text,
              ),
            ),
            Text('Max Lv. 70', style: fine),
          ],
        ),
        const SizedBox(height: 4),
        Table(
          columnWidths: {0: FixedColumnWidth(78 * scale)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              children: [
                heading('Level', 'Gukbap'),
                for (final meal in meals.take(stats))
                  heading(meal.stat, meal.benefit),
              ],
            ),
            for (var i = 0; i < meals.length; i += stats)
              TableRow(
                decoration: BoxDecoration(
                  color: meals[i].special
                      ? null
                      : p.surfaceRaised.withAlpha(96),
                  borderRadius: BorderRadius.circular(9),
                ),
                children: [
                  heading(
                    meals[i].levels,
                    meals[i].special ? 'Special' : 'Regular',
                  ),
                  for (var j = 0; j < stats; j++) cell(i + j),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const ProfileIcon(artwork: ProfileArtwork.hourglass, size: 17),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                selected == null
                    ? '4 h cooldown per stat'
                    : meals[selected!].sharedCooldown,
                style: fine,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
