import 'dart:io';

import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_worker_fixture.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  final target = _key(key);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() async {
    if (!Platform.isWindows) return;
    final font = FontLoader('Segoe UI');
    for (final file in ['segoeui.ttf', 'seguisb.ttf']) {
      font.addFont(
        File('C:/Windows/Fonts/$file').readAsBytes().then(ByteData.sublistView),
      );
    }
    await font.load();
  });

  final travel = <String>[];
  Future<RecipeWorkerController> open(
    WidgetTester tester, {
    List<String> targets = const ['Drink'],
    bool extra = false,
    double width = 356,
    double scale = 1,
    double height = 700,
    int budget = 8,
    String? siteName,
    ValueChanged<BdoRecipeWorkerPreferences>? onSave,
  }) async {
    travel.clear();
    final c = RecipeWorkerController(
      catalogBuilder: () => RecipeWorkerCatalog.fromModes({
        'a': {
          'Drink': workerRecipe('Drink', {'A': 1, 'Salt': 1}),
          'Dish': workerRecipe('Dish', {'A': 1}),
          'Soup': workerRecipe('Soup', {'A': 2}),
        },
        'b': {
          'Drink': workerRecipe('Drink', {'B': 1, 'Salt': 1}),
        },
      }, PlannerRules(npcPurchasePrices: {'Salt': 20})),
      loadMap: () async {
        final map = workerMap();
        if (siteName == null) return map;
        return BdoResourceMapDataset(
          manifest: map.manifest,
          resources: map.resources,
          workerNodes: [
            for (final n in map.workerNodes)
              if (!n.isProductionNode)
                n
              else
                BdoWorkerNode(
                  id: n.id,
                  name: siteName,
                  nodeType: 'Fish Drying Yard',
                  region: n.region,
                  location: n.location,
                  contributionPoints: n.contributionPoints,
                  linkIds: n.linkIds,
                  outputs: n.outputs,
                  isResourceNode: true,
                  isProductionNode: true,
                ),
          ],
          gatheringSpots: const [],
          gatheringRoutes: const [],
        );
      },
      loadEconomics: () async => workerEconomics(),
      initial: BdoRecipeWorkerPreferences(
        targets: targets,
        budget: budget,
        extraResourceIds: {if (extra) 'B'},
        manualNodeIds: {if (extra) 'B0'},
      ),
      onSave: onSave ?? (_) => fail('Viewing routes must not rewrite a plan'),
    );
    tester.view.physicalSize = Size(520, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      tester.view.reset();
      c.dispose();
    });
    await tester.runAsync(c.load);
    expect(c.error, isNull);
    final theme = WaterThemes.koiRain;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme.materialTheme(),
        home: ResourceMapThemeAdapter(
          spec: theme,
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SizedBox(
                width: width,
                child: RecipeWorkerPanel(
                  controller: c,
                  hosted: true,
                  onNode: travel.add,
                  onSetup: width < 300 ? () {} : null,
                  artwork: (_, size) => SizedBox.square(dimension: size),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets(
    'eye switches recipe, grouped demand and individual crop without changing CP or disclosures',
    (tester) async {
      final c = await open(tester);
      final before = c.plan;
      final toolbar = [
        'workers-auto',
        'workers-add-items',
        'workers-npc',
        'walk-start',
      ];
      expect(
        toolbar
            .map((k) => tester.getCenter(_key('recipe-$k')).dy)
            .toSet()
            .length,
        1,
      );
      final id = c.demands.single.id;
      await _tap(tester, 'recipe-focus-group-recipe:Drink');
      expect(c.focusLabel, 'Drink');
      expect(_key('recipe-focus-demand-$id'), findsOneWidget);
      await _tap(tester, 'recipe-focus-demand-$id');
      expect(c.isDemandFocused(id), isTrue);
      await _tap(tester, 'recipe-focus-demand-$id/A');
      expect(c.isDemandFocused(id, 'A'), isTrue);
      expect(c.isDemandFocused(id), isFalse);
      await _tap(tester, 'recipe-focus-demand-$id/B');
      expect(c.isDemandFocused(id, 'B'), isTrue);
      await _tap(tester, 'recipe-focus-demand-$id/B');
      expect(c.focusLabel, isNull);
      await _tap(tester, 'recipe-focus-demand-$id/A');
      await _tap(tester, 'recipe-group-recipe:Drink');
      expect(_key('recipe-focus-demand-$id/A'), findsNothing);
      await _tap(tester, 'recipe-focus-clear');
      expect(c.focusLabel, isNull);
      expect(travel, isEmpty);
      expect(c.plan, same(before));
    },
  );

  testWidgets('shared, added and recipes with only shared inputs can focus', (
    tester,
  ) async {
    final c = await open(tester, targets: ['Dish', 'Soup'], extra: true);
    await _tap(tester, 'recipe-focus-group-shared');
    expect(c.focusLabel, 'Shared');
    await _tap(tester, 'recipe-focus-group-added');
    expect(c.focusLabel, 'Added items');
    await _tap(tester, 'recipe-workers-summary');
    await _tap(tester, 'recipe-focus-shelf-recipe:Soup');
    expect(c.focusLabel, 'Soup');
    expect(c.targets, ['Dish', 'Soup']);
    expect(travel, isEmpty);
  });

  for (final (width, scale, height) in [
    (356.0, 1.0, 700.0),
    (272.0, 2.0, 540.0),
  ]) {
    testWidgets(
      'walkthrough on demand, recenter, forward, back and exit at $width × $scale',
      (tester) async {
        final c = await open(
          tester,
          width: width,
          scale: scale,
          height: height,
        );
        final before = c.plan;
        expect(c.walkPosition, 0);
        expect(travel, isEmpty);
        await _tap(tester, 'recipe-focus-group-recipe:Drink');
        await _tap(tester, 'recipe-walk-start');
        final first = c.walkNode!.id;
        expect(c.walkPosition, 1);
        expect(travel, [first]);
        await _tap(tester, 'recipe-walk-recenter');
        expect(travel, [first, first]);
        await _tap(tester, 'recipe-walk-next');
        expect(c.walkPosition, 2);
        expect(travel.last, isNot(first));
        await _tap(tester, 'recipe-walk-previous');
        expect(c.walkPosition, 1);
        expect(travel.last, first);
        await _tap(tester, 'recipe-walk-close');
        expect(c.walkNode, isNull);
        expect(c.focusLabel, 'Drink');
        await _tap(tester, 'recipe-walk-start');
        await _tap(tester, 'recipe-focus-clear');
        expect(c.walkNode, isNull);
        expect(c.focusLabel, isNull);
        expect(c.plan, same(before));
      },
    );
  }

  testWidgets(
    'long node names remain distinguishable in a narrow plan with larger text',
    (tester) async {
      const name = 'Delinghart Island - Fish Drying Yard 2';
      final c = await open(
        tester,
        width: 272,
        scale: 2,
        height: 480,
        siteName: name,
      );
      await _tap(tester, 'recipe-focus-group-recipe:Drink');
      await _tap(tester, 'recipe-walk-start');
      await _tap(tester, 'recipe-walk-next');
      expect(c.walkNode!.name, name);
      expect(find.text(name), findsOneWidget);
      expect(_key('recipe-walk-close').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'investment and item screens keep a visible exit for focused routes',
    (tester) async {
      final c = await open(tester);
      for (final entry in ['nodes', 'add-items']) {
        await _tap(tester, 'recipe-focus-group-recipe:Drink');
        await _tap(tester, 'recipe-workers-$entry');
        expect(c.focusLabel, 'Drink');
        await _tap(tester, 'recipe-focus-clear');
        expect(c.focusLabel, isNull);
        c.back();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'compact guide counts checks, resumes the next site and allows review',
    (tester) async {
      BdoRecipeWorkerPreferences? saved;
      final c = await open(
        tester,
        budget: 3,
        width: 272,
        scale: 2,
        height: 540,
        onSave: (value) => saved = value,
      );
      final route = c.investmentNodes;
      expect(route, hasLength(2));
      expect(find.text('2 left'), findsOneWidget);
      await _tap(tester, 'recipe-walk-start');
      await _tap(tester, 'recipe-walk-invested');
      await _tap(tester, 'recipe-walk-close');
      expect(find.text('1 left'), findsOneWidget);
      await _tap(tester, 'recipe-walk-start');
      expect(travel.last, route.last.id);
      await _tap(tester, 'recipe-walk-invested');
      expect(saved!.investedNodeIds, unorderedEquals(route.map((n) => n.id)));
      expect(find.text('All checked'), findsOneWidget);
      await _tap(tester, 'recipe-walk-close');
      expect(find.text('All checked'), findsOneWidget);
      await _tap(tester, 'recipe-walk-start');
      expect(travel.last, route.first.id);
      await _tap(tester, 'recipe-walk-invested');
      expect(find.text('1 left'), findsOneWidget);
    },
  );

  testWidgets(
    'no CP still allows focus but cannot start an empty walkthrough',
    (tester) async {
      final c = await open(tester, budget: 0);
      await _tap(tester, 'recipe-focus-group-recipe:Drink');
      expect(c.focusLabel, 'Drink');
      expect(
        tester.widget<TextButton>(_key('recipe-walk-start')).onPressed,
        isNull,
      );
      await _tap(tester, 'recipe-focus-clear');
      expect(c.walkNode, isNull);
      expect(travel, isEmpty);
    },
  );
}
