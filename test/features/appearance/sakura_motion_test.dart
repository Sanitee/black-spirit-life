import 'dart:convert';

import 'package:bdo_craft_planner_flutter/app/appearance/appearance_actions.dart';
import 'package:bdo_craft_planner_flutter/data/portable/portable_v4_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/sakura_motion_settings.dart';
import 'package:bdo_craft_planner_flutter/visual/sakura_night_garden/sakura_motion.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../domain/state/state_test_fixture.dart';

void main() {
  const codec = PlannerStateJsonCodec();
  const defaults = SakuraMotionSettings();
  test('old profiles keep still artwork and start at the approved values', () {
    final json = buildStateFixture().toJson()..remove('sakuraMotion');
    final initial = codec.decode(jsonEncode(json)).sakuraMotion;
    expect(initial.animated, isFalse);
    expect(initial.paused, isFalse);
    expect([initial.speed, initial.size, initial.amount], [20, 130, 100]);
    expect(
      SakuraMotionSettings.read({'size': 'bad'}).toJson(),
      defaults.toJson(),
    );
  });

  test(
    'a custom breeze survives theme changes, reload and settings transfer',
    () {
      const portable = PortableV4Codec();
      final base = buildStateFixture();
      final chosen = defaults.copyWith(
        animated: true,
        paused: true,
        size: 183,
        speed: 41,
        amount: 0,
      );
      final switched = AppearanceActions.selectSharedBackground(
        base.copyWith(sakuraMotion: chosen),
        IlluminatedLedgerSpec.backgroundId,
      );
      final state = AppearanceActions.selectSharedBackground(
        codec.decode(codec.encode(switched)),
        SakuraNightGardenSpec.backgroundId,
      );
      expect(switched.sakuraMotion.paused, isTrue);
      final resumed = chosen.copyWith(paused: false);
      expect(state.sakuraMotion.toJson(), resumed.toJson());
      final settings = portable.export(
        state,
        scopes: const PortableScopes(settings: true),
      );
      final plans = portable.export(
        state,
        scopes: const PortableScopes(plans: true),
      );
      expect(
        portable.import(base, settings).state.sakuraMotion.toJson(),
        resumed.toJson(),
      );
      expect(
        portable.import(base, plans).state.sakuraMotion.toJson(),
        defaults.toJson(),
      );
    },
  );

  test('saved values stay inside the slider ranges', () {
    final low = SakuraMotionSettings.read({
      'speed': 0,
      'size': 50,
      'amount': -1,
    });
    final high = defaults.copyWith(speed: 120, size: 240, amount: 120);
    expect([low.speed, low.size, low.amount], [20, 100, 0]);
    expect([high.speed, high.size, high.amount], [75, 210, 100]);
  });

  testWidgets(
    'decorations repaint independently, pause and respect reduced motion',
    (tester) async {
      final motion = ValueNotifier(defaults);
      addTearDown(motion.dispose);
      Widget host({
        bool enabled = true,
        bool reduce = false,
        bool active = true,
      }) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TickerMode(
            enabled: enabled,
            child: SakuraMotionHost(
              active: active,
              settings: motion,
              child: Column(
                children: [
                  for (final layer in SakuraLayer.values)
                    SizedBox(
                      width: 280,
                      height: layer == SakuraLayer.branch ? 260 : 80,
                      child: SakuraDecoration(layer),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      final rain = find.byKey(const ValueKey('sakura-motion-petals'));
      await tester.pumpWidget(host());
      expect(rain, findsNothing);
      motion.value = defaults.copyWith(animated: true);
      for (var i = 0; i < 60 && rain.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)),
        );
        await tester.pump();
      }
      for (final layer in SakuraLayer.values) {
        expect(
          find.byKey(ValueKey('sakura-motion-${layer.name}')),
          findsOneWidget,
        );
      }
      final paint = tester.widget<CustomPaint>(rain).painter!;
      var paints = 0;
      void repaint() {
        paints++;
      }

      paint.addListener(repaint);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(paints, greaterThan(0));
      motion.value = motion.value.copyWith(paused: true);
      final frozen = paints;
      await tester.pump(const Duration(milliseconds: 100));
      expect(paints, frozen);
      motion.value = motion.value.copyWith(amount: 0);
      expect(paints, greaterThan(frozen));
      motion.value = motion.value.copyWith(paused: false);
      for (final inactive in [
        host(reduce: true),
        host(enabled: false),
        host(active: false),
      ]) {
        await tester.pumpWidget(inactive);
        expect(rain, findsNothing);
        final count = paints;
        await tester.pump(const Duration(milliseconds: 100));
        expect(paints, count);
        await tester.pumpWidget(host());
        expect(rain, findsOneWidget);
      }
      paint.removeListener(repaint);
      motion.value = defaults;
      await tester.pumpAndSettle();
      expect(rain, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
