import 'dart:io';

import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_worker_fixture.dart';

LodgingDataset _lodging() {
  const position = LodgingPosition(x: 0, y: 0, z: 0);
  final original = LodgingDataset.fromJsonString(
    File(
      'packages/bdo_map_core/assets/data/lodging_houses.json',
    ).readAsStringSync(),
  );
  return LodgingDataset(
    schemaVersion: original.schemaVersion,
    manifest: original.manifest,
    towns: [
      LodgingTown(
        townNodeId: 'root',
        regionId: 1,
        name: 'Northern Wheat Plantation',
        baseWorkerSlots: 1,
        position: position,
        houses: [
          for (final isBed in [true, false])
            LodgingHouse(
              id: isBed ? '1' : '2',
              sourceKey: isBed ? 1 : 2,
              townNodeId: 'root',
              regionId: 1,
              parentNodeId: 'root',
              name: isBed ? 'Farmhouse' : 'Farm entrance',
              contributionPoints: isBed ? 2 : 1,
              isLodging: isBed,
              lodgingSpaces: isBed ? 2 : 0,
              prerequisiteHouseId: isBed ? '2' : null,
              position: position,
            ),
        ],
      ),
    ],
  );
}

void main() {
  test(
    'one shared worker, active house uses, saved bonuses and prerequisites',
    () {
      final housing = _lodging();
      BdoRecipeWorkerAllocator create(BdoNodeNetworkPreferences prefs) =>
          BdoRecipeWorkerAllocator(
            data: workerMap(sharedOutput: true),
            economics: workerEconomics(sharedOutput: true),
            demands: workerDemands(),
            lodging: housing,
            workerSettings: prefs,
          );
      final blank = create(BdoNodeNetworkPreferences());
      final shared = blank.restore(6, {'A0'});
      expect(shared.lodgingByTown['root']!.requiredCapacity, 1);
      expect(shared.spent, 3);
      expect(shared.nodesFor('B'), ['A0']);
      expect(blank.cheapestAdditions(shared), isEmpty);
      final storage = create(
        BdoNodeNetworkPreferences(
          currentOwnedHouseIds: {'1', '2'},
          currentHouseUsageTypeIds: {'1': 2},
        ),
      ).allocate(100);
      expect(storage.paths.length, 1);
      final prerequisite = create(
        BdoNodeNetworkPreferences(currentOwnedHouseIds: {'2'}),
      ).restore(6, {'A0', 'B1'});
      expect(prerequisite.spent, 6);
      expect(prerequisite.lodgingCp, 2);
      final bonus = create(
        BdoNodeNetworkPreferences(
          townWorkerCapacitiesByNodeId: {
            'root': const BdoTownWorkerCapacity(
              availableWorkerCount: 0,
              freeLodgingSlotCount: 0,
              hiredWorkerCount: 1,
              pearlLodgingPurchasedCount: 1,
            ),
          },
        ),
      ).restore(4, {'A0', 'B1'});
      expect(bonus.paths.length, 2);
      expect(bonus.lodgingCp, 0);
      expect(bonus.remaining, 0);
    },
  );

  Future<RecipeWorkerController> showPlan(
    WidgetTester tester, {
    bool saved = false,
    bool owned = false,
    double width = 360,
    double scale = 1,
  }) async {
    final controller = RecipeWorkerController(
      catalogBuilder: workerCatalog,
      loadMap: () async => workerMap(),
      loadEconomics: () async => workerEconomics(),
      loadLodging: () async => _lodging(),
      workerSettings: () => BdoNodeNetworkPreferences(
        currentOwnedHouseIds: owned ? {'1', '2'} : {},
        currentHouseUsageTypeIds: owned ? {'1': 1} : {},
      ),
      initial: BdoRecipeWorkerPreferences(
        target: 'Target',
        budget: 8,
        hasSelection: saved,
        nodeIds: saved ? {'A0', 'A1', 'B0', 'B1'} : {},
      ),
      onSave: (_) {},
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.load);
    expect(controller.error, isNull);
    final spec = WaterThemes.koiRain;
    await tester.pumpWidget(
      MaterialApp(
        theme: spec.materialTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: ResourceMapThemeAdapter(
            spec: spec,
            uiOpacity: .6,
            child: SizedBox(
              width: width,
              height: 410,
              child: RecipeWorkerPanel(
                controller: controller,
                hosted: true,
                onNode: (_) {},
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  final lodging = find.byKey(const ValueKey('recipe-workers-lodging'));
  final warning = find.byKey(const ValueKey('recipe-workers-lodging-warning'));
  final close = find.byKey(const ValueKey('recipe-workers-lodging-close'));
  final town = find.text('Northern Wheat Plantation');
  testWidgets('a saved plan shows both deficits without pruning any jobs', (
    tester,
  ) async {
    final c = await showPlan(tester, saved: true);
    final before = c.plan!;
    expect(before.paths.length, 4);
    expect(before.nodeCp, 6);
    expect(before.lodgingCp, 3);
    expect(before.remaining, -1);
    expect(
      find.text('1 bed short · 1 CP over. Replan with Auto.'),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lodging, matching: find.byType(HouseUseIcon)),
      findsOneWidget,
    );
    await tester.tap(lodging);
    await tester.pumpAndSettle();
    expect(find.text('New lodging 3 CP'), findsOneWidget);
    expect(find.text('4 workers'), findsOneWidget);
    expect(find.text('1 bed short'), findsOneWidget);
    await tester.tap(town);
    await tester.pumpAndSettle();
    expect(find.text('Buy first'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Farm entrance')).dy,
      lessThan(tester.getTopLeft(find.text('Farmhouse')).dy),
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(c.plan, same(before));
    expect(warning, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('owned beds have no extra CP and shared nodes are counted once', (
    tester,
  ) async {
    final c = await showPlan(tester, owned: true);
    expect(c.plan!.lodgingCp, 0);
    expect(c.plan!.nodeCp, 5);
    expect(warning, findsNothing);
    await tester.tap(lodging);
    await tester.pumpAndSettle();
    expect(find.text('New lodging 0 CP'), findsOneWidget);
    expect(find.text('Nodes 5 CP'), findsNWidgets(2));
    await tester.tap(town);
    await tester.pumpAndSettle();
    expect(find.text('Existing beds 3 · New beds 0'), findsOneWidget);
    expect(find.text('Farmhouse'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact controls and lodging details fit large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(312, 530);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = await showPlan(tester, width: 280, scale: 1.5);
    expect(c.plan!.remaining, 0);
    expect(warning, findsNothing);
    await tester.tap(lodging);
    await tester.pumpAndSettle();
    await tester.tap(town);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Farmhouse'));
    await tester.pumpAndSettle();
    expect(find.text('Farmhouse'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(lodging, findsOneWidget);
  });
}
