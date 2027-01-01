import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  test(
    'Bonus swaps use the edited stack and never reuse the main preview',
    () async {
      final h = await ApplicationTestHarness.create(
        activeMode: CraftMode.cooking,
      );
      addTearDown(h.dispose);
      final mode = h.bundle.controller.active;
      const target = 'Grilled Bird Meat';
      mode.updateState(
        (s) => s.copyWith(
          target: 'Fruit Juice',
          bonusTarget: target,
          bonusWant: 5000,
          cookingMastery: 1894,
          inventory: const {'Chicken Meat': 4},
          ignoreIngredientInventory: false,
          substituteChoices: const {
            'recipe:Grilled Bird Meat:Bird Meat': 'Chicken Meat',
          },
        ),
      );
      final chicken = mode.bonusPlan.steps.single.ingredients.first;
      expect(
        mode.resizeFromIngredient(
          target: target,
          ingredient: chicken,
          units: 3003,
          bonus: true,
        ),
        isNull,
      );
      final slot = mode.recipeDefinition(target)!.ingredients.first;
      final original = mode.state.value;
      for (final bonus in [false, true, false, true]) {
        final result = mode.previewSubstituteAmounts(
          parentName: target,
          ingredient: slot,
          selection: 'Chicken Meat',
          bonus: bonus,
        );
        expect(result.needed, bonus ? 3002 : 0);
        expect(result.missing, bonus ? 2998 : 0);
        expect(result.owned, 4);
      }
      expect(mode.state.value, same(original));
      mode.toggleIngredients('Fruit Juice');
      final opened = mode.expandedSteps.value;
      expect(opened, isNotEmpty);
      mode.commitAmount('8000', bonus: true);
      expect(mode.expandedSteps.value, opened);
    },
  );

  test('A delayed edit cannot apply to the next bonus recipe', () async {
    final h = await ApplicationTestHarness.create(
      activeMode: CraftMode.cooking,
    );
    addTearDown(h.dispose);
    final mode = h.bundle.controller.active;
    mode.updateState((s) => s.copyWith(bonusTarget: 'Beer', bonusWant: 500));
    final grain = mode.bonusPlan.steps.single.ingredients.first;
    mode.updateState((s) => s.copyWith(bonusTarget: 'Grilled Bird Meat'));
    final before = mode.state.value;
    expect(
      mode.resizeFromIngredient(
        target: 'Beer',
        ingredient: grain,
        units: 2000,
        bonus: true,
      ),
      contains('changed'),
    );
    expect(mode.state.value, same(before));
  });

  for (final (craftMode, targets) in [
    (CraftMode.cooking, ['Beer', 'Grilled Bird Meat', 'Pickled Vegetables']),
    (
      CraftMode.alchemy,
      ['Clear Liquid Reagent', 'Pure Powder Reagent', "Clown's Blood"],
    ),
  ]) {
    test(
      'Every ${craftMode.key} bonus ingredient reaches its last whole craft',
      () async {
        final h = await ApplicationTestHarness.create(activeMode: craftMode);
        addTearDown(h.dispose);
        final mode = h.bundle.controller.active;
        for (final target in targets) {
          void reset() => mode.updateState(
            (s) => s.copyWith(
              bonusTarget: target,
              bonusWant: 500,
              inventory: const {},
            ),
          );
          reset();
          final baseline = mode.bonusPlan;
          for (final step in baseline.steps) {
            for (final row in step.ingredients) {
              reset();
              final input = mode.bonusPlan.steps
                  .singleWhere((s) => s.name == step.name)
                  .ingredients
                  .singleWhere((i) => i.original == row.original);
              int used() => mode.bonusPlan.steps
                  .expand((s) => s.ingredients)
                  .where((i) => i.name == input.name)
                  .fold(0, (n, i) => n + i.need.round());
              final limit = used() - 1;
              final label = '$target / ${step.name} / ${input.name}';
              expect(
                mode.resizeFromIngredient(
                  target: target,
                  ingredient: input,
                  units: limit,
                  bonus: true,
                ),
                isNull,
                reason: label,
              );
              expect(used(), lessThanOrEqualTo(limit), reason: label);
              mode.commitAmount(
                '${mode.state.value.bonusWant + 1}',
                bonus: true,
              );
              expect(used(), greaterThan(limit), reason: label);
            }
          }
        }
      },
    );
  }
}
