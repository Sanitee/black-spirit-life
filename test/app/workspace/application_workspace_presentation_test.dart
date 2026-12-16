import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/appearance/appearance_actions.dart';
import 'package:bdo_craft_planner_flutter/app/workspace/application_appearance_theme.dart';
import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace_presentation.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/fishing/fish_map_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_visuals.dart';
import 'package:bdo_craft_planner_flutter/visual/foundations/application_theme.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_fishing_core/bdo_fishing_core.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('all destinations follow Appearance without writing state', () async {
    final h = await ApplicationTestHarness.create(
      backgroundId: 'sakura-night-garden',
    );
    final app = h.bundle.controller;
    final presentation = ApplicationWorkspacePresentationController(app);
    try {
      for (final background in [
        'sakura-night-garden',
        'illuminated-ledger',
        for (final water in WaterThemes.all) water.id,
        ...StandardSpec.scenes.keys,
        ...StandardSpec.plainBackgrounds.keys,
      ]) {
        app.updateDocument(
          (document) =>
              AppearanceActions.selectSharedBackground(document, background),
        );
        final original = app.documentSnapshot;
        for (final destination in ApplicationWorkspaceDestination.values) {
          presentation.select(destination);
          final value = presentation.value;

          expect(value.standardSettings.backgroundId, background);
          final expected =
              destination == ApplicationWorkspaceDestination.planner
              ? RetainedThemeRegistry.resolve(backgroundId: background)
              : applicationThemeForAppearance(
                  app.active.state.value.appearance,
                );
          expect(value.spec, same(expected));
          if (destination == ApplicationWorkspaceDestination.opportunities) {
            final exchanges = OpportunitiesVisualSpec.forAppearance(value.spec);
            expect(exchanges.palette, same(value.spec.palette));
          }
          if (destination == ApplicationWorkspaceDestination.fishMap) {
            final css = fishAppearanceForTheme(value.spec);
            expect(css['color-scheme'], value.spec.brightness.name);
            if (value.spec.isWater) {
              String hex(Color c) =>
                  '#${c.toARGB32().toRadixString(16).substring(2)}';
              expect(css['--surface'], hex(value.spec.palette.surface));
              expect(css['--gold'], hex(value.spec.palette.primary));
              expect(css['--host-trim'], hex(value.spec.palette.trim));
            }
            expect(
              css['--map-heading-rule'],
              value.spec.isSakuraNightGarden
                  ? "url('/map-section-rule.png')"
                  : 'none',
            );
            final directory = Platform.environment['TAB_APPEARANCE_PREVIEW'];
            if (directory != null) {
              File(
                '$directory/fish-$background.js',
              ).writeAsStringSync(fishAppearanceScript(css));
            }
          }
          expect(app.documentSnapshot, same(original));
        }
      }
    } finally {
      presentation.dispose();
      await h.dispose();
    }
  });

  test(
    'live appearance changes shell but planning and map preferences do not',
    () async {
      final h = await ApplicationTestHarness.create(
        backgroundId: 'sakura-night-garden',
      );
      final app = h.bundle.controller;
      final presentation = ApplicationWorkspacePresentationController(app);
      final theme = ApplicationAppearanceThemeController(app);
      try {
        var chromeChanges = 0, themeChanges = 0;
        presentation.addListener(() => chromeChanges++);
        theme.addListener(() => themeChanges++);
        app.active.commitAmount('123');
        expect(chromeChanges, 0);
        expect(themeChanges, 0);
        presentation.select(ApplicationWorkspaceDestination.opportunities);
        chromeChanges = 0;
        app.updateDocument(
          (document) => AppearanceActions.selectSharedBackground(
            document,
            'illuminated-ledger',
          ),
        );
        expect(chromeChanges, 1);
        expect(themeChanges, 1);
        expect(presentation.value.spec, same(IlluminatedLedgerSpec.theme));
        expect(theme.value, same(IlluminatedLedgerSpec.theme));
        app.setResourceMapInterfaceStyle(ResourceMapInterfaceStyle.ghostLedger);
        app.setResourceMapUiOpacity(0);
        expect(chromeChanges, 1);
        expect(themeChanges, 1);
        presentation.select(ApplicationWorkspaceDestination.fishMap);
        chromeChanges = 0;
        app.updateDocument(
          (document) =>
              AppearanceActions.selectSharedBackground(document, 'greenhouse'),
        );
        final fish = presentation.value;
        expect(fish.spec, same(theme.value));
        expect(chromeChanges, 1);
        expect(themeChanges, 2);
        app.switchMode(CraftMode.cooking);
        expect(presentation.value, same(fish));
        expect(themeChanges, 2);
        presentation.select(ApplicationWorkspaceDestination.gathering);
        expect(presentation.value.spec, same(theme.value));
        expect(
          presentation.value.spec.palette.primary,
          StandardSpec.accentBrush(158),
        );
      } finally {
        theme.dispose();
        presentation.dispose();
        await h.dispose();
      }
    },
  );

  test(
    'scene palette cache is bounded and keeps readable semantic roles',
    () async {
      final h = await ApplicationTestHarness.create(backgroundId: 'greenhouse');
      try {
        final original = h.bundle.controller.active.state.value.appearance;
        for (final background in [
          ...StandardSpec.scenes.keys,
          ...StandardSpec.plainBackgrounds.keys,
        ]) {
          final appearance = AppearanceActions.applySceneDefaults(
            original,
            background,
          );
          final spec = applicationThemeForAppearance(appearance);
          expect(applicationThemeForAppearance(appearance), same(spec));
          for (final surface in [
            spec.palette.surface,
            spec.palette.surfaceRaised,
            spec.palette.surfaceInset,
          ]) {
            expect(
              _contrast(spec.palette.text, surface),
              greaterThanOrEqualTo(4.5),
              reason: background,
            );
            expect(
              _contrast(spec.palette.textMuted, surface),
              greaterThanOrEqualTo(4.5),
              reason: '$background secondary',
            );
          }
        }
        final first = applicationThemeForAppearance(
          AppearanceActions.copyAppearance(original, accentHue: 1),
        );
        for (var hue = 2; hue < 40; hue++) {
          applicationThemeForAppearance(
            AppearanceActions.copyAppearance(
              original,
              accentHue: hue.toDouble(),
            ),
          );
        }
        final reloaded = applicationThemeForAppearance(
          AppearanceActions.copyAppearance(original, accentHue: 1),
        );
        expect(
          reloaded,
          isNot(same(first)),
          reason: 'Old slider colours leave the bounded cache.',
        );
        expect(reloaded.palette.primary, first.palette.primary);
        final rose = applicationThemeForAppearance(
          AppearanceActions.copyAppearance(original, background: 'plain-rose'),
        );
        final green = applicationThemeForAppearance(original);
        expect(rose.palette.surface, isNot(green.palette.surface));
      } finally {
        await h.dispose();
      }
    },
  );
}

double _contrast(Color first, Color second) {
  final a = first.computeLuminance(), b = second.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}
