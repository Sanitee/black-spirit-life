import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const targets = ['Beer', 'Harmony Draught - Edania'];
  const assembly = PlannerAssembly();
  final bundle = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  final catalog = RecipeWorkerCatalog.fromModes(
    {
      for (final mode in CraftMode.values)
        mode.key: assembly.assembleRecipes(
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
        ),
    },
    assembly.plannerRules(
      bundle.supportingData,
      npcPurchasePrices: CatalogRepository.cached(bundle).npcPurchasePrices,
    ),
  );
  Map<String, Object?> data(String name) => jsonDecode(
    File('packages/bdo_map_core/assets/data/$name.json').readAsStringSync(),
  );
  final map = BdoResourceMapDataset.fromJson(data('resource_map'));
  final economics = BdoWorkerEconomicsDataset.fromJson(
    data('worker_economics'),
  );

  BdoRecipeWorkerPreferences? saved;
  final lodging = LodgingDataset.fromJson(data('lodging_houses'));
  Future<RecipeWorkerController> open(
    BdoRecipeWorkerPreferences prefs, {
    bool withHousing = false,
  }) async {
    saved = null;
    final controller = RecipeWorkerController(
      catalogBuilder: () => catalog,
      loadMap: () async => map,
      loadEconomics: () async => economics,
      loadLodging: withHousing ? () async => lodging : null,
      initial: prefs,
      onSave: (value) => saved = value,
    );
    addTearDown(controller.dispose);
    await controller.load();
    return controller;
  }

  Set<String> fundedOutputs(BdoRecipeWorkerPlan plan) => {
    for (final node in plan.paths.keys)
      for (final output in map.workerNodesById[node]!.outputs)
        map.resourcesById[output.resourceId]!.name,
  };

  test(
    'Dried Fish follows Luivano Island before its offshore yard without moving CP',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(
          targets: [...targets, 'Organic Feed'],
          budget: 550,
          hasSelection: true,
          nodeIds: {'131', '1042', '1040'},
        ),
        withHousing: true,
      );
      final full = c.plan!;
      expect(full.paths.keys, containsAll(['1042', '1040', '131']));
      final fish = c
          .groupForRecipe('Organic Feed')!
          .demands
          .firstWhere((d) => d.name == 'Dried Fish');
      c.toggleDemandFocus(fish.id);
      expect(
        c.visibleNetwork!.selectedProductionNodeIds,
        unorderedEquals(['1040', '1042']),
      );
      expect(c.stepWalk(1), '1018');
      expect(c.visibleNetwork!.selectedNodeIds, unorderedEquals(['1', '1018']));
      expect(c.stepWalk(1), '1042');
      expect(
        c.visibleNetwork!.selectedNodeIds,
        unorderedEquals(['1', '1018', '1042']),
      );
      expect(c.visibleNetwork!.totalContributionPoints, 2);
      expect(c.stepWalk(-1), '1018');
      c.clearFocus();
      expect(
        c.visibleNetwork!.selectedProductionNodeIds,
        unorderedEquals(full.paths.keys),
      );
      expect(c.plan, same(full));
      expect(saved, isNull);
    },
  );

  test(
    '550 CP Auto funds actual lodging and connections, replay keeps all assignments',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(
          targets: [...targets, 'Organic Feed'],
          budget: 550,
          hasSelection: true,
          nodeIds: {'131', '1042', '1040'},
          manualNodeIds: {'131'},
        ),
        withHousing: true,
      );
      await c.reset();
      final plan = c.plan!;
      expect(c.error, isNull);
      expect(plan.paths.length, greaterThan(100));
      expect(plan.missingBeds, 0);
      expect(plan.lodgingCp, greaterThan(0));
      expect(plan.paths.keys, contains('131'));
      final houses = <String>{};
      for (final entry in plan.lodgingByTown.entries) {
        final town = lodging.townsByNodeId[entry.key]!;
        final beds = entry.value;
        expect(
          beds.requiredCapacity,
          plan.paths.values.where((p) => p.rootNodeId == entry.key).length,
        );
        expect(beds.existingCapacity, town.baseWorkerSlots);
        expect(beds.totalCapacity, greaterThanOrEqualTo(beds.requiredCapacity));
        for (final id in beds.newlyRequiredHouseIds) {
          expect(houses.add(id), isTrue);
          final parent = town.housesById[id]!.prerequisiteHouseId;
          if (parent != null) {
            expect(beds.newlyRequiredHouseIds, contains(parent));
          }
        }
      }
      final total =
          houses.fold<int>(
            0,
            (v, id) => v + lodging.housesById[id]!.contributionPoints,
          ) +
          plan.nodeIds.fold<int>(
            0,
            (v, id) => v + map.workerNodesById[id]!.contributionPoints,
          );
      expect(total, plan.spent);
      expect(total, lessThanOrEqualTo(550));
      expect(saved!.includesLodging, isTrue);
      final copy = await open(
        BdoRecipeWorkerPreferences.fromJson(saved!.toJson()),
        withHousing: true,
      );
      expect(copy.plan!.spent, total);
      expect(copy.plan!.missingBeds, 0);
      expect(
        copy.plan!.paths.map((id, path) => MapEntry(id, path.rootNodeId)),
        plan.paths.map((id, path) => MapEntry(id, path.rootNodeId)),
      );
    },
  );

  test(
    'Beer and Edania Auto skip NPC herbs, mushrooms and their substitutes',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(targets: targets, budget: 600),
      );
      expect(c.error, isNull);
      final plan = c.plan!;
      final funded = fundedOutputs(plan);
      expect(
        c.leaves.where((l) => l.vendor).map((l) => l.name),
        containsAll([
          'Sunrise Herb',
          'Arrow Mushroom',
          'Purified Water',
          'HP Potion (Small)',
        ]),
      );
      expect(
        funded,
        containsAll(['Wheat', 'Potato', 'Ash Sap', 'Trace of Nature']),
      );
      expect(
        funded.intersection({
          'Sunrise Herb',
          'Pile of Sunrise Herbs',
          'Silver Azalea',
          'Arrow Mushroom',
          'Big Arrow Mushroom',
          'High-quality Arrow Mushroom',
          'Special Arrow Mushroom',
          'Fortune Teller Mushroom',
          'Purified Water',
        }),
        isEmpty,
      );
      expect(plan.spent, lessThanOrEqualTo(600));
    },
  );

  test(
    'Salad uses shop paprika in place of cabbage while vinegar still needs grain',
    () {
      final resources = RecipeWorkerResources(map);
      final routes = catalog.workerRoutes(
        'Fruit and Vegetable Salad',
        resources,
      );
      expect(routes, isNotEmpty);
      for (final route in routes) {
        expect(
          route.where((l) => l.vendor).map((l) => l.name),
          contains('Paprika'),
        );
        final workerInputs = resources.demands(route);
        expect(workerInputs.map((d) => d.name), ['Grain']);
        expect(workerInputs.single.resourceUnits, contains('item:7001'));
      }
    },
  );

  test(
    'Fruit Juice needs no worker CP, even with previously selected grape farms',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(
          target: 'Fruit Juice',
          budget: 600,
          hasSelection: true,
          nodeIds: {'203', '1707'},
        ),
      );
      expect(c.error, isNull);
      expect(c.targets, ['Fruit Juice']);
      expect(c.plan!.spent, 0);
      expect(c.plan!.paths, isEmpty);
      expect(c.demands, isEmpty);
      await c.reset();
      expect(c.error, isNull);
      expect(c.plan!.spent, 0);
      expect(c.leaves, isNotEmpty);
      expect(c.leaves.every((l) => l.vendor), isTrue);
    },
  );

  test(
    'A saved proposal drops NPC-only sites without expanding or losing other selections',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(
          targets: targets,
          budget: 600,
          hasSelection: true,
          // Bartali Farm potatoes, Cron Castle herbs, Forest of Plunder mushrooms,
          // and Tungrad Ruins excavation.
          nodeIds: {'131', '155', '164', '1902'},
          investedNodeIds: {'131', '1902'},
        ),
      );
      expect(c.error, isNull);
      expect(c.plan!.paths.keys, unorderedEquals(['131', '1902']));
      expect(c.investedNodeIds, {'131', '1902'});
      await c.reset();
      expect(c.error, isNull);
      expect(c.plan!.paths.keys, containsAll(['131', '1902']));
      expect(c.plan!.paths.keys.toSet().intersection({'155', '164'}), isEmpty);
    },
  );

  test(
    'Removing old NPC sites does not mask a genuinely missing saved site',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(
          target: 'Fruit Juice',
          budget: 600,
          hasSelection: true,
          nodeIds: {'1633', 'missing-site'},
        ),
      );
      expect(c.plan!.spent, 0);
      expect(c.error, contains('saved nodes'));
    },
  );

  test(
    'one explicit herb site does not restore all the old automatic herb sites',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(
          targets: targets,
          budget: 600,
          hasSelection: true,
          nodeIds: {'131', '155', '168', '1557'},
          extraResourceIds: {'item:5401'},
          manualNodeIds: {'155'},
        ),
      );
      expect(c.error, isNull);
      expect(c.plan!.paths.keys, unorderedEquals(['131', '155']));
      expect(c.manualNodeIds, {'155'});
    },
  );

  test(
    'Adding a shop item by hand preserves exactly that site on Auto and reload',
    () async {
      final c = await open(
        BdoRecipeWorkerPreferences(targets: targets, budget: 600),
      );
      expect(c.error, isNull);
      const herb = 'item:5401';
      final sites = map.workerNodesForResource(herb).map((n) => n.id).toSet();
      expect(await c.addItem(herb), isTrue);
      final manual = c.manualNodeIds.toSet();
      expect(manual, hasLength(1));
      await c.reset();
      expect(c.error, isNull);
      expect(c.plan!.paths.keys.toSet().intersection(sites), manual);
      final restored = await open(
        BdoRecipeWorkerPreferences.fromJson(saved!.toJson()),
      );
      expect(restored.error, isNull);
      expect(restored.manualNodeIds, manual);
      expect(restored.plan!.paths.keys.toSet().intersection(sites), manual);
    },
  );
}
