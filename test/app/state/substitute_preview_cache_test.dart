import 'dart:io';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/planner/planner_review_projection_test.dart' as fixture;

void main() {
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final sample in [
    (CraftMode.processing, 'Magical Shard'),
    (CraftMode.cooking, 'Beer'),
    (CraftMode.alchemy, 'Elixir of Concentration'),
  ]) {
    test(
      'cached substitutes follow current plan inputs for ${sample.$2}',
      () async {
        final app = fixture.controller(catalog, sample.$1, sample.$2, 2000);
        addTearDown(app.dispose);
        final mode = app.active;
        final ingredient = mode.recipes[sample.$2]!.ingredients.firstWhere(
          (entry) => entry.options.length > 1,
        );
        final options = ingredient.options.take(3).toList();
        final parent = sample.$2;
        final mutations = <void Function()>[
          () {},
          () => mode.commitInventory(options.first, '123'),
          () => mode.commitAmount('249'),
          () => mode.setIgnoreOwnedIngredients(true),
          () => mode.setIgnoreOwnedIngredients(false),
          () => mode.updateState(
            (s) => s.copyWith(ignoreTargetInventory: !s.ignoreTargetInventory),
          ),
          () => mode.updateState(
            (s) => s.copyWith(
              market: MarketState(
                prices: {for (final name in options) name: 100},
                preorderPrices: {options.first: 110},
                stock: {options.first: 1},
              ),
            ),
          ),
          () => mode.updateState(
            (s) => s.copyWith(
              ingredientGrades: {'recipe:$parent:${ingredient.name}': 'high'},
            ),
          ),
          () => mode.selectSubstitute(
            parentName: parent,
            ingredient: ingredient,
            selection: options.last,
          ),
          () => mode.updateState((s) => s.copyWith(completedSteps: {parent})),
          () => mode.updateState((s) => s.copyWith(completedSteps: {})),
          () {
            final variants = mode.recipes[parent]!.variants;
            if (variants.isNotEmpty) {
              mode.updateState(
                (s) => s.copyWith(
                  recipeVariantChoices: {parent: variants.last.id},
                ),
              );
            }
          },
          () => mode.updateState(
            (s) => s.copyWith(
              recipeEdits: {
                parent: RecipeState(
                  type: sample.$1.key,
                  ingredients: [
                    IngredientState(
                      name: ingredient.name,
                      quantity: ingredient.quantity * 2,
                      options: ingredient.options,
                      substituteGroup: ingredient.substituteGroup,
                      substituteRatios: ingredient.substituteRatios,
                    ),
                  ],
                ),
              },
            ),
          ),
          () => mode.updateState((s) => s.copyWith(recipeEdits: {})),
          () => mode.updateState((s) => s.copyWith(target: '')),
        ];
        for (final mutate in mutations) {
          mutate();
          final before = app.documentSnapshot.toJson();
          final planBefore = mode.plan.value;
          for (final option in options) {
            final source = mode.state.value.copyWith(
              substituteChoices: {
                ...mode.state.value.substituteChoices,
                app.assembly.engine.substituteChoiceKey(parent, ingredient):
                    option,
              },
            );
            final plan = app.assembly.engine.buildPlan(
              mode: sample.$1,
              recipes: mode.recipes,
              state: app.assembly.plannerState(
                source,
                includeReopenedCrafts: true,
              ),
              rules: app.plannerRules,
            );
            final input = plan.steps
                .where((step) => step.name == parent)
                .expand((step) => step.ingredients)
                .where((row) => row.original == ingredient.name)
                .firstOrNull;
            final name = input?.name ?? option;
            final missing = plan.missing
                .where((row) => row.name == name)
                .firstOrNull;
            final expected = (
              name: name,
              owned: source.inventory[name] ?? 0.0,
              missing: missing?.missing ?? input?.missing ?? 0.0,
              needed: missing?.need ?? input?.need ?? 0.0,
            );
            for (var repeat = 0; repeat < 2; repeat++) {
              expect(
                mode.previewSubstituteAmounts(
                  parentName: parent,
                  ingredient: ingredient,
                  selection: option,
                ),
                expected,
              );
            }
          }
          expect(app.documentSnapshot.toJson(), before);
          expect(mode.plan.value, same(planBefore));
        }
      },
    );
  }
}
