import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/opportunities/recipe_experience.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart'
    as saved;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CatalogSnapshot catalog;
  setUpAll(() {
    catalog = const BundledCatalogParser().parseBytes(
      File('assets/data/app-data.json').readAsBytesSync(),
    );
  });

  test(
    'production checksum, shipped identities and cooking EXP are retained',
    () {
      expect(catalog.sourceSha256, productionCatalogSha256);
      expect(catalog.sourceByteCount, productionCatalogByteCount);
      for (final (name, id) in const [
        ('Moodle Gukbap', '820856'),
        ('Dalbeol Gukbap', '820857'),
        ('Byeot County Gukbap', '820858'),
      ]) {
        final recipe = catalog.cooking.items[name]!;
        expect(recipe.marketId, id);
        expect(experienceFor(recipe, CraftMode.cooking)?.value, 1000);
      }
    },
  );

  if (!GukbapLab.enabled) {
    test('without both Lab and local Beta flags the catalog is unchanged', () {
      expect(catalog.totalItemCount, 1729);
      expect(catalog.totalIngredientRowCount, 3010);
      expect(catalog.cooking.items, isNot(contains('Special: Moodle Gukbap')));
      expect(catalog.processing.items, isNot(contains(GukbapLab.sauce)));
      expect(catalog.cooking.iconDataUris, isNot(contains(GukbapLab.broth)));
      expect(
        catalog.supportingData['vendorInfo'],
        isNot(contains(GukbapLab.sauce)),
      );
    });
    return;
  }

  PlanResult plan(
    String name, {
    CraftMode mode = CraftMode.cooking,
    Map<String, double> inventory = const {},
    Map<String, String> swaps = const {},
    bool bulk = false,
  }) => const PlannerAssembly().build(
    catalog: catalog,
    mode: mode,
    state: saved.ModeState(
      target: name,
      want: bulk ? 10 : 7,
      recipeVariantChoices: bulk ? {name: 'standard-10x'} : const {},
      bonusTarget: '',
      market: saved.MarketState(),
      appearance: saved.AppearanceSettings.defaultsFor(mode),
      cookingMastery: 3000,
      processingMastery: 3000,
      useMassProcessing: true,
      inventory: inventory,
      ignoreIngredientInventory: false,
      substituteChoices: swaps,
    ),
  );

  test('market identity, yellow grade and weight agree in both modes', () {
    final repository = CatalogRepository.cached(catalog);
    final rules = const PlannerAssembly().plannerRules(catalog.supportingData);
    final meals = GukbapLab.meals;
    const ids = [
      820856,
      820857,
      820858,
      821483,
      821484,
      821485,
      821489,
      821490,
      821491,
      821492,
      821493,
      821494,
    ];
    for (final entry in {
      for (final (index, meal) in meals.indexed) meal.name: ids[index],
      GukbapLab.broth: 821498,
      GukbapLab.sauce: 821499,
    }.entries) {
      final name = entry.key;
      final id = entry.value;
      final market = ids.contains(id) ? id.toString() : null;
      expect(
        repository.bundledMarketId(name.toUpperCase()),
        market,
        reason: name,
      );
      expect(rules.marketIds[name], market);
      expect(repository.itemIconGrade(name), 3);
      expect(repository.itemIconGradeById(id), 3);
      expect(rules.itemWeightIdFor(name), id.toString());
      expect(rules.itemWeightLtFor(name), 0.1);
      expect(rules.itemWeightLtFor('', itemId: id.toString()), 0.1);
      expect(catalog.cooking.items[name]!.marketId, market);
      if (name.startsWith('Special: ')) {
        expect(catalog.processing.items[name]!.marketId, market);
      }
    }
  });

  test(
    'all group 4 choices resolve one for one, with distinct market identities',
    () {
      final repository = CatalogRepository.cached(catalog);
      final rules = const PlannerAssembly().plannerRules(
        catalog.supportingData,
      );
      for (final (name, qty) in const [
        ('Moodle Gukbap', 3),
        ('Byeot County Gukbap', 2),
        ('Yukjo Gukbap', 5),
      ]) {
        final meat = catalog.cooking.items[name]!.ingredients.singleWhere(
          (i) => i.substituteGroup == 'BDO group 4',
        );
        expect(meat.options, hasLength(15));
        final ids = <String>{};
        for (final choice in meat.options) {
          ids.add(repository.bundledMarketId(choice)!);
          expect(rules.itemWeightLtFor(choice), 0.03, reason: choice);
          expect(repository.iconDataUri(CraftMode.cooking, choice), isNotEmpty);
          final result = plan(
            name,
            swaps: {'recipe:$name:BDO group 4': choice},
          );
          expect(
            result.steps.last.ingredients
                .singleWhere((i) => i.name == choice)
                .need,
            qty * 7,
          );
        }
        expect(ids, hasLength(15));
      }
    },
  );

  test('all six Specials support the separate regional 10x recipe', () {
    for (final meal in GukbapLab.meals.where((m) => m.special)) {
      for (final mode in [CraftMode.processing, CraftMode.cooking]) {
        final bulk = plan(meal.name, mode: mode, bulk: true);
        final step = bulk.steps.singleWhere((step) => step.name == meal.name);
        expect(step.count, 1, reason: meal.name);
        expect(step.produced, 10);
        expect(
          {for (final row in step.ingredients) row.name: row.need},
          {
            meal.baseName: 10,
            GukbapLab.sauce: meal.advanced ? 20 : 10,
            GukbapLab.batchSauce: 1,
          },
        );
      }
    }
  });
  test('all twelve meals use the single bowl default at max mastery', () {
    final repository = CatalogRepository.cached(catalog);
    expect(GukbapLab.meals, hasLength(12));
    expect(catalog.cooking.auditedCraftableCount, 173 + 9);
    expect(catalog.processing.auditedCraftableCount, 711 + 6);
    for (final meal in GukbapLab.meals) {
      final name = meal.name;
      final recipe = catalog.cooking.items[name]!;
      if (meal.advanced || meal.special) {
        expect(recipe.marketId, GukbapLab.bowlIds[name]!.toString());
        expect(repository.bundledMarketId(name), recipe.marketId);
        expect(
          experienceFor(recipe, CraftMode.cooking)?.value,
          meal.special ? null : 1000,
        );
        expect(recipe.method, meal.method);
      }
      expect(
        repository.iconDataUri(CraftMode.cooking, name),
        startsWith('data:image/'),
      );
      final step = plan(name).steps.singleWhere((step) => step.name == name);
      expect(step.count, 7, reason: name);
      expect(step.produced, 7);
      expect(
        {for (final item in step.ingredients) item.name: item.need},
        meal.ingredients.map((key, qty) => MapEntry(key, qty * 7)),
        reason: name,
      );
      if (meal.special) {
        final simple = plan(name, mode: CraftMode.processing);
        expect(simple.steps.single.count, 7);
        expect(simple.steps.single.batchSize, 1);
        expect(
          simple.missing.singleWhere((item) => item.name == meal.baseName).need,
          7,
        );
        expect(
          simple.missing
              .singleWhere((item) => item.name == GukbapLab.sauce)
              .market
              .total,
          meal.advanced ? 14000000 : 7000000,
        );
        for (final item in [name, ...meal.ingredients.keys]) {
          expect(
            repository.iconDataUri(CraftMode.processing, item),
            startsWith('data:image/'),
          );
        }
      }
    }
  });

  test('a saved group 4 meat choice still overrides the Pork tie break', () {
    const name = 'Moodle Gukbap';
    final result = plan(name, swaps: {'recipe:$name:BDO group 4': 'Wolf Meat'});
    expect(
      result.steps.last.ingredients
          .singleWhere((i) => i.name == 'Wolf Meat')
          .need,
      21,
    );
  });

  test(
    'owned bowls cut cooking costs and NPC totals include only missing units',
    () {
      final result = plan(
        'Special: Bukpo Gukbap',
        inventory: {'Bukpo Gukbap': 5, GukbapLab.broth: 1, GukbapLab.sauce: 3},
      );
      expect(
        result.steps.singleWhere((step) => step.name == 'Bukpo Gukbap').count,
        2,
      );
      final rules = const PlannerAssembly().plannerRules(
        catalog.supportingData,
      );
      final repository = CatalogRepository.cached(catalog);
      for (final (name, price, amount) in const [
        (GukbapLab.broth, 2500000, 3),
        (GukbapLab.sauce, 1000000, 11),
      ]) {
        expect(rules.vendorInfo[name]?.vendor, 'Big Auntie');
        expect(rules.vendorInfo[name]?.price, price);
        expect(repository.npcPurchasePrices[name.toLowerCase()], price);
        expect(repository.bundledMarketId(name), isNull);
        expect(
          repository.iconDataUri(CraftMode.cooking, name),
          startsWith('data:image/png'),
        );
        final missing = result.missing.singleWhere((item) => item.name == name);
        expect(missing.missing, amount);
        expect(missing.market.status, 'vendor');
        expect(missing.market.total, price * amount);
      }
    },
  );
}
