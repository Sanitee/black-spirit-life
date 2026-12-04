import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_quantity_layout.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final spec in RetainedThemeRegistry.themes) {
    testWidgets('whole item results retain calculation precision ${spec.id}', (
      tester,
    ) async {
      for (final sample in [
        (30001.7, '30.002'),
        (30001.2, '30.001'),
        (0.7, '1'),
        (12.0, '12'),
      ]) {
        final step = PlanStep(
          name: 'Result fixture',
          index: 0,
          count: 12000,
          batchCount: 12000,
          batchSize: 1,
          produced: sample.$1,
          demand: 30000,
          net: 30000,
          depth: 0,
          ingredients: const [],
        );
        final before = step.toJson();
        await tester.pumpWidget(
          MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 600,
                    child: PlannerCraftQuantities(step: step),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Text quantity(String label) => tester.widget<Text>(
          find.byKey(ValueKey('planner-craft-quantity:Result fixture:$label')),
        );
        expect(quantity('Results').data, sample.$2);
        expect(quantity('Craft').data, '12.000');
        expect(quantity('Need').data, '30.000');
        expect(step.toJson(), before);
        expect(step.produced, sample.$1);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
