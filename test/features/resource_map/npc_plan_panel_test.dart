import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/features/shared/npc_source_marker.dart';
import 'package:bdo_craft_planner_flutter/features/shared/shared_silver_amount.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_worker_fixture.dart';

void main() {
  final toggle = find.byKey(const ValueKey('recipe-workers-npc'));
  final list = find.byKey(const ValueKey('recipe-workers-npc-list'));

  Future<RecipeWorkerController> open(
    WidgetTester tester, {
    List<String> targets = const ['First', 'Second'],
    double width = 388,
    double scale = 1,
    bool checklist = false,
  }) async {
    final controller = RecipeWorkerController(
      catalogBuilder: () => RecipeWorkerCatalog(
        {
          'First': workerRecipe('First', {'Arrow Mushroom': 2, 'A': 1}),
          'Second': workerRecipe('Second', {'Arrow Mushroom': 1, 'B': 1}),
          'Vendor only': workerRecipe('Vendor only', {
            'Arrow Mushroom': 2,
            'Concentrated Spellbound Catalyst': 1,
          }),
          'Worker only': workerRecipe('Worker only', {'A': 2}),
        },
        PlannerRules(
          vendorInfo: const {
            'Arrow Mushroom': VendorSourceRule(
              vendor: 'Brandio',
              location: 'Calpheon',
              price: 1000,
            ),
          },
          npcPurchasePrices: const {
            'Concentrated Spellbound Catalyst': 10000000,
          },
        ),
      ),
      loadMap: () async => workerMap(),
      loadEconomics: () async => workerEconomics(),
      initial: BdoRecipeWorkerPreferences(targets: targets, budget: 8),
      onSave: (_) {},
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
    await tester.runAsync(controller.load);
    expect(controller.error, isNull);
    final spec = WaterThemes.koiRain;
    await tester.pumpWidget(
      MaterialApp(
        theme: spec.materialTheme(),
        home: ResourceMapThemeAdapter(
          spec: spec,
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SizedBox(
                width: width,
                height: 480,
                child: RecipeWorkerPanel(
                  controller: controller,
                  hosted: true,
                  checklist: checklist,
                  artwork: (name, size) => SizedBox.square(
                    key: ValueKey('art-$name'),
                    dimension: size,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('one NPC item shared across targets, no change to workers', (
    tester,
  ) async {
    final controller = await open(tester);
    final before = controller.plan;
    expect(
      find.descendant(of: toggle, matching: find.byType(NpcSourceMarker)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: toggle, matching: find.text('1')),
      findsOneWidget,
    );
    expect(list, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Buy from NPC · 0 CP'), findsOneWidget);
    expect(find.text('Arrow Mushroom'), findsOneWidget);
    expect(find.byKey(const ValueKey('art-Arrow Mushroom')), findsOneWidget);
    expect(find.text('Brandio · Calpheon'), findsOneWidget);
    final price = tester.widget<SharedSilverAmount>(
      find.byType(SharedSilverAmount),
    );
    expect(price.value, 1000);
    expect(price.suffix, ' each');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(list, findsNothing);
    expect(controller.plan, same(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'NPC-only plan opens and scrolls at large text in a narrow pane',
    (tester) async {
      final controller = await open(
        tester,
        targets: ['Vendor only'],
        width: 272,
        scale: 2,
      );
      expect(controller.plan!.spent, 0);
      expect(list, findsOneWidget);
      expect(find.text('No worker-node ingredients.'), findsNothing);
      final amount = find.byType(SharedSilverAmount).last;
      await tester.ensureVisible(amount);
      await tester.pumpAndSettle();
      expect(tester.widget<SharedSilverAmount>(amount).value, 10000000);
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(list, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the NPC toggle brings the list into view then returns to the worker rows',
    (tester) async {
      final controller = await open(tester, width: 272, scale: 2);
      await tester.drag(find.byType(ListView), const Offset(0, -180));
      await tester.pumpAndSettle();
      final saved = controller.scrollOffsets['recipe']!;
      expect(saved, greaterThan(0));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(controller.scrollOffsets['recipe'], 0);
      final top = tester.getTopLeft(find.byType(ListView)).dy;
      final header = tester.getTopLeft(find.text('Buy from NPC · 0 CP'));
      expect(header.dy - top, inInclusiveRange(0, 20));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(controller.scrollOffsets['recipe'], closeTo(saved, .01));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no NPC control without purchases', (tester) async {
    await open(tester, targets: ['Worker only']);
    expect(toggle, findsNothing);
    expect(list, findsNothing);
  });

  testWidgets('gathering checklist stays separate', (tester) async {
    await open(tester, checklist: true);
    expect(toggle, findsNothing);
    expect(list, findsNothing);
  });
}
