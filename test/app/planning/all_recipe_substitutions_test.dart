import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/catalog/temporarily_archived_items.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/ingredient_quality.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart'
    as planner;
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const app = PlannerAssembly();
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  ModeState fresh(CraftMode mode) => ModeState(
    target: '',
    bonusTarget: '',
    market: MarketState(),
    appearance: AppearanceSettings.defaultsFor(mode),
  );

  test(
    'all selectable inputs use whole pieces and agree across selection paths',
    () {
      // Independent one-craft quantities from PC material groups, recipe tables
      // and item descriptions. Unsettled alternatives have no numeric fixture.
      final cases =
          jsonDecode(
                File(
                  'test/fixtures/reviewed_substitution_quantities.json',
                ).readAsStringSync(),
              )
              as List;
      final references = <String, Map<String, dynamic>>{
        for (final record in cases.cast<Map<String, dynamic>>())
          for (final key in (record['slots'] as List).cast<String>())
            key: record['quantities'] as Map<String, dynamic>,
      };
      final rules = app.plannerRules(catalog.supportingData);
      for (final mode in CraftMode.values) {
        final recipes = app.assembleRecipes(
          catalog: catalog.forMode(mode),
          mode: mode,
          state: fresh(mode),
          supportingData: catalog.supportingData,
          sharedMetadata: catalog.alchemy.metadata,
          processingRecipes: catalog.processing.items,
        );
        for (final recipe in recipes.values.where(
          (r) =>
              r.isCraftable &&
              !isTemporarilyArchivedItem(r.name, itemId: r.marketId),
        )) {
          for (final String? variant
              in recipe.variants.isEmpty
                  ? <String?>[null]
                  : recipe.variants.map((v) => v.id)) {
            final formula = recipe.resolveVariant(variant);
            final variants = <String, String>{recipe.name: ?variant};
            final preview = app.engine.prepareIngredientPreview(
              recipes: recipes,
              rules: rules,
              state: planner.PlannerState(
                target: recipe.name,
                want: 1,
                recipeVariantChoices: variants,
              ),
            );
            for (final input in formula.ingredients) {
              final key = [
                mode.key,
                recipe.name,
                variant ?? 'default',
                input.name,
              ].join('|');
              final actual = <String, double>{};
              for (final base in {input.name, ...input.options}) {
                final grades = ingredientQualityProfile(
                  rules: rules,
                  parentIsProcessing: formula.type == 'processing',
                  ingredientName: base,
                ).grades;
                for (final grade in {'normal', ...grades}) {
                  final pick = preview.preview(
                    state: planner.PlannerState(
                      target: recipe.name,
                      want: 1,
                      recipeVariantChoices: variants,
                      substituteChoices: {
                        app.engine.substituteChoiceKey(recipe.name, input):
                            base,
                      },
                      ingredientGrades: {
                        app.engine.gradeChoiceKey(recipe.name, input.name):
                            grade,
                      },
                    ),
                    parentName: recipe.name,
                    ingredient: input,
                  );
                  if (pick.grade != grade || pick.baseName != base) continue;
                  expect(
                    pick.need,
                    greaterThan(0),
                    reason: '$key / ${pick.name}',
                  );
                  expect(
                    pick.need,
                    pick.need.ceilToDouble(),
                    reason: '$key / ${pick.name}',
                  );
                  expect(
                    actual.putIfAbsent(pick.name, () => pick.need),
                    pick.need,
                    reason: '$key / ${pick.name} via $grade',
                  );
                }
              }
              final expected = references.remove(key);
              if (expected != null) {
                for (final entry in expected.entries) {
                  expect(
                    actual[entry.key],
                    entry.value,
                    reason: '$key / ${entry.key}',
                  );
                }
              }
            }
          }
        }
      }
      expect(
        references.keys,
        isEmpty,
        reason: 'Previously verified recipe slots disappeared.',
      );
    },
  );
  test('catalog grade buttons point to the matching item grades', () {
    final rules = app.plannerRules(catalog.supportingData);
    final iconGrades = catalog.supportingData['itemIconGrades'] as Map;
    final groups = (catalog.alchemy.metadata['substituteWorthGroups'] as Map)
        .values
        .cast<Map<String, Object?>>();
    final families = <String>{};
    for (final entry in rules.qualityConversions.entries) {
      final base = entry.key;
      final high = entry.value.high;
      if (high == null) continue;
      final special = entry.value.special!;
      expect(iconGrades[high.name.toLowerCase()], 1, reason: high.name);
      expect(iconGrades[special.name.toLowerCase()], 2, reason: special.name);
      if (!base.endsWith(' Mushroom')) continue;
      final big = 'Big ${base.replaceFirst('Fortune Teller', 'Fortune')}';
      families.add(big);
      expect(catalog.alchemy.items[big]!.qualityGrade, isNull);
      expect(catalog.alchemy.items[high.name]!.qualityGrade, 'high');
      expect(iconGrades[big.toLowerCase()], 0);
      expect(groups.any((g) => g[base] == 1 && g[big] == 3), isTrue);
      final names = [base, big, high.name, special.name];
      expect(
        names.map((n) => rules.marketIds[n]).whereType<String>().toSet(),
        hasLength(4),
      );
      for (final name in names) {
        expect(rules.itemWeightLtFor(name), .1, reason: name);
      }
    }
    expect(families, hasLength(13));
    expect(rules.qualityConversions, isNot(contains('Dry Mane Gras')));
  });

  test('Elixir of Fury keeps Big separate from the green Dwarf Mushroom', () {
    const mode = CraftMode.alchemy;
    const target = 'Elixir of Fury';
    const base = 'Dwarf Mushroom';
    const big = 'Big Dwarf Mushroom';
    final rules = app.plannerRules(catalog.supportingData);
    final recipes = app.assembleRecipes(
      catalog: catalog.alchemy,
      mode: mode,
      state: fresh(mode),
      supportingData: catalog.supportingData,
    );
    final input = recipes[target]!.ingredients.firstWhere(
      (i) => i.name == base,
    );
    expect(input.options, [base, big]);
    final preview = app.engine.prepareIngredientPreview(
      recipes: recipes,
      rules: rules,
      state: planner.PlannerState(target: target),
    );
    for (final (option, grade, expected, id, quantity) in [
      (base, 'normal', base, '5409', 4),
      (base, 'high', 'High-Quality Dwarf Mushroom', '5452', 1),
      (base, 'special', 'Special Dwarf Mushroom', '5472', 1),
      (big, 'normal', big, '5428', 2),
      (big, 'high', big, '5428', 2),
    ]) {
      final pick = preview.preview(
        state: planner.PlannerState(
          target: target,
          substituteChoices: {
            app.engine.substituteChoiceKey(target, input): option,
          },
          ingredientGrades: {app.engine.gradeChoiceKey(target, base): grade},
        ),
        parentName: target,
        ingredient: input,
      );
      expect(pick.name, expected);
      expect(rules.marketIds[pick.name], id);
      expect(pick.need, quantity);
    }

    // Auto compares the price for a full craft at each item's own stock.
    const high = 'High-Quality Dwarf Mushroom';
    const special = 'Special Dwarf Mushroom';
    for (final (bigStock, highStock, expected) in [
      (2.0, 1.0, big),
      (1.0, 1.0, high),
      (1.0, 0.0, special),
    ]) {
      final pick = preview.preview(
        state: planner.PlannerState(
          target: target,
          marketPrices: const {base: 1000, big: 300, high: 700, special: 900},
          marketStock: {base: 4, big: bigStock, high: highStock, special: 1},
        ),
        parentName: target,
        ingredient: input,
      );
      expect(pick.name, expected);
    }
  });

  test(
    'two Cheese Gratin crafts require six Potato Dough, or ten Wheat Dough',
    () {
      const mode = CraftMode.cooking;
      final formula = catalog.cooking.items['Cheese Gratin']!;
      final dough = formula.ingredients.firstWhere(
        (s) => s.name == 'Corn Dough',
      );
      final unitYield = app.engine.outputPerCraft(
        recipe: formula,
        state: app.plannerState(fresh(mode)),
      );
      for (final (item, expected) in [
        ('Potato Dough', 6),
        ('Wheat Dough', 10),
      ]) {
        final plan = app.build(
          catalog: catalog,
          mode: mode,
          state: ModeState(
            target: formula.name,
            want: (2 * unitYield).floor(),
            bonusTarget: '',
            appearance: AppearanceSettings.defaultsFor(mode),
            market: MarketState(),
            substituteChoices: {
              app.engine.substituteChoiceKey(formula.name, dough): item,
            },
          ),
        );
        final batch = plan.steps.singleWhere(
          (step) => step.name == formula.name,
        );
        expect(batch.count, 2);
        expect(
          batch.ingredients.singleWhere((row) => row.name == item).need,
          expected,
        );
      }
    },
  );
}
