import 'dart:io';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'adaptive_search_and_icons_test.dart' show capture;
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('recipe-specific mass summary ${spec.id} $scale', (
        tester,
      ) async {
        const size = Size(1500, 1400);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final sample in [
          ("Ah'krad Crystal", null, 100.0, 1),
          ('Blessing of Mystic Beasts - All AP', 'parchment', 10.0, 1),
          ('Blessing of Mystic Beasts - All AP', 'parchment-10x', 1.0, 1),
          ('Wheat Flour', null, 40.0, 212),
        ]) {
          final app = fixture.controller(
            catalog,
            CraftMode.processing,
            sample.$1,
            100,
          );
          addTearDown(app.dispose);
          app.active.updateState(
            (state) => state.copyWith(
              processingMastery: 1700,
              useMassProcessing: true,
              recipeVariantChoices: {
                if (sample.$2 != null) sample.$1: sample.$2!,
              },
            ),
            immediate: true,
          );
          await tester.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('screen'),
              child: AppOverlayCoordinatorHost(
                child: MaterialApp(
                  theme: spec.materialTheme(),
                  home: ThemeSpecScope(
                    spec: spec,
                    child: MediaQuery(
                      data: MediaQueryData(
                        size: size,
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: Scaffold(
                        backgroundColor: spec.palette.canvas,
                        body: PlannerView(
                          controller: app.active,
                          externalActions: PlannerExternalActions(
                            openRecipeBook: (_) {},
                            copyName: (_) async {},
                            checkPrices: (_) async =>
                                throw StateError('No live market'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final step = app.active.plan.value.steps.singleWhere(
            (s) => s.name == sample.$1,
          );
          expect(step.count, sample.$3);
          expect(step.produced, 100);
          expect(step.batchSize, sample.$4);
          final summary = find.byKey(
            ValueKey('planner-step-summary:${sample.$1}'),
          );
          await tester.ensureVisible(summary);
          await tester.pumpAndSettle();
          final massLabel = find.descendant(
            of: summary,
            matching: find.textContaining('Mass batches'),
          );
          expect(massLabel, sample.$4 == 1 ? findsNothing : findsOneWidget);
          expect(
            find.descendant(of: summary, matching: find.text('Results')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await capture(
            tester,
            '${spec.id}-$scale-${sample.$1}-${sample.$2}',
            Offset.zero & size,
          );
          await tester.pumpWidget(const SizedBox.shrink());
        }
      });
    }
  }
}
