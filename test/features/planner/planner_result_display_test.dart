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
                    child: PlannerCraftQuantities(
                      step: step,
                      child: const Text("Result fixture"),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final message = tester
            .widget<Tooltip>(
              find.byKey(const ValueKey("planner-step-summary:Result fixture")),
            )
            .message;
        expect(message, 'Craft 12.000 · Results ${sample.$2} · Need 30.000');
        expect(step.toJson(), before);
        expect(step.produced, sample.$1);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
