import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/resource_map_vendor_prices.dart';
import 'package:bdo_craft_planner_flutter/domain/catalog/temporarily_archived_items.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/ingredient_quality.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart'
    show PlannerRules;
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_worker_fixture.dart';

void main() {
  final bundle = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  const assembly = PlannerAssembly();
  final modes = <String, Map<String, Recipe>>{};
  for (final mode in CraftMode.values) {
    final assembled = assembly.assembleRecipes(
      catalog: bundle.forMode(mode),
      mode: mode,
      state: ModeState(
        target: '',
        bonusTarget: '',
        market: MarketState(),
        appearance: AppearanceSettings.defaultsFor(mode),
      ),
      supportingData: bundle.supportingData,
      sharedMetadata: bundle.alchemy.metadata,
      processingRecipes: bundle.processing.items,
    );
    modes[mode.key] = assembled;
  }
  final rules = assembly.plannerRules(
    bundle.supportingData,
    npcPurchasePrices: CatalogRepository.cached(bundle).npcPurchasePrices,
  );
  final catalog = RecipeWorkerCatalog.fromModes(modes, rules);
  final recipes = catalog.recipes;
  final map = BdoResourceMapDataset.fromJson(
    jsonDecode(
      File(
        'packages/bdo_map_core/assets/data/resource_map.json',
      ).readAsStringSync(),
    ),
  );
  final resources = RecipeWorkerResources(map);
  final shopPrices = <String, double>{};
  for (final listing in map.vendorListings) {
    if (map.vendorNpcsById[listing.vendorId]!.role == 'Crow Coin Exchange' ||
        listing.priceSilver <= 0) {
      continue;
    }
    final id = listing.itemId.toString();
    if ((shopPrices[id] ?? double.infinity) > listing.priceSilver) {
      shopPrices[id] = listing.priceSilver.toDouble();
    }
  }
  final shops = {
    ...shopPrices.keys,
    for (final e in rules.vendorInfo.entries)
      if (e.value.price > 0) ?rules.marketIds[e.key],
    for (final r in recipes.values)
      if (r.npcPrice > 0) ?r.marketId,
  };
  final overlap = {
    for (final r in map.resources)
      if (shops.contains(r.gameItemId.toString()) &&
          map.workerNodesForResource(r.id).isNotEmpty)
        r.id: r.name,
  };

  test('every shop and worker overlap is covered, including alternate names', () {
    expect(resourceMapVendorPrices, shopPrices);
    final sites = <String>{};
    for (final entry in overlap.entries) {
      sites.addAll(map.workerNodesForResource(entry.key).map((n) => n.id));
      expect(
        catalog.sourceFor(entry.value).npcPrice,
        greaterThan(0),
        reason: entry.value,
      );
    }
    expect(
      overlap.values,
      containsAll([
        'Arrow Mushroom',
        'Persimmon',
        'Strawberry',
        'Sunrise Herb',
      ]),
    );
    expect(catalog.sourceFor('Fortune Mushroom').npcPrice, 900);
    expect(catalog.sourceFor('Big Dwarf Mushroom').npcPrice, 0);
    expect(catalog.sourceFor('Void Sea Crystal').npcPrice, 0);
    expect(catalog.sourceFor('Birch Plank').npcPrice, 0);
    final all = RecipeWorkerCatalog({
      'Every shop item': workerRecipe('Every shop item', {
        for (final name in overlap.values) name: 1,
      }),
    }, rules);
    final route = all.workerRoutes('Every shop item', resources).single;
    expect(route, hasLength(overlap.length));
    expect(route.every((l) => l.vendor), isTrue);
    expect(resources.demands(route), isEmpty);
    // ignore: avoid_print
    print(
      'Checked ${overlap.length} shop items at ${sites.length} sites: ${overlap.values.join(', ')}',
    );
  });

  test(
    'every assembled formula uses its recorded doses, and every plan expands automatically',
    () {
      int formulas = 0, options = 0;
      for (final name in catalog.targets) {
        final original = recipes[name]!;
        for (final String? variant
            in original.variants.isEmpty
                ? <String?>[null]
                : original.variants.map((v) => v.id).toList()) {
          formulas++;
          final recipe = original.resolveVariant(variant);
          for (final slot in recipe.ingredients) {
            final expected = <String, double>{};
            bool available(String n) =>
                !rules.legacyUnavailableItems.contains(n) &&
                !isTemporarilyArchivedItem(
                  n,
                  itemId: recipes[n]?.marketId ?? rules.marketIds[n],
                );
            for (final base in {slot.name, ...slot.options}.where(available)) {
              expected[base] = slot.unitsPerCraft(base);
              if (recipe.type == 'processing' ||
                  recipeHasAuthoritativeQualityVariants(name)) {
                continue;
              }
              for (final grade in ingredientQualityAlternatives(
                rules: rules,
                ingredientName: base,
              )) {
                if (available(grade.name)) {
                  expected[grade.name] = slot.unitsPerCraft(
                    base,
                    qualityName: grade.name,
                    qualityValue: grade.ratio,
                  );
                }
              }
            }
            expect(
              catalog.ingredientAmounts(recipe, slot),
              expected,
              reason: '$name / ${slot.name}',
            );
            if (expected.length > 1) options += expected.length;
          }
        }
        final routes = catalog.workerRoutes(name, resources);
        expect(routes, isNotEmpty, reason: name);
        for (final route in routes) {
          expect(route, isNotEmpty, reason: name);
          for (final demand in resources.demands(route)) {
            expect(
              demand.resourceUnits.keys.where(overlap.containsKey),
              isEmpty,
              reason: '$name would spend CP on ${demand.name}',
            );
          }
          expect(
            route.every((l) => l.quantity.isFinite && l.quantity > 0),
            isTrue,
            reason: name,
          );
        }
      }
      // ignore: avoid_print
      print(
        'Checked ${catalog.targets.length} plans, $formulas formulas and $options substitute doses.',
      );
    },
  );
  test('a complete shop preparation wins over alternate grade formulas', () {
    final alternatives = RecipeWorkerCatalog.fromModes({
      'shop': {
        'Dish': workerRecipe('Dish', {'Arrow Mushroom': 4, 'Silver Azalea': 2}),
      },
      'worker': {
        'Dish': workerRecipe('Dish', {'Big Arrow Mushroom': 2, 'Barley': 1}),
      },
    }, rules);
    final route = alternatives.workerRoutes('Dish', resources).single;
    expect(
      route.map((l) => l.name),
      unorderedEquals(['Arrow Mushroom', 'Silver Azalea']),
    );
    expect(route.every((l) => l.vendor), isTrue);
    expect(resources.demands(route), isEmpty);
  });

  test(
    'a fixed grade stays eligible even if the ordinary mushroom is sold',
    () {
      final exact = RecipeWorkerCatalog({
        'Dish': workerRecipe('Dish', {'Big Arrow Mushroom': 1}),
      }, rules);
      final demands = resources.demands(
        exact.workerRoutes('Dish', resources).single,
      );
      expect(demands.single.resourceUnits.keys, ['item:5427']);
    },
  );

  test('one production site remains useful for a distinct non-shop output', () {
    final data = workerMap(sharedOutput: true);
    final source = RecipeWorkerCatalog({
      'Dish': workerRecipe('Dish', {'A': 1, 'B': 1}),
    }, PlannerRules(npcPurchasePrices: {'a': 25}));
    final resolver = RecipeWorkerResources(data);
    final demands = resolver.demands(
      source.workerRoutes('Dish', resolver).single,
    );
    expect(demands.single.name, 'B');
    final result = BdoRecipeWorkerAllocator(
      data: data,
      economics: workerEconomics(sharedOutput: true),
      demands: demands,
    ).allocate(3);
    expect(result.paths.keys, ['A0']);
    expect(result.spent, 3);
  });

  test('Cheese Gratin compares the five doughs at the correct grain rates', () {
    final routes = catalog.workerRoutes('Cheese Gratin', resources);
    final crops = routes
        .expand((r) => r)
        .firstWhere(
          (l) => l.name == 'Corn' && l.alternativeUnits.containsKey('Wheat'),
        );
    expect(
      crops.alternativeUnits.keys,
      containsAll(['Barley', 'Potato', 'Sweet Potato']),
    );
    expect(crops.alternativeUnits['Wheat'], closeTo(.6, 1e-10));
    final recipe = recipes['Cheese Gratin']!;
    final amounts = catalog.ingredientAmounts(
      recipe,
      recipe.ingredients.singleWhere((s) => s.name == 'Corn Dough'),
    );
    expect(amounts['Potato Dough'], 3);
    expect(amounts['Wheat Dough'], 5);
  });
  test('retains the applicable blood, bulk, and cross-skill formulas', () {
    final blood = recipes["Tyrant's Blood"]!;
    expect(
      catalog.ingredientAmounts(
        blood,
        blood.ingredients.singleWhere((s) => s.name == 'Bear Blood'),
      )['Tiger Blood'],
      2,
    );
    final blessing = recipes['Blessing of Mystic Beasts - Life Skill Mastery']!;
    expect(
      blessing
          .resolveVariant('supreme-hide-10x')
          .ingredients
          .map((s) => s.name),
      contains('Black Stone Powder'),
    );
    for (final name in ['Perfume of Tenacity', 'Elixir of Sharp Detection']) {
      expect(
        recipes[name]!.variants.map((v) => v.label),
        contains('Residence Alchemy'),
      );
    }
    expect(recipes['Fury Draught']!.variants, hasLength(2));
    expect(recipes['Butter']!.hasRecipeVariants, isFalse);
  });

  RecipeWorkerCatalog alternatives(
    Map<String, double> first,
    Map<String, double> second,
  ) {
    final a = workerRecipe('Dish', first), b = workerRecipe('Dish', second);
    return RecipeWorkerCatalog.fromModes({
      'second': {'Dish': b},
      'first': {'Dish': a},
    }, PlannerRules());
  }

  RecipeWorkerController open(
    RecipeWorkerCatalog source,
    BdoRecipeWorkerPreferences prefs, {
    ValueChanged<BdoRecipeWorkerPreferences>? save,
    double bWorkload = 1,
  }) => RecipeWorkerController(
    catalogBuilder: () => source,
    loadMap: () async => workerMap(),
    loadEconomics: () async => workerEconomics(bWorkload: bWorkload),
    initial: prefs,
    onSave: save ?? (_) {},
  );

  test(
    'a coupled preparation is chosen as a whole when its two inputs can be supplied',
    () async {
      final source = alternatives({'A': 4, 'Unmapped': 1}, {'A': 1, 'B': 1});
      final c = open(
        source,
        BdoRecipeWorkerPreferences(target: 'Dish', budget: 4),
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.error, isNull);
      expect(c.demands.map((d) => d.name), unorderedEquals(['A', 'B']));
      expect(c.demands.map((d) => d.quantity), everyElement(1));
      expect(c.plan!.spent, 4);
      expect(c.plan!.paths.keys, containsAll(['A0', 'B0']));
    },
  );

  test(
    'the budget chooses between different complete routes and preserves saved sites',
    () async {
      final source = alternatives({'A': 4}, {'A': 1, 'B': 1});
      BdoRecipeWorkerPreferences? saved;
      final c = open(
        source,
        BdoRecipeWorkerPreferences(target: 'Dish', budget: 3),
        save: (v) => saved = v,
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.error, isNull);
      expect(c.demands.single.name, 'A');
      await c.setBudget(4);
      expect(c.demands.map((d) => d.name), unorderedEquals(['A', 'B']));
      expect(c.plan!.nodeIds.where((n) => n == 'bridge'), hasLength(1));
      final restored = open(
        source,
        BdoRecipeWorkerPreferences.fromJson(saved!.toJson()),
      );
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.plan!.paths.keys, unorderedEquals(c.plan!.paths.keys));
      expect(restored.demands.map((d) => d.name), unorderedEquals(['A', 'B']));
    },
  );

  test(
    'an affordable substitute wins when the default node path is too expensive',
    () async {
      final source = alternatives({'A': 1}, {'B': 1});
      final c = RecipeWorkerController(
        catalogBuilder: () => source,
        loadMap: () async => workerMap(aSiteCp: 4),
        loadEconomics: () async => workerEconomics(),
        initial: BdoRecipeWorkerPreferences(target: 'Dish', budget: 3),
        onSave: (_) {},
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.error, isNull);
      expect(c.plan!.paths.keys, ['B0']);
      expect(c.plan!.spent, 3);
    },
  );
  test(
    'group and material additions compare the extra CP from the current plan',
    () {
      final allocator = BdoRecipeWorkerAllocator(
        data: workerMap(aSiteCp: 3, siteCosts: {'A0': 5}),
        economics: workerEconomics(bWorkload: 20),
        demands: [
          BdoWorkerRecipeDemand(
            id: 'grain',
            name: 'Grain',
            quantity: 1,
            resourceUnits: {'A': 1, 'B': 1},
          ),
        ],
      );
      final empty = allocator.restore(6, {});
      final group = allocator.add(empty, demandId: 'grain')!;
      expect(group.paths.keys, ['B0']);
      expect(group.spent, 3);
      final specific = allocator.add(
        empty,
        demandId: 'grain',
        resourceId: 'A',
      )!;
      expect(specific.paths.keys, ['A1']);
      expect(specific.spent, 5);
      final both = allocator.add(group, demandId: 'grain', resourceId: 'A')!;
      expect(both.paths.keys, ['B0', 'A1']);
      expect(both.spent, 6);
      expect(allocator.cheapestAdditions(both), isEmpty);
      expect(allocator.remove(both, 'grain', resourceId: 'B')!.paths.keys, [
        'A1',
      ]);
      expect(allocator.remove(both, 'grain', resourceId: 'A')!.paths.keys, [
        'B0',
      ]);
    },
  );

  test(
    'a shared production site contributes to both material counts and counts once in the group',
    () {
      final allocator = BdoRecipeWorkerAllocator(
        data: workerMap(sharedOutput: true),
        economics: workerEconomics(sharedOutput: true),
        demands: [
          BdoWorkerRecipeDemand(
            id: 'grain',
            name: 'Grain',
            quantity: 1,
            resourceUnits: {'A': 1, 'B': 1},
          ),
        ],
      );
      final next = allocator.add(allocator.restore(5, {}), demandId: 'grain')!;
      expect(next.paths.keys, ['A0']);
      expect(allocator.available('grain'), 12);
      expect(allocator.available('grain', resourceId: 'B'), 7);
      expect(allocator.selected(next, 'grain'), 1);
      for (final r in ['A', 'B']) {
        expect(allocator.selected(next, 'grain', resourceId: r), 1);
        expect(allocator.remove(next, 'grain', resourceId: r)!.paths, isEmpty);
      }
    },
  );

  testWidgets(
    'group and material steppers update the saved plan and work when folded',
    (tester) async {
      final source = alternatives({'A': 1}, {'B': 1});
      BdoRecipeWorkerPreferences? saved;
      final c = open(
        source,
        BdoRecipeWorkerPreferences(
          target: 'Dish',
          budget: 4,
          hasSelection: true,
        ),
        save: (v) => saved = v,
      );
      addTearDown(c.dispose);
      await tester.runAsync(c.load);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: RecipeWorkerPanel(
                controller: c,
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final id = c.demands.single.id;
      Finder key(String name) => find.byKey(ValueKey(name));
      String count(String scope) => tester
          .widget<Text>(key('recipe-workers-count-$scope'))
          .textSpan!
          .toPlainText();
      Future<void> click(String action, String scope) async {
        final button = key('recipe-workers-$action-$scope');
        await tester.ensureVisible(button);
        await tester.tap(button);
        for (var i = 0; i < 100 && c.busy; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(c.busy, isFalse);
        expect(c.error, isNull);
      }

      expect(count(id), '0 / 12');
      await click('plus', '$id/B');
      expect(count('$id/B'), '1 / 6');
      expect(count('$id/A'), '0 / 6');
      expect(count(id), '1 / 12');
      final toggle = key('recipe-material-group-$id');
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(key('recipe-workers-plus-$id/B'), findsNothing);
      await click('plus', id);
      expect(saved!.nodeIds, {'A0', 'B0'});
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(count('$id/A'), '1 / 6');
      expect(
        tester.widget<IconButton>(key('recipe-workers-plus-$id/A')).onPressed,
        isNull,
      );
      await click('minus', '$id/A');
      expect(count(id), '1 / 12');
      expect(saved!.nodeIds, {'B0'});
      final restored = open(
        source,
        BdoRecipeWorkerPreferences.fromJson(saved!.toJson()),
      );
      addTearDown(restored.dispose);
      await tester.runAsync(restored.load);
      expect(restored.selected(id, resourceId: 'B'), 1);
      expect(restored.selected(id, resourceId: 'A'), 0);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'an off-map substitute cannot hide an obtainable nested ingredient',
    () async {
      final base = workerRecipe('Component', {'B': 1, 'Unmapped': 1});
      final preferred = workerRecipe('Dish', {'Rare Component': 1, 'A': 1});
      final other = workerRecipe('Dish', {'Component': 1, 'A': 1});
      final source = RecipeWorkerCatalog.fromModes({
        'other': {'Dish': other, 'Component': base},
        'preferred': {'Dish': preferred},
      }, PlannerRules());
      final c = open(
        source,
        BdoRecipeWorkerPreferences(target: 'Dish', budget: 4),
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.error, isNull);
      expect(c.demands.map((d) => d.name), unorderedEquals(['A', 'B']));
      expect(c.plan!.paths.keys, containsAll(['A0', 'B0']));
    },
  );

  test(
    'paired formulas keep exactly their valid pairs even if every crop has nodes',
    () {
      final source = RecipeWorkerCatalog.fromModes({
        'a': {
          'Dish': workerRecipe('Dish', {'Wheat': 1, 'Barley': 1}),
        },
        'b': {
          'Dish': workerRecipe('Dish', {'Wheat': 1, 'Corn': 1}),
        },
        'c': {
          'Dish': workerRecipe('Dish', {'Barley': 1, 'Corn': 1}),
        },
      }, PlannerRules());
      final pairs = <String>{};
      for (final route in source.workerRoutes('Dish', resources)) {
        expect(route, hasLength(2));
        for (final left in [
          route.first.name,
          ...route.first.alternativeUnits.keys,
        ]) {
          for (final right in [
            route.last.name,
            ...route.last.alternativeUnits.keys,
          ]) {
            expect(left, isNot(right));
            pairs.add(([left, right]..sort()).join('/'));
          }
        }
      }
      expect(pairs, {'Barley/Corn', 'Barley/Wheat', 'Corn/Wheat'});
    },
  );
  testWidgets(
    'opening a plan automatically uses the productive substitute and retires old pins',
    (tester) async {
      final source = alternatives({'A': 2}, {'B': 1});
      BdoRecipeWorkerPreferences? saved;
      final c = open(
        source,
        BdoRecipeWorkerPreferences.fromJson({
          'targets': ['Dish'],
          'budget': 3,
          'hasSelection': true,
          'nodeIds': ['A0'],
          'recipeChoices': {'old-key': 'A'},
        }),
        save: (v) => saved = v,
      );
      addTearDown(c.dispose);
      await tester.runAsync(c.load);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: RecipeWorkerPanel(
                controller: c,
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Substitutes'), findsNothing);
      expect(c.error, isNull);
      expect(c.plan!.paths.keys, ['B0']);
      expect(saved!.toJson().containsKey('recipeChoices'), isFalse);
      await tester.runAsync(c.reset);
      expect(c.plan!.paths.keys, ['B0']);
      expect(tester.takeException(), isNull);
    },
  );
}
