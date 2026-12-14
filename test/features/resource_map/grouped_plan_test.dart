import 'dart:convert';
import 'dart:io';
import 'package:bdo_craft_planner_flutter/app/planning/planner_assembly.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'recipe_worker_fixture.dart';

RecipeWorkerCatalog groupedCatalog() => RecipeWorkerCatalog({
  'First': workerRecipe('First', {'Part': 2, 'Milk': 1}),
  'Part': workerRecipe('Part', {'A': 5}, output: 2),
  'Second': workerRecipe('Second', {'B': 2}),
  'Third': workerRecipe('Third', {'A': 3, 'B': 1, 'Milk': 2}),
}, PlannerRules());

void main() {
  test(
    'single-target migration, ordered targets, explicit empty, no duplicates',
    () {
      final old = BdoRecipeWorkerPreferences.fromJson({
        'target': 'First',
        'budget': 17,
        'nodeIds': ['A0'],
        'hasSelection': true,
      });
      expect(old.targets, ['First']);
      expect(old.budget, 17);
      expect(old.nodeIds, {'A0'});
      final next = BdoRecipeWorkerPreferences(
        targets: ['First', 'Second', 'First', ''],
        budget: 17,
      );
      final restored = BdoRecipeWorkerPreferences.fromJson(
        jsonDecode(jsonEncode(next.toJson())),
      );
      expect(restored.targets, ['First', 'Second']);
      expect(restored.target, 'First');
      expect(restored.sameValuesAs(next), isTrue);
      expect(
        restored.sameValuesAs(
          BdoRecipeWorkerPreferences(targets: ['Second', 'First'], budget: 17),
        ),
        isFalse,
      );
      expect(
        BdoRecipeWorkerPreferences.fromJson({
          'target': 'First',
          'targets': [],
        }).targets,
        isEmpty,
      );
    },
  );

  test(
    'combined demand sums fractional full chains and canonical item identities',
    () {
      final c = groupedCatalog();
      final combined = RecipeWorkerCatalog.combine([
        c.expand('First'),
        c.expand('Third'),
      ]);
      expect(
        {for (final l in combined) l.name: l.quantity},
        {'A': 8, 'B': 1, 'Milk': 3},
      );
      final aliases = RecipeWorkerCatalog.combine([
        [const RecipeWorkerLeaf('Same', 1.5, 1, false, true)],
        [const RecipeWorkerLeaf('Alias', 2.5, 1, false, true)],
      ]);
      expect(aliases.length, 1);
      expect(aliases.single.quantity, 4);
    },
  );

  test(
    'ownership regrouping, one shared demand, affordable selection, restore',
    () async {
      BdoRecipeWorkerPreferences? saved;
      RecipeWorkerController create(BdoRecipeWorkerPreferences initial) =>
          RecipeWorkerController(
            catalogBuilder: groupedCatalog,
            loadMap: () async => workerMap(),
            loadEconomics: () async => workerEconomics(),
            initial: initial,
            onSave: (v) => saved = v,
          );
      final c = create(
        BdoRecipeWorkerPreferences(targets: ['First', 'Second'], budget: 8),
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.error, isNull);
      expect(c.groups.map((g) => g.id), ['recipe:First', 'recipe:Second']);
      c.toggle('Milk');
      await c.addRecipe('Third');
      expect(c.targets, ['First', 'Second', 'Third']);
      expect(c.demands.map((d) => d.id), ['A', 'B']);
      expect(c.demands.first.quantity, 8);
      expect(c.groups.map((g) => g.id), ['shared']);
      expect(c.groups.single.recipes, ['First', 'Second', 'Third']);
      expect(c.checkedItems, {'Milk'});
      expect(c.plan!.spent, lessThanOrEqualTo(8));
      expect(c.plan!.nodeIds.where((n) => n == 'bridge').length, 1);
      final restored = create(
        BdoRecipeWorkerPreferences.fromJson(saved!.toJson()),
      );
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.targets, c.targets);
      expect(restored.plan!.paths.keys.toList(), c.plan!.paths.keys.toList());
      await c.removeRecipe('Third');
      expect(c.groups.map((g) => g.id), ['recipe:First', 'recipe:Second']);
      await c.replaceRecipe('Second', 'First');
      expect(c.targets, ['First', 'Second']);
      await c.addRecipe('First');
      expect(c.targets.length, 2);
      await c.removeRecipe('First');
      expect(c.checkedItems, isEmpty);
      for (final budget in [0, 2, 5, 12]) {
        await c.setBudget(budget);
        expect(c.plan!.spent, lessThanOrEqualTo(budget));
      }
      await c.removeRecipe('Second');
      expect(c.plan, isNull);
      expect(c.groups, isEmpty);
      expect(saved!.targets, isEmpty);
    },
  );

  test(
    'manual additions remain separate and funded after recipe removal',
    () async {
      final c = RecipeWorkerController(
        catalogBuilder: groupedCatalog,
        loadMap: () async => workerMap(),
        loadEconomics: () async => workerEconomics(),
        initial: BdoRecipeWorkerPreferences(target: 'First', budget: 10),
        onSave: (_) {},
      );
      addTearDown(c.dispose);
      await c.load();
      expect(await c.addItem('B'), isTrue);
      expect(c.groups.last.id, 'added');
      final ids = {...c.manualNodeIds};
      await c.addRecipe('Second');
      expect(c.groups.any((g) => g.id == 'added'), isFalse);
      await c.removeRecipe('First');
      await c.removeRecipe('Second');
      expect(c.targets, isEmpty);
      expect(c.groups.single.id, 'added');
      expect(c.plan!.paths.keys.toSet().containsAll(ids), isTrue);
      expect(c.plan!.spent, lessThanOrEqualTo(10));
    },
  );

  test(
    'Beer and Milk Tea use their own worker crop options and fund real sites',
    () async {
      final bundle = const BundledCatalogParser().parse(
        File('assets/data/app-data.json').readAsStringSync(),
      );
      final recipes = <String, Recipe>{};
      for (final mode in [bundle.alchemy, bundle.cooking, bundle.processing]) {
        for (final r in mode.items.values) {
          if (r.isCraftable || recipes[r.name]?.isCraftable != true) {
            recipes[r.name] = r;
          }
        }
      }
      final catalog = RecipeWorkerCatalog(
        recipes,
        const PlannerAssembly().plannerRules(bundle.supportingData),
      );
      final c = RecipeWorkerController(
        catalogBuilder: () => catalog,
        loadMap: () async => BdoResourceMapDataset.fromJson(
          jsonDecode(
            File(
              'packages/bdo_map_core/assets/data/resource_map.json',
            ).readAsStringSync(),
          ),
        ),
        loadEconomics: () async => BdoWorkerEconomicsDataset.fromJson(
          jsonDecode(
            File(
              'packages/bdo_map_core/assets/data/worker_economics.json',
            ).readAsStringSync(),
          ),
        ),
        initial: BdoRecipeWorkerPreferences(
          targets: ['Harmony Draught', 'Beer', 'Milk Tea'],
          budget: 100,
        ),
        onSave: (_) {},
      );
      addTearDown(c.dispose);
      await c.load();
      expect(c.error, isNull);
      final grain = c.groups
          .singleWhere((g) => g.title == 'Beer')
          .demands
          .single;
      final flour = c.groups
          .singleWhere((g) => g.title == 'Milk Tea')
          .demands
          .singleWhere((d) => d.resourceUnits.containsKey('item:7001'));
      expect(flour.resourceUnits.keys, containsAll(grain.resourceUnits.keys));
      expect(
        flour.resourceUnits.keys,
        contains('item:7014'),
      ); // Special Sweet Potato for flour.
      expect(grain.resourceUnits['item:7014'], 5);
      expect(grain.name, 'Grain');
      expect(
        grain.resourceUnits.keys.map((id) => c.data!.resourcesById[id]!.name),
        unorderedEquals([
          'Wheat',
          'Potato',
          'Corn',
          'Sweet Potato',
          'Barley',
          'High-quality Sweet Potato',
          'Special Sweet Potato',
        ]),
      );
      expect(c.materialChoices(grain).map((r) => r.label), [
        'Barley',
        'Corn',
        'Potato',
        'Sweet Potato',
        'Wheat',
      ]);
      expect(c.available(grain.id), 15);
      expect(c.available(grain.id, resourceId: 'item:7004'), 1);
      expect(grain.resourceUnits['item:7009'], 2.5);
      expect(grain.resourceUnits['item:7001'], 1);
      expect(c.available(grain.id), greaterThan(3));
      expect(
        grain.quantity,
        catalog.expand('Beer').singleWhere((l) => l.name == 'Wheat').quantity,
      );
      expect(
        flour.quantity,
        catalog
            .expand('Milk Tea')
            .singleWhere((l) => l.name == 'Wheat')
            .quantity,
      );
      expect(c.leaves.any((l) => l.name == 'Bottle of River Water'), isFalse);
      expect(c.demands.any((d) => d.name == 'Mineral Water'), isFalse);
      expect(c.plan!.spent, lessThanOrEqualTo(100));
      await c.setBudget(600);
      await c.removeRecipe('Harmony Draught');
      await c.removeRecipe('Milk Tea');
      expect(c.demands.single.id, grain.id);
      final sources = {
        for (final site in c.plan!.nodesFor(grain.id))
          for (final output in c.data!.workerNodesById[site]!.outputs)
            if (grain.resourceUnits.containsKey(output.resourceId))
              c.data!.resourcesById[output.resourceId]!.name,
      };
      expect(
        sources,
        containsAll(['Wheat', 'Potato', 'Corn', 'Sweet Potato', 'Barley']),
      );
      // Three potato fields near Velia and a fourth near O'draxxia.
      final velia = c.data!.workerNodesById['1']!.location;
      final odraxxia = c.data!.workerNodesById['1691']!.location;
      final savedSites = {...c.plan!.paths.keys};
      final savedSpent = c.plan!.spent;
      final visited = [
        c.visitSource(grain.id, 'item:7003', mapCenter: velia),
        for (var i = 0; i < 4; i++)
          c.visitSource(grain.id, 'item:7003', mapCenter: odraxxia),
      ];
      expect(visited, ['131', '151', '135', '1708', '131']);
      c.closeSourcePreview(grain.id, 'item:7003');
      expect(c.visitSource(grain.id, 'item:7003', mapCenter: odraxxia), '1708');
      c.closeSourcePreview(grain.id, 'item:7003');
      // The Grain count tours all crops with the same nearest-site rule.
      final remaining = {...c.plan!.nodesFor(grain.id)};
      expect(remaining.length, 15);
      var lastPoint = velia.mapPoint;
      while (remaining.isNotEmpty) {
        final next = c.visitSource(grain.id, null, mapCenter: velia)!;
        final point = c.data!.workerNodesById[next]!.location.mapPoint;
        final distance = lastPoint.distanceTo(point);
        expect(remaining.remove(next), isTrue);
        for (final id in remaining) {
          expect(
            distance,
            lessThanOrEqualTo(
              lastPoint.distanceTo(
                c.data!.workerNodesById[id]!.location.mapPoint,
              ),
            ),
          );
        }
        lastPoint = point;
      }
      c.closeSourcePreview(grain.id, null);
      expect(c.plan!.paths.keys.toSet(), savedSites);
      expect(c.plan!.spent, savedSpent);
      while (c.canRemove(grain.id)) {
        await c.adjust(grain.id, add: false);
      }
      await c.adjust(grain.id, add: true, resourceId: 'item:7004');
      expect(c.plan!.paths.keys, ['1205']);
      expect(c.selected(grain.id), 1);
      expect(c.canAdd(grain.id, resourceId: 'item:7004'), isFalse);
      await c.adjust(grain.id, add: false, resourceId: 'item:7004');
      expect(c.plan!.paths, isEmpty);
      expect(await c.addItem('item:7003'), isTrue);
      final picked = c.plan!.paths.keys.single;
      expect(
        c.data!.workerNodesById[picked]!.outputs.any(
          (o) => o.resourceId == 'item:7003',
        ),
        isTrue,
      );

      final node = c.visitSource(grain.id, 'item:7003', mapCenter: velia);
      c.toggleSourceList(grain.id, 'item:7003');
      await c.setBudget(590);
      expect(c.sourcePreview(grain.id, 'item:7003')!.expanded, isTrue);
      expect(c.previewNodeId, node);
      await c.select('Fruit Juice');
      expect(c.sourcePreview(grain.id, 'item:7003'), isNull);
      expect(c.previewNodeId, isNull);
      final fruit = c.demands.singleWhere(
        (d) => d.resourceUnits.containsKey('item:7304'),
      );
      final berries = c
          .materialChoices(fruit)
          .where((row) => row.label.contains('Strawberry'));
      expect(berries.map((row) => row.label), ['Strawberry']);
      expect(c.visitSource(fruit.id, berries.single.resource.id), '1633');
      expect(
        c.data!.workerNodesById['1633']!.resourceIds,
        containsAll(['item:7304', 'item:7321']),
      );

      await c.select('Elixir of Swiftness');
      final mushroom = c.demands.singleWhere(
        (d) => d.resourceUnits.containsKey('item:5408'),
      );
      final rows = c.materialChoices(mushroom);
      final forest = rows.singleWhere((r) => r.resource.id == 'item:5427');
      final cliff = rows.singleWhere((r) => r.resource.id == 'item:5471');
      expect(c.available(mushroom.id, resourceId: forest.resource.id), 1);
      expect(c.available(mushroom.id, resourceId: cliff.resource.id), 1);
      expect(c.visitSource(mushroom.id, forest.resource.id), '164');
      expect(c.visitSource(mushroom.id, cliff.resource.id), '1559');
      expect(rows.any((r) => r.resource.id == 'item:5408'), isTrue);
    },
  );
}
