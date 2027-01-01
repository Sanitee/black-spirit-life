import 'package:bdo_craft_planner_flutter/visual/components/app_interaction_frame.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_number_fade.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'retained tabs finish active feedback and leave idle amounts alone',
    (tester) async {
      final active = ValueNotifier(true);
      final amount = TextEditingController(text: '10');
      addTearDown(active.dispose);
      addTearDown(amount.dispose);
      var paints = 0;
      var opacity = 0.0;
      await tester.pumpWidget(
        MaterialApp(
          home: ThemeSpecScope(
            spec: SakuraNightGardenSpec.theme,
            child: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, visible, child) =>
                  TickerMode(enabled: visible, child: child!),
              child: AppInteractionFrame(
                child: AppNumberFade(
                  controller: amount,
                  builder: (_, value) {
                    paints++;
                    opacity = value;
                    return const SizedBox.square(dimension: 48);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initial = paints;
      active.value = false;
      await tester.pump();
      active.value = true;
      await tester.pump();
      expect(paints, initial);
      amount.text = '20';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(opacity, lessThan(1.0));
      active.value = false;
      await tester.pump();
      expect(opacity, 1.0);
      amount.text = '30';
      active.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(opacity, 1.0);
      amount.text = '40';
      await tester.pump();
      expect(opacity, lessThan(1.0));
      await tester.pumpAndSettle();
      expect(opacity, 1.0);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
