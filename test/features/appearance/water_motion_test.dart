import 'dart:convert';

import 'package:bdo_craft_planner_flutter/app/appearance/appearance_actions.dart';
import 'package:bdo_craft_planner_flutter/data/portable/portable_v4_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/domain/state/sakura_motion_settings.dart';
import 'package:bdo_craft_planner_flutter/domain/state/water_motion_settings.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_motion.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_scenery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../domain/state/state_test_fixture.dart';

void main() {
  const codec = PlannerStateJsonCodec();

  testWidgets(
    'a visible updater replaces the animated rail with its still artwork',
    (tester) async {
      final theme = WaterThemes.koiRain;
      final settings = ValueNotifier(
        const WaterMotionSettings().withTheme(
          theme.id,
          const WaterMotion(animated: true),
        ),
      );
      addTearDown(settings.dispose);
      await tester.binding.setSurfaceSize(const Size(1200, 752));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Widget host({bool updating = false}) => MaterialApp(
        theme: theme.materialTheme(),
        home: WaterMotionScope(
          notifier: settings,
          child: ThemeSpecScope(
            spec: theme,
            child: WorkspaceShell(
              instrument: updating ? const Text('Preparing update') : null,
              mode: CraftMode.alchemy,
              destination: ShellDestination.planner,
              onModeChanged: (_) {},
              onDestinationChanged: (_) {},
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      final scenery = find.byType(WaterScenery);
      await tester.pumpWidget(host());
      expect(tester.widget<WaterScenery>(scenery).rail, isTrue);
      await tester.pumpWidget(host(updating: true));
      expect(scenery, findsNothing);
      expect(find.text('Preparing update'), findsOneWidget);
      await tester.pumpWidget(host());
      expect(scenery, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'unselected water themes stay unset and malformed controls stay in range',
    () {
      final old = buildStateFixture().toJson()..remove('waterMotion');
      final settings = codec.decode(jsonEncode(old)).waterMotion;
      for (final theme in WaterThemes.all) {
        final motion = settings.forTheme(theme.id);
        expect(motion.animated, isFalse);
        expect(motion.speed, theme == WaterThemes.stillwater ? 60 : 50);
        expect(motion.strength, theme == WaterThemes.koiRain ? 40 : 60);
      }
      final bad = WaterMotionSettings.read({
        'stillwater': {'speed': 900, 'strength': -2, 'animated': 'yes'},
        'koi-rain': false,
      });
      final still = bad.forTheme('stillwater');
      expect(still.speed, WaterMotion.maxPercent);
      expect(still.strength, WaterMotion.minPercent);
      expect(still.animated, isFalse);
      expect(bad.forTheme('koi-rain').strength, 40);
    },
  );

  test('old defaults migrate once and custom levels survive a restart', () {
    final old = WaterMotionSettings.read({
      'stillwater': {'speed': 100, 'strength': 100, 'loader': 'smoke'},
      'koi-rain': {'speed': 100, 'strength': 100, 'animated': true},
      'blue-below': {'speed': 100, 'strength': 70, 'paused': true},
    });
    final lake = old.forTheme('stillwater');
    expect([lake.speed, lake.strength, lake.loader], [60, 60, 'smoke']);
    final koi = old.forTheme('koi-rain');
    expect([koi.speed, koi.strength, koi.animated], [50, 40, true]);
    final jelly = old.forTheme('blue-below');
    expect([jelly.speed, jelly.strength, jelly.paused], [100, 70, true]);
    final chosen = old.withTheme(
      'koi-rain',
      koi.copyWith(speed: 100, strength: 100, animated: false),
    );
    final saved = buildStateFixture().copyWith(waterMotion: chosen);
    final loaded = codec.decode(codec.encode(saved));
    expect(loaded.waterMotion.toJson(), chosen.toJson());
  });

  test(
    'each water setting survives reload, theme switches and Settings backup',
    () {
      const portable = PortableV4Codec();
      const sakura = SakuraMotionSettings(animated: true, speed: 42, size: 157);
      final base = buildStateFixture();
      var settings = const WaterMotionSettings();
      for (final (index, theme) in WaterThemes.all.indexed) {
        settings = settings.withTheme(
          theme.id,
          WaterMotion(
            animated: index != 2,
            paused: index == 1,
            speed: 50 + index,
            strength: 100 - index,
            loader: ['theme', 'smoke', 'blossom'][index],
          ),
        );
      }
      var saved = base.copyWith(sakuraMotion: sakura, waterMotion: settings);
      for (final theme in WaterThemes.all) {
        saved = AppearanceActions.selectSharedBackground(saved, theme.id);
        settings = settings.withTheme(
          theme.id,
          settings.forTheme(theme.id).copyWith(animated: true, paused: false),
        );
        final loaded = codec.decode(codec.encode(saved));
        final backup = portable.export(
          loaded,
          scopes: const PortableScopes(settings: true),
        );
        for (final state in [loaded, portable.import(base, backup).state]) {
          expect(state.waterMotion.toJson(), settings.toJson());
          expect(state.sakuraMotion.toJson(), sakura.toJson());
          expect(state.alchemy.appearance.background, theme.id);
        }
      }
      final plans = portable.export(
        saved,
        scopes: const PortableScopes(plans: true),
      );
      expect(portable.import(base, plans).state.waterMotion.toJson(), isEmpty);
    },
  );
}
