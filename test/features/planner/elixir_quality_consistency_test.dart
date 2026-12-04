import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/shared/quality_grade_button.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/native_preview_fonts.dart';
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  final repository = CatalogRepository.cached(catalog);
  test('all declared elixir pairs use quality controls in every formula', () {
    final report = <Map<String, Object?>>[];
    for (final craftMode in CraftMode.values) {
      final app = fixture.controller(
        catalog,
        craftMode,
        'Corruption Draught',
        10,
      );
      addTearDown(app.dispose);
      final mode = app.active;
      for (final recipe in mode.recipes.values.toList()) {
        if (recipe.name == 'Tenacious Origin of Life') continue;
        final variants = recipe.variants.isEmpty ? [null] : recipe.variants;
        for (final variant in variants) {
          if (variant != null) {
            mode.selectRecipeVariant(
              recipeName: recipe.name,
              variantId: variant.id,
            );
          }
          final selected = mode.selectedRecipe(recipe.name)!;
          for (final ingredient in selected.ingredients) {
            final options = ingredient.options;
            final knownBlue = options
                .where((name) => repository.itemIconGrade(name) == 2)
                .firstOrNull;
            if (options.length != 2 ||
                knownBlue == null ||
                repository.itemIconGrade(ingredient.name) != 1 ||
                repository.recipe(CraftMode.alchemy, ingredient.name)?.type !=
                    'alchemy' ||
                !options.contains(knownBlue) ||
                ingredient.substituteRatios[ingredient.name] != 1 ||
                ((ingredient.substituteRatios[knownBlue] ?? 0) - 1 / 3).abs() >
                    .000001) {
              continue;
            }
            expect(
              mode.declaredBlueIngredientPair(
                parentName: recipe.name,
                ingredientName: ingredient.name,
              ),
              (normal: ingredient.name, blue: knownBlue),
              reason:
                  '${craftMode.name}/${recipe.name}/${variant?.id}/${ingredient.name}',
            );
            report.add({
              'mode': craftMode.name,
              'recipe': recipe.name,
              'variant': variant?.id,
              'green': ingredient.name,
              'blue': knownBlue,
            });
          }
        }
      }
    }
    expect(report.length, greaterThan(30));
    final directory = Platform.environment['BSL_ELIXIR_CAPTURE'];
    if (directory != null) {
      File(
        '$directory/catalog-coverage.json',
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
    }
  });

  test(
    'pair recognition excludes ordinary, mismatched and extra alternatives',
    () {
      const green = (name: 'Elixir of Perforation', quantity: 30.0);
      const blue = (name: 'Elixir of Brutal Perforation', quantity: 10.0);
      expect(repository.elixirQualityPair([blue, green]), (
        normal: green.name,
        blue: blue.name,
      ));
      for (final rows in [
        [green],
        [green, blue, (name: 'Water', quantity: 1.0)],
        [green, (name: blue.name, quantity: 15.0)],
        [(name: green.name, quantity: 0.0), (name: blue.name, quantity: 0.0)],
        [
          (name: 'Wheat', quantity: 30.0),
          (name: 'High-Quality Wheat', quantity: 10.0),
        ],
      ]) {
        expect(repository.elixirQualityPair(rows), isNull);
      }
    },
  );

  test(
    'Corruption qualities retain ratios, independent choices, batches and inventory',
    () {
      for (final craftMode in [CraftMode.alchemy, CraftMode.processing]) {
        final app = fixture.controller(
          catalog,
          craftMode,
          'Corruption Draught',
          100,
        );
        addTearDown(app.dispose);
        final mode = app.active;
        mode.commitInventory('Elixir of Brutal Perforation', '2');
        final inventory = Map.of(mode.state.value.inventory);
        for (final variant in mode.recipes['Corruption Draught']!.variants) {
          mode.selectRecipeVariant(
            recipeName: 'Corruption Draught',
            variantId: variant.id,
          );
          for (final grade in ['normal', 'blue', 'normal', 'blue']) {
            mode.selectIngredientGrade(
              parentName: 'Corruption Draught',
              ingredientName: 'Elixir of Perforation',
              selectedName: 'Elixir of Perforation',
              grade: grade,
            );
            final step = mode.plan.value.steps.singleWhere(
              (s) => s.name == 'Corruption Draught',
            );
            final input = step.ingredients.singleWhere(
              (i) => i.original == 'Elixir of Perforation',
            );
            expect(
              input.name,
              grade == 'blue'
                  ? 'Elixir of Brutal Perforation'
                  : 'Elixir of Perforation',
            );
            expect(input.need, grade == 'blue' ? 100 : 300);
            expect(
              input.grade,
              'normal',
              reason: 'Never apply the declared quality ratio twice',
            );
            expect(mode.state.value.inventory, inventory);
          }
          mode.selectIngredientGrade(
            parentName: 'Corruption Draught',
            ingredientName: 'Elixir of Draining',
            grade: 'normal',
          );
          expect(
            mode.selectedIngredientGrade(
              parentName: 'Corruption Draught',
              ingredientName: 'Elixir of Perforation',
              selectedName: 'Elixir of Brutal Perforation',
            ),
            'blue',
          );
          mode.selectIngredientGrade(
            parentName: 'Corruption Draught',
            ingredientName: 'Elixir of Perforation',
            grade: 'auto',
          );
          expect(
            mode.hasManualIngredientChoice(
              parentName: 'Corruption Draught',
              ingredientName: 'Elixir of Perforation',
              selectedName: 'Elixir of Perforation',
            ),
            isFalse,
          );
          expect(
            mode.selectedIngredientGrade(
              parentName: 'Corruption Draught',
              ingredientName: 'Elixir of Draining',
              selectedName: 'Elixir of Draining',
            ),
            'normal',
          );
        }
      }
    },
  );

  test(
    'legacy blue preferences keep their selection without rewriting saved data',
    () {
      final app = fixture.controller(
        catalog,
        CraftMode.alchemy,
        'Corruption Draught',
        10,
      );
      addTearDown(app.dispose);
      final mode = app.active;
      mode.updateState(
        (state) => state.copyWith(
          ingredientGrades: {
            'recipe:Corruption Draught:Elixir of Perforation': 'blue',
          },
        ),
      );
      final before = app.documentSnapshot.toJson();
      final input = mode.plan.value.steps
          .singleWhere((s) => s.name == 'Corruption Draught')
          .ingredients
          .singleWhere((i) => i.original == 'Elixir of Perforation');
      expect(input.name, 'Elixir of Brutal Perforation');
      expect(input.need, 10);
      expect(
        mode.selectedIngredientGrade(
          parentName: 'Corruption Draught',
          ingredientName: 'Elixir of Perforation',
          selectedName: input.baseName,
        ),
        'blue',
      );
      expect(app.documentSnapshot.toJson(), before);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'Need First keeps legacy blue selected with no duplicate swap $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1600, 1200);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final app = fixture.controller(
          catalog,
          CraftMode.alchemy,
          'Corruption Draught',
          10,
        );
        addTearDown(app.dispose);
        final mode = app.active;
        mode.updateState(
          (s) => s.copyWith(
            ingredientGrades: {
              'recipe:Corruption Draught:Elixir of Perforation': 'blue',
            },
            inventory: {
              for (final i
                  in mode.selectedRecipe('Corruption Draught')!.ingredients)
                if (i.name != 'Elixir of Perforation') i.name: 1000,
            },
          ),
        );
        final before = app.documentSnapshot.toJson();
        final spec = SakuraNightGardenSpec.theme;
        await tester.pumpWidget(
          AppOverlayCoordinatorHost(
            child: MaterialApp(
              theme: spec.materialTheme(),
              home: ThemeSpecScope(
                spec: spec,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(1600, 1200),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: Scaffold(
                    body: PlannerView(
                      controller: mode,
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
        );
        await tester.pumpAndSettle();
        final quality = find.byKey(
          const ValueKey('need-quality:Elixir of Brutal Perforation'),
        );
        expect(quality, findsOneWidget);
        final blue = find.descendant(
          of: quality,
          matching: find.byWidgetPredicate(
            (w) => w is QualityGradeButton && w.grade == 'blue',
          ),
        );
        expect(tester.widget<QualityGradeButton>(blue).selected, isTrue);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is AppSubstituteButton &&
                w.semanticLabel ==
                    'Change ingredient Elixir of Brutal Perforation',
          ),
          findsNothing,
        );
        expect(app.documentSnapshot.toJson(), before);
        await tester.ensureVisible(blue);
        await tester.tap(
          find.descendant(
            of: quality,
            matching: find.byWidgetPredicate(
              (w) => w is QualityGradeButton && w.grade == 'normal',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          mode.plan.value.steps
              .singleWhere((s) => s.name == 'Corruption Draught')
              .ingredients
              .singleWhere((i) => i.original == 'Elixir of Perforation')
              .need,
          30,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'Perforation shared queue and ingredient controls ${spec.id} $scale',
        (tester) async {
          const size = Size(1600, 1350);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final app = fixture.controller(
            catalog,
            CraftMode.processing,
            'Corruption Draught',
            10,
          );
          addTearDown(app.dispose);
          final mode = app.active;
          mode.selectIngredientGrade(
            parentName: 'Corruption Draught',
            ingredientName: 'Elixir of Perforation',
            grade: 'blue',
          );
          mode.updateState(
            (s) => s.copyWith(
              inventory: {
                for (final i
                    in mode.selectedRecipe('Corruption Draught')!.ingredients)
                  if (i.name != 'Elixir of Perforation') i.name: 1000,
                'Elixir of Perforation': 10,
              },
            ),
          );
          await tester.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('capture'),
              child: AppOverlayCoordinatorHost(
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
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
                          controller: mode,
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
          final queue = find.byKey(
            const PageStorageKey<String>('planner-craft-queue'),
          );
          final quality = find.byKey(
            PlannerActionKeys.row(
              'P14',
              'queue-title:Corruption Draught:Elixir of Perforation',
            ),
          );
          await tester.scrollUntilVisible(
            quality,
            140,
            scrollable: find
                .descendant(of: queue, matching: find.byType(Scrollable))
                .first,
          );
          await tester.pumpAndSettle();
          Finder grade(String value) => find.descendant(
            of: quality,
            matching: find.byWidgetPredicate(
              (w) => w is QualityGradeButton && w.grade == value,
            ),
          );
          expect(grade('normal'), findsOneWidget);
          expect(grade('blue'), findsOneWidget);
          expect(
            tester.widget<QualityGradeButton>(grade('blue')).selected,
            isTrue,
          );
          expect(
            tester
                .getRect(grade('normal'))
                .overlaps(tester.getRect(grade('blue'))),
            isFalse,
          );
          expect(
            find.byKey(
              const ValueKey(
                'planner-substitute-panel:Corruption Draught:Elixir of Perforation',
              ),
            ),
            findsNothing,
          );
          for (final element in find.byType(Image).evaluate()) {
            await tester.runAsync(
              () => precacheImage((element.widget as Image).image, element),
            );
          }
          await tester.pumpAndSettle();
          final directory = Platform.environment['BSL_ELIXIR_CAPTURE'];
          if (directory != null) {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')),
            );
            final rect = tester.getRect(
              find
                  .ancestor(
                    of: quality,
                    matching: find.byWidgetPredicate(
                      (w) => w.runtimeType.toString() == '_QueueStepCard',
                    ),
                  )
                  .first,
            );
            await tester.runAsync(() async {
              final image = await (boundary.debugLayer! as OffsetLayer).toImage(
                rect,
                pixelRatio: 1.25,
              );
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$directory/queue-${spec.id}-$scale.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await tester.tap(grade('normal'));
          await tester.pumpAndSettle();
          expect(
            mode.plan.value.steps
                .singleWhere((s) => s.name == 'Corruption Draught')
                .ingredients
                .singleWhere((i) => i.original == 'Elixir of Perforation')
                .need,
            30,
          );
          // Expanded ingredient rows inherit the exact same two grade buttons.
          mode.toggleIngredients('Corruption Draught');
          final ingredientQuality = find.byKey(
            PlannerActionKeys.row(
              'P14',
              'Corruption Draught:Elixir of Perforation',
            ),
          );
          await tester.scrollUntilVisible(
            ingredientQuality,
            180,
            scrollable: find
                .descendant(of: queue, matching: find.byType(Scrollable))
                .first,
          );
          await tester.pumpAndSettle();
          final blue = find.descendant(
            of: ingredientQuality,
            matching: find.byWidgetPredicate(
              (w) => w is QualityGradeButton && w.grade == 'blue',
            ),
          );
          expect(blue, findsOneWidget);
          await tester.tap(blue);
          await tester.pumpAndSettle();
          expect(
            mode.plan.value.steps
                .singleWhere((s) => s.name == 'Corruption Draught')
                .ingredients
                .singleWhere((i) => i.original == 'Elixir of Perforation')
                .need,
            10,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
