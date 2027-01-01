import 'package:bdo_craft_planner_flutter/app/update/beta_update_indicator.dart';
import 'package:bdo_craft_planner_flutter/features/market/assistant_spirit.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(
    WidgetTester t,
    int completed, {
    int steps = 4,
    double size = 144,
    bool reduce = false,
    bool enabled = true,
    bool accessible = false,
    String plan = 'maple',
  }) async {
    final theme = WaterThemes.koiRain;
    await t.pumpWidget(
      ThemeSpecScope(
        spec: theme,
        child: MediaQuery(
          data: MediaQueryData(
            disableAnimations: reduce,
            accessibleNavigation: accessible,
          ),
          child: TickerMode(
            enabled: enabled,
            child: Center(
              child: AssistantSpirit(
                key: ValueKey(plan),
                size: size,
                gold: theme.palette.warning,
                green: theme.palette.success,
                light: theme.palette.primaryBright,
                steps: steps,
                completed: completed,
              ),
            ),
          ),
        ),
      ),
    );
  }

  AssistantStepPainter painter(WidgetTester t) => t
      .widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(AssistantSpirit),
          matching: find.byType(CustomPaint),
        ),
      )
      .map((p) => p.painter)
      .whereType<AssistantStepPainter>()
      .single;
  Finder asset(String path) => find.byWidgetPredicate(
    (w) =>
        w is Image &&
        w.image is AssetImage &&
        (w.image as AssetImage).assetName == path,
  );
  testWidgets(
    'Rapid Done, Undo and plan changes leave the correct progress at rest',
    (t) async {
      await show(t, 0);
      final dial = painter(t).completed;
      final samples = <double>[];
      dial.addListener(() => samples.add(dial.value));
      await show(t, 1);
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      final first = dial.value;
      expect(first, allOf(greaterThan(0), lessThan(1)));
      await show(t, 2);
      expect(dial.value, first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 190));
      final second = dial.value;
      expect(second, allOf(greaterThan(1), lessThan(2)));
      await show(t, 1);
      expect(dial.value, second);
      await t.pump();
      // Include the first frame past the nominal 480 ms boundary.
      await t.pump(const Duration(milliseconds: 500));
      expect(dial.value, 1);
      final settled = samples.length;
      await t.pump(const Duration(seconds: 3));
      expect(samples, hasLength(settled));
      expect(asset(BetaUpdateIndicator.loop), findsOneWidget);
      await show(t, 2);
      await show(t, 0, plan: 'oak');
      expect(painter(t).completed.value, 0);
      await show(t, 3, plan: 'oak', steps: 3);
      expect(painter(t).completed.value, 3);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Hidden or reduced motion stops a running sweep, and never catches up',
    (t) async {
      await show(t, 0);
      await show(t, 1);
      await t.pump();
      await t.pump(const Duration(milliseconds: 32));
      expect(painter(t).completed.value, lessThan(1));
      await show(t, 1, reduce: true);
      expect(painter(t).completed.value, 1);
      expect(asset(BetaUpdateIndicator.loop), findsNothing);
      expect(asset(BetaUpdateIndicator.still), findsOneWidget);
      await show(t, 2, enabled: false);
      expect(painter(t).completed.value, 2);
      expect(asset(BetaUpdateIndicator.loop), findsNothing);
      await show(t, 3, accessible: true);
      expect(painter(t).completed.value, 3);
      expect(asset(BetaUpdateIndicator.loop), findsNothing);
      await show(t, 3);
      expect(painter(t).completed.value, 3);
      expect(asset(BetaUpdateIndicator.loop), findsOneWidget);
      await show(t, 0, steps: 0);
      await t.pump(const Duration(milliseconds: 40));
      await show(t, 0, steps: 0, reduce: true);
      expect(asset(BetaUpdateIndicator.loop), findsNothing);
      await show(t, 4);
      expect(painter(t).completed.value, 4);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Small, medium and wide dials preserve the exact count on dense plans',
    (t) async {
      for (final size in [92.0, 116.0, 144.0]) {
        for (final n in [1, 4, 21, 80]) {
          await show(t, n ~/ 2, steps: n, size: size, reduce: true);
          final dial = painter(t);
          expect(t.getSize(find.byType(AssistantSpirit)), Size.square(size));
          expect(dial.slots(size * .42), n == 80 ? 1 : n);
          expect(dial.completed.value, n ~/ 2);
          expect(dial.count, n);
          expect(t.takeException(), isNull);
        }
      }
    },
  );
}
