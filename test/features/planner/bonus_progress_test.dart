import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_scenery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_BONUS_PROGRESS_CAPTURE'];
  if (studioTrial && Platform.isWindows) setUpAll(loadNativePreviewFonts);
  for (final (mode, target, first, material) in [
    (CraftMode.cooking, 'Pickled Vegetables', 'Vinegar', 'Wheat'),
    (CraftMode.alchemy, "Clown's Blood", 'Clear Liquid Reagent', 'Salt'),
  ]) {
    testWidgets(
      '$target keeps ingredient disclosure and progress separate from Planner',
      (tester) async {
        configureApplicationTestSurface(tester, const Size(1570, 940));
        final spec = WaterThemes.koiRain;
        final h = (await tester.runAsync(
          () => ApplicationTestHarness.create(
            backgroundId: spec.id,
            activeMode: mode,
            view: 'bonus',
          ),
        ))!;
        final controller = h.bundle.controller.active;
        final original = controller.state.value;
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: AppOverlayCoordinatorHost(
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: spec.materialTheme(),
                home: ThemeSpecScope(
                  spec: spec,
                  child: Scaffold(
                    body: Stack(
                      fit: StackFit.expand,
                      children: [
                        WaterScenery(spec: spec, rail: false),
                        WorkspaceShell(
                          mode: mode,
                          destination: ShellDestination.bonusRecipes,
                          onDestinationChanged: (_) {},
                          onModeChanged: (_) {},
                          child: BonusView(
                            controller: controller,
                            externalActions: PlannerExternalActions(
                              openRecipeBook: (_) {},
                              copyName: (_) async {},
                              checkPrices: (_) async =>
                                  throw UnsupportedError('Offline'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        try {
          await tester.pumpAndSettle();

          Future<void> tap(Key key) async {
            await tester.tap(find.byKey(key));
            await tester.pumpAndSettle();
          }

          Future<void> snapshot(String state) async {
            if (capture != null) {
              for (final element in find.byType(Image).evaluate()) {
                await tester.runAsync(
                  () => precacheImage((element.widget as Image).image, element),
                );
              }
              await tester.pumpAndSettle();
              final layer =
                  boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary;
              await tester.runAsync(() async {
                final image = await layer.toImage();
                try {
                  final bytes = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  await File(
                    '$capture/bonus-progress-${mode.key}-$state.png',
                  ).writeAsBytes(bytes!.buffer.asUint8List());
                } finally {
                  image.dispose();
                }
              });
            }
          }

          Finder ingredients(String step) => find.byWidgetPredicate((w) {
            final key = w.key;
            return key is ValueKey<String> &&
                key.value.startsWith('P11:$step:');
          });
          final requiredMaterial = find.descendant(
            of: find.byKey(const PageStorageKey<String>('planner-need-first')),
            matching: find.text(material),
          );
          final complete = PlannerActionKeys.row('P08', first);
          final next = PlannerActionKeys.row('P08', target);
          const completed = ValueKey('planner-completed-disclosure');
          final single = mode == CraftMode.cooking
              ? 'Grilled Bird Meat'
              : 'Pure Powder Reagent';
          await tap(ValueKey('bonus-quick:$single'));
          controller.updateState(
            (s) => s.copyWith(
              bonusWant: 5000,
              cookingMastery: 1894,
              substituteChoices: {
                ...s.substituteChoices,
                if (mode == CraftMode.cooking) ...{
                  'recipe:Grilled Bird Meat:Bird Meat': 'Chicken Meat',
                  'recipe:Grilled Bird Meat:Cooking Oil': 'Deep Frying Oil',
                },
              },
            ),
          );
          await tester.pumpAndSettle();
          Future<void> resize(String recipe, String item, String input) async {
            final total = find.byKey(
              ValueKey('planner-ingredient-batch-quantity:$recipe:$item'),
            );
            await tester.ensureVisible(total);
            await tester.pumpAndSettle();
            await tester.tap(total);
            await tester.pumpAndSettle();
            final editor = find.byWidgetPredicate(
              (w) => w is TextField && w.focusNode?.hasFocus == true,
            );
            await tester.enterText(editor, input);
            await tester.pump();
            if (recipe == single) await snapshot('editing');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
            final top = find.descendant(
              of: find.byKey(BonusActionKeys.b02),
              matching: find.byType(TextField),
            );
            expect(
              tester
                  .widget<TextField>(top)
                  .controller!
                  .text
                  .replaceAll('.', ''),
              controller.state.value.bonusWant.toString(),
            );
          }

          final item = controller.bonusPlan.steps.single.ingredients.firstWhere(
            (i) =>
                i.name ==
                (mode == CraftMode.cooking ? 'Chicken Meat' : 'Sugar'),
          );
          await resize(single, item.original, '3.003');
          final resized = controller.bonusPlan.steps.single;
          expect(resized.count, mode == CraftMode.cooking ? 1501 : 3003);
          expect(controller.state.value.bonusWant, resized.produced.floor());
          await snapshot('resized');
          tester.view.physicalSize = const Size(1200, 760);
          tester.platformDispatcher.textScaleFactorTestValue = 1.4;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await tester.pumpAndSettle();
          await snapshot('resized-small');
          expect(tester.takeException(), isNull);
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.physicalSize = const Size(1570, 940);
          await tester.pumpAndSettle();
          await tap(ValueKey('bonus-quick:$target'));
          controller.commitAmount('2000', bonus: true);
          await tester.pumpAndSettle();
          expect(controller.state.value.bonusWant, 2000);
          expect(ingredients(first), findsWidgets);
          await tap(PlannerActionKeys.row('P09', first));
          await tap(PlannerActionKeys.row('P09', target));
          expect(ingredients(first), findsNothing);
          expect(ingredients(target), findsWidgets);
          final swap = find.byWidgetPredicate((w) {
            final key = w.key;
            return key is ValueKey<String> &&
                key.value.startsWith('P12:step:$target:');
          });
          await tester.tap(swap);
          await tester.pumpAndSettle();
          final substitute = mode == CraftMode.cooking
              ? 'Pumpkin'
              : 'Rhino Blood';
          double previewMissing() => tester
              .widget<MissingCountBadge>(
                find.byKey(ValueKey('choice-missing:$substitute')),
              )
              .missing;
          double bonusMissing() => controller.bonusPlan.missing
              .singleWhere((row) => row.name == substitute)
              .missing;
          final queuePreview = previewMissing();
          await tap(PlannerActionKeys.row('P13', substitute));
          expect(queuePreview, greaterThan(0));
          expect(queuePreview, bonusMissing());
          expect(find.text(substitute), findsNWidgets(2));
          expect(ingredients(first), findsNothing);
          expect(ingredients(target), findsWidgets);
          expect(requiredMaterial, findsOneWidget);
          expect(find.byKey(next), findsOneWidget);
          await snapshot('ready');
          final swapped = controller.bonusPlan.steps
              .singleWhere((s) => s.name == target)
              .ingredients
              .singleWhere((i) => i.name == substitute);
          await resize(target, swapped.original, '1.001');
          expect(controller.state.value.bonusWant, isNot(2000));
          expect(ingredients(first), findsNothing);
          expect(ingredients(target), findsWidgets);
          expect(find.text(substitute), findsNWidgets(2));
          await tap(
            PlannerActionKeys.row(
              'P12',
              'missing:$substitute:${swapped.substituteGroup}',
            ),
          );
          expect(previewMissing(), bonusMissing());
          expect(previewMissing(), isNot(queuePreview));
          await snapshot('substitute');
          await tap(PlannerActionKeys.row('P13', substitute));
          await tap(complete);
          expect(find.byKey(complete), findsNothing);
          expect(find.byKey(next), findsOneWidget);
          expect(requiredMaterial, findsNothing);
          expect(controller.state.value.inventory, original.inventory);
          expect(
            controller.state.value.completedSteps,
            original.completedSteps,
          );
          expect(find.byKey(PlannerActionKeys.p07), findsOneWidget);
          await tap(completed);
          await snapshot('completed');
          tester.view.physicalSize = const Size(1200, 712);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey('planner-undo-recipe:$first')).hitTestable(),
            findsOneWidget,
          );
          await snapshot('compact');
          tester.view.physicalSize = const Size(1570, 940);
          await tester.pumpAndSettle();
          await tap(ValueKey('planner-undo-recipe:$first'));
          expect(find.byKey(complete), findsOneWidget);
          expect(requiredMaterial, findsOneWidget);
          expect(ingredients(first), findsNothing);
          expect(ingredients(target), findsWidgets);
          expect(find.byKey(completed), findsNothing);
          await snapshot('restored');
          await tap(complete);
          await tap(const ValueKey('planner-undo-completion'));
          expect(find.byKey(complete), findsOneWidget);
          await tap(complete);
          await tap(next);
          await tap(PlannerActionKeys.p07);
          expect(find.byKey(complete), findsOneWidget);
          expect(find.byKey(next), findsOneWidget);
          expect(find.byKey(completed), findsNothing);
          await tap(complete);
          controller.commitAmount('500', bonus: true);
          await tester.pumpAndSettle();
          expect(find.byKey(complete), findsOneWidget);
          expect(find.byKey(completed), findsNothing);
          await tap(complete);
          final otherTarget = mode == CraftMode.cooking
              ? 'Beer'
              : 'Pure Powder Reagent';
          await tap(ValueKey('bonus-quick:$otherTarget'));
          expect(find.byKey(completed), findsNothing);
          expect(
            find.byKey(PlannerActionKeys.row('P08', otherTarget)),
            findsOneWidget,
          );
          final after = controller.state.value;
          expect(after.target, original.target);
          expect(after.want, original.want);
          expect(after.inventory, original.inventory);
          expect(after.completedSteps, original.completedSteps);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(h.dispose);
        }
      },
      skip: !studioTrial || !Platform.isWindows,
    );
  }
}
