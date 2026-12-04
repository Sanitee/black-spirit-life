import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/catalog/temporarily_archived_items.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/afk_weight_calculator.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_engine.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart'
    show AfkWeightProfile;
import 'package:flutter_test/flutter_test.dart';

import 'afk_weight_estimates_test.dart' as weights;

void main() {
  const engine = PlannerEngine();
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  const methods = {
    'Shaking',
    'Grinding',
    'Chopping',
    'Drying',
    'Filtering',
    'Heating',
  };

  PlanResult plan(Recipe recipe, {bool mass = true, String? variant}) =>
      engine.buildPlan(
        mode: CraftMode.processing,
        recipes: {recipe.name: recipe},
        state: PlannerState(
          target: recipe.name,
          want: 100,
          processingMastery: 1700,
          useMassProcessing: mass,
          recipeVariantChoices: {recipe.name: ?variant},
        ),
      );

  test('every bundled processing formula batches only eligible methods', () {
    final coverage = <Map<String, Object?>>[];
    for (final recipe in catalog.processing.items.values.where(
      (r) => r.isCraftable,
    )) {
      for (final variant in <String?>[
        null,
        ...recipe.variants.map((v) => v.id),
      ]) {
        final active = recipe.resolveVariant(variant);
        final enabled = plan(recipe, variant: variant);
        final disabled = plan(recipe, mass: false, variant: variant);
        if (isTemporarilyArchivedItem(recipe.name, itemId: recipe.marketId)) {
          expect(enabled.steps, isEmpty, reason: recipe.name);
          expect(disabled.steps, isEmpty, reason: recipe.name);
          coverage.add({
            'name': recipe.name,
            'variant': variant,
            'status': 'archived; no queue step',
          });
          continue;
        }
        final step = enabled.steps.single;
        final ordinary = disabled.steps.single;
        final eligible =
            active.type == 'processing' && methods.contains(active.method);
        final label = '${recipe.name} / $variant / ${active.method}';
        expect(step.batchSize, eligible ? 212 : 1, reason: label);
        expect(
          step.batchCount,
          eligible ? (step.count / 212).ceilToDouble() : step.count,
          reason: label,
        );
        expect(ordinary.batchSize, 1, reason: label);
        expect(step.count, ordinary.count, reason: label);
        expect(step.produced, ordinary.produced, reason: label);
        expect(step.demand, ordinary.demand, reason: label);
        expect(
          step.ingredients.map((i) => (i.name, i.need)),
          ordinary.ingredients.map((i) => (i.name, i.need)),
          reason: label,
        );
        coverage.add({
          'name': recipe.name,
          'variant': variant,
          'method': active.method,
          'batchSize': step.batchSize,
        });
      }
    }
    expect(coverage.length, greaterThan(600));
    final output = Platform.environment['BSL_MASS_COVERAGE'];
    if (output != null) {
      File(
        output,
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(coverage));
    }
  });

  test('Ahkrad stays one crystal per craft', () {
    final step = plan(
      catalog.processing.items["Ah'krad Crystal"]!,
    ).steps.single;
    expect(step.count, 100);
    expect(step.produced, 100);
    expect(step.batchSize, 1);
  });

  test(
    'beast AP normal and bulk formulas retain their exact output and catalyst',
    () {
      final recipe =
          catalog.processing.items['Blessing of Mystic Beasts - All AP']!;
      for (final route in ['parchment', 'supreme-hide']) {
        final normal = plan(recipe, variant: route).steps.single;
        final bulk = plan(recipe, variant: '$route-10x').steps.single;
        expect(normal.count, 10);
        expect(bulk.count, 1);
        expect(normal.produced, 100);
        expect(bulk.produced, 100);
        expect(normal.batchSize, 1);
        expect(bulk.batchSize, 1);
        expect(
          bulk.ingredients
              .singleWhere((i) => i.name == 'Lightstone of Fire: Rage')
              .need,
          1,
        );
        expect(
          bulk.ingredients
              .singleWhere((i) => i.name == 'Black Stone Powder')
              .need,
          1,
        );
      }
    },
  );

  test(
    'mixed chain checks each step and preserves ingredients and results',
    () {
      final result = engine.buildPlan(
        mode: CraftMode.processing,
        recipes: {
          'Result': recipeFor('Simple Alchemy', input: 'Intermediate'),
          'Intermediate': recipeFor('Grinding', name: 'Intermediate'),
        },
        state: PlannerState(
          target: 'Result',
          want: 100,
          processingMastery: 1700,
          useMassProcessing: true,
        ),
      );
      expect(result.steps.singleWhere((s) => s.name == 'Result').batchSize, 1);
      expect(
        result.steps.singleWhere((s) => s.name == 'Intermediate').batchSize,
        212,
      );
      expect(result.steps.map((s) => s.count), everyElement(100));
      expect(result.steps.map((s) => s.produced), everyElement(100));
      expect(result.missing.single.need, 100);
    },
  );

  for (final method in <String?>[
    ...methods,
    'Simple Alchemy',
    'Simple Cooking',
    'Manufacture',
    'Item Reform',
    'NPC Exchange',
    'Quest Exchange',
    'Mineral Workshop',
    'Refinery Lv. 3',
    null,
    '',
    'Unknown',
  ]) {
    test(
      'AFK capacity and session reject invalid batch metadata for $method',
      () {
        final recipe = recipeFor(method);
        final session = const AfkWeightCalculator().calculateSessionPlan(
          mode: CraftMode.processing,
          step: weights.stepFor(count: 100, batch: 212),
          recipe: recipe,
          rules: PlannerRules(
            itemWeightIds: const {'Raw': '1', 'Result': '2'},
            itemWeightsLtById: const {'1': 1, '2': 1},
          ),
          profile: AfkWeightProfile(maximumWeightLt: 500, safetyBufferLt: 0),
          expectedOutputPerAttempt: 1,
        );
        final eligible = methods.contains(method);
        expect(session.maximumCapacity.safeAttempts, eligible ? 424 : 500);
        expect(session.maximumCapacity.safeMassBatches, eligible ? 2 : 0);
        expect(session.loads.single.attempts, 100);
        expect(session.loads.single.massBatches, eligible ? 1 : 0);
      },
    );
  }

  test('AFK small capacity remains usable for Simple Alchemy', () {
    final result = const AfkWeightCalculator().calculate(
      mode: CraftMode.processing,
      step: weights.stepFor(count: 100, batch: 212),
      recipe: recipeFor('Simple Alchemy'),
      rules: PlannerRules(
        itemWeightIds: const {'Raw': '1', 'Result': '2'},
        itemWeightsLtById: const {'1': 1, '2': 1},
      ),
      profile: AfkWeightProfile(maximumWeightLt: 100, safetyBufferLt: 0),
      expectedOutputPerAttempt: 1,
    );
    expect(result.safeAttempts, 100);
    expect(result.queueFits, isTrue);
  });

  test(
    'custom method whitespace and case normalize; an unknown method stays ordinary',
    () {
      expect(plan(recipeFor('  gRinDing  ')).steps.single.batchSize, 212);
      expect(plan(recipeFor('Thinning')).steps.single.batchSize, 212);
      expect(plan(recipeFor('Unknown')).steps.single.batchSize, 1);
      expect(plan(recipeFor(null)).steps.single.batchSize, 1);
    },
  );
}

Recipe recipeFor(
  String? method, {
  String name = 'Result',
  String input = 'Raw',
}) => Recipe(
  name: name,
  type: 'processing',
  baseOutput: .4,
  group: null,
  method: method,
  ingredients: [
    Ingredient(
      name: input,
      quantity: 1,
      options: const [],
      substituteGroup: null,
      substituteRatios: const {},
    ),
  ],
  marketId: null,
  sourceNote: null,
  vendor: null,
  location: null,
  npcPrice: 0,
  qualityBase: null,
  qualityGrade: null,
  outputMinimum: 1,
  outputMaximum: 1,
);
