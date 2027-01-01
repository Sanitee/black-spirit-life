import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/features/shared/mode_item_icon.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/action_hint_finder.dart';
import '../../support/application_test_harness.dart';
import 'recipe_worker_fixture.dart';

void main() {
  testWidgets(
    'worker item and recipe searches clear without changing the plan',
    (tester) async {
      final c = RecipeWorkerController(
        catalogBuilder: workerCatalog,
        loadMap: () async => workerMap(),
        loadEconomics: () async => workerEconomics(),
        initial: BdoRecipeWorkerPreferences(target: 'Target', budget: 8),
        onSave: (_) {},
      );
      await tester.runAsync(c.load);
      c.showPage(RecipeWorkerPage.items);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: RecipeWorkerPanel(
                controller: c,
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = c.plan;
      final itemSearch = find.byKey(
        const ValueKey('recipe-workers-item-search'),
      );
      await tester.enterText(itemSearch, 'not-there');
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: itemSearch,
          matching: find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == 'Clear search',
          ),
        ),
      );
      await tester.pump();
      expect(c.itemQuery, isEmpty);
      c.showPage(RecipeWorkerPage.recipe);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('recipe-workers-picker')));
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('recipe-workers-recipe-search'));
      await tester.enterText(search, 'not-there');
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: search,
          matching: find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == 'Clear search',
          ),
        ),
      );
      await tester.pump();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(search, findsOneWidget);
      expect(c.targets, ['Target']);
      expect(identical(c.plan, before), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': [
        'C:/Windows/Fonts/segoeui.ttf',
        'C:/Windows/Fonts/seguisb.ttf',
        'C:/Windows/Fonts/segoeuib.ttf',
      ],
      'Georgia': [
        'C:/Windows/Fonts/georgia.ttf',
        'C:/Windows/Fonts/georgiab.ttf',
      ],
      'Roboto': [
        'D:/Tools/flutter/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
      ],
      'MaterialIcons': [
        'D:/Tools/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      ],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final file in entry.value) {
        loader.addFont(File(file).readAsBytes().then(ByteData.sublistView));
      }
      await loader.load();
    }
  });
  testWidgets(
    'budget edits disable additions immediately; zero CP disables all plus buttons',
    (tester) async {
      final c = RecipeWorkerController(
        catalogBuilder: workerCatalog,
        loadMap: () async => workerMap(),
        loadEconomics: () async => workerEconomics(),
        initial: BdoRecipeWorkerPreferences(target: 'Target', budget: 8),
        onSave: (_) {},
      );
      await tester.runAsync(c.load);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: RecipeWorkerPanel(
                controller: c,
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(c.error, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('recipe-workers-budget')),
        '0',
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('recipe-workers-plus-A')),
            )
            .onPressed,
        isNull,
      );
      await tester.pump(const Duration(milliseconds: 350));
      for (var i = 0; i < 100 && c.busy; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(c.busy, isFalse);
      await tester.pumpAndSettle();
      expect(c.plan!.spent, 0);
      expect(c.plan!.remaining, 0);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('recipe-workers-plus-B')),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'checklist skips worker-only plans and choices without deleting them',
    (tester) async {
      final c = RecipeWorkerController(
        catalogBuilder: workerCatalog,
        loadMap: () async => workerMap(),
        loadEconomics: () async => workerEconomics(),
        initial: BdoRecipeWorkerPreferences(target: 'Part', budget: 8),
        onSave: (_) {},
      );
      await tester.runAsync(() async {
        await c.load();
        await c.checklistCandidates;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: RecipeWorkerPanel(
                controller: c,
                checklist: true,
                hasSpot: (name) => name == 'Milk',
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Part'), findsNothing);
      expect(find.text('0 / 0'), findsNothing);
      await tester.tap(find.text('Add recipe'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('Other'), findsNothing);
      expect(find.text('Target'), findsOneWidget);
      expect(c.targets, ['Part']);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets(
    'checklist marks only its own state and exposes only real spot actions',
    (tester) async {
      BdoRecipeWorkerPreferences? saved;
      final c = RecipeWorkerController(
        catalogBuilder: workerCatalog,
        loadMap: () async => workerMap(),
        loadEconomics: () async => workerEconomics(),
        initial: BdoRecipeWorkerPreferences(target: 'Target', budget: 8),
        onSave: (v) => saved = v,
      );
      await tester.runAsync(c.load);
      String? shown;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              child: RecipeWorkerPanel(
                controller: c,
                checklist: true,
                hasSpot: (name) => name == 'Milk',
                onSpot: (name) => shown = name,
                artwork: (_, size) => SizedBox.square(dimension: size),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('A'), findsNothing);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(saved!.checkedItems, {'Milk'});
      await tester.tap(findActionHint('Show gathering spot'));
      expect(shown, 'Milk');
      expect(c.plan!.spent, 8);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  for (final spec in [
    StandardSpec.theme,
    SakuraNightGardenSpec.theme,
    IlluminatedLedgerSpec.theme,
  ]) {
    for (final width in [280.0, 440.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('actual artwork ${spec.id} panel $width at $scale', (
          tester,
        ) async {
          configureApplicationTestSurface(tester, const Size(950, 1000));
          final harness = (await tester.runAsync(
            () => ApplicationTestHarness.create(backgroundId: spec.id),
          ))!;
          final app = harness.bundle.controller;
          final recipes = <String, Recipe>{};
          for (final mode in app.modes.values) {
            for (final r in mode.recipes.values) {
              if (r.isCraftable || recipes[r.name]?.isCraftable != true) {
                recipes[r.name] = r;
              }
            }
          }
          final c = RecipeWorkerController(
            catalogBuilder: () =>
                RecipeWorkerCatalog(recipes, app.plannerRules),
            loadMap: BdoResourceMapLoader.loadBundled,
            loadEconomics: BdoWorkerEconomicsLoader.loadBundled,
            initial: BdoRecipeWorkerPreferences(
              target: width == 280 ? 'Beer' : 'Milk Tea',
              budget: 78,
            ),
            onSave: (_) {},
          );
          await tester.runAsync(c.load);
          expect(c.error, isNull);
          String? focusedNode;
          const key = ValueKey('worker-capture');
          await tester.pumpWidget(
            MaterialApp(
              theme: spec.materialTheme(),
              home: ThemeSpecScope(
                spec: spec,
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: width,
                        height: 960,
                        child: RepaintBoundary(
                          key: key,
                          child: ResourceMapThemeAdapter(
                            spec: spec,
                            child: AppSurface(
                              padding: const EdgeInsets.all(10),
                              child: RecipeWorkerPanel(
                                controller: c,
                                onNode: (node) => focusedNode = node,
                                artwork: (name, size) => ModeItemIcon(
                                  controller: app.active,
                                  catalogRepository: CatalogRepository(
                                    harness.bundle.catalog,
                                  ),
                                  name: name,
                                  size: size,
                                ),
                              ),
                            ),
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
          await tester.runAsync(() async {
            await Future.wait([
              for (final e in find.byType(Image).evaluate())
                precacheImage((e.widget as Image).image, e),
            ]);
          });
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final budget = tester.getRect(
            find.byKey(const ValueKey('recipe-workers-cp-field-CP budget')),
          );
          final remaining = tester.getRect(
            find.byKey(const ValueKey('recipe-workers-cp-field-CP left')),
          );
          expect(budget.size, remaining.size);
          expect(budget.top, remaining.top);
          expect(find.byType(Image), findsWidgets);
          for (final crop in [
            'Wheat',
            'Potato',
            'Corn',
            'Barley',
            'Sweet Potato',
          ]) {
            expect(find.text(crop), findsOneWidget);
          }
          expect(find.textContaining('per hour'), findsNothing);
          if (width == 280) {
            Future<void> tapVisible(Finder finder) async {
              await Scrollable.ensureVisible(
                tester.element(finder),
                alignment: .5,
              );
              await tester.pumpAndSettle();
              await tester.tap(finder);
              await tester.pumpAndSettle();
            }

            final grain = c.demands.single;
            for (final grade in ['item:7009', 'item:7014']) {
              expect(
                find.byKey(ValueKey('recipe-workers-plus-${grain.id}/$grade')),
                findsNothing,
              );
            }
            final crop = find.byKey(
              ValueKey('worker-source-label-${grain.id}/item:7004'),
            );
            await tapVisible(crop);
            expect(focusedNode, '1205');
            expect(c.sourcePreview(grain.id, 'item:7004')!.total, 1);
            expect(find.text('Shuri Farm'), findsOneWidget);
            expect(find.text('1/1'), findsOneWidget);
            expect(find.text('Sweet Potato Farming'), findsNothing);
            expect(find.text('Regular · High-quality · Special'), findsNothing);
            final next = find.byKey(
              const ValueKey('recipe-worker-next-source'),
            );
            expect(next, findsNothing);

            final list = find.byKey(
              const ValueKey('recipe-worker-source-list'),
            );
            expect(list, findsNothing);
            expect(
              find.descendant(
                of: find.byKey(const ValueKey('recipe-worker-focus-1205')),
                matching: find.byType(BdoNodeTypeImage),
              ),
              findsOneWidget,
            );
            final corn = find.byKey(
              ValueKey('worker-source-label-${grain.id}/item:7005'),
            );
            await tapVisible(corn);
            expect(find.text('1/4'), findsOneWidget);
            await tapVisible(next);
            final name = find.text(
              c.sourcePreview(grain.id, 'item:7005')!.node.siteName,
            );
            final count = find.text('2/4');
            expect(
              tester.getCenter(name).dy,
              closeTo(tester.getCenter(count).dy, 1),
            );
            expect(
              tester.getCenter(next).dy,
              closeTo(tester.getCenter(count).dy, 1),
            );
            // Long site names can wrap at narrow widths and large text sizes.
            final siteName = tester.renderObject<RenderParagraph>(name);
            expect(siteName.didExceedMaxLines, isFalse);
            expect(tester.widget<Text>(name).style?.fontSize, 16);
            final sites = c.sourcePreview(grain.id, 'item:7005')!.sites;
            final plan = c.plan;
            final currentId = focusedNode;
            final otherSites = sites
                .where((node) => node.id != currentId)
                .toList();
            Finder siteButton(BdoWorkerNode site) =>
                find.byKey(ValueKey('recipe-worker-focus-${site.id}'));
            await tapVisible(list);
            expect(focusedNode, currentId);
            for (final site in sites) {
              final artwork = find.descendant(
                of: siteButton(site),
                matching: find.byType(BdoNodeTypeImage),
              );
              expect(
                tester.widget<BdoNodeTypeImage>(artwork).sourceIconType,
                site.supportedSourceIconType,
              );
            }
            await tester.tap(list);
            await tester.pumpAndSettle();
            expect(siteButton(otherSites.first), findsNothing);
            await tester.tap(list);
            await tester.pumpAndSettle();
            // Measure relative to the list because scrolling it into view moves
            // the entire panel. No farm or control should move within the list.
            final cornList = find.byKey(
              ValueKey('recipe-worker-sources-${grain.id}/item:7005'),
            );
            Rect withinCorn(Finder finder) =>
                tester.getRect(finder).shift(-tester.getTopLeft(cornList));
            List<Rect> positions() => [
              for (final site in sites) withinCorn(siteButton(site)),
              withinCorn(list),
              withinCorn(next),
            ];
            bool highlighted(BdoWorkerNode site) =>
                tester
                    .widget<Semantics>(
                      find
                          .ancestor(
                            of: siteButton(site),
                            matching: find.byType(Semantics),
                          )
                          .first,
                    )
                    .properties
                    .selected ==
                true;
            final original = positions();
            for (var i = 1; i < sites.length; i++) {
              expect(
                original[i].top,
                greaterThanOrEqualTo(original[i - 1].bottom),
              );
            }
            final last = sites.last;
            await tapVisible(siteButton(last));
            expect(positions(), original);
            expect(sites.where(highlighted), [last]);
            expect(focusedNode, last.id);
            expect(find.text('4/4'), findsOneWidget);
            for (final site in sites) {
              expect(siteButton(site), findsOneWidget);
            }
            await tapVisible(next);
            expect(focusedNode, sites.first.id);
            expect(positions(), original);
            expect(sites.where(highlighted), [sites.first]);
            final barleyId = c
                .materialChoices(grain)
                .singleWhere((r) => r.label == 'Barley')
                .resource
                .id;
            final barley = find.byKey(
              ValueKey('worker-source-label-${grain.id}/$barleyId'),
            );
            await tapVisible(barley);
            final barleyList = find.descendant(
              of: find.byKey(
                ValueKey('recipe-worker-sources-${grain.id}/$barleyId'),
              ),
              matching: list,
            );
            await tapVisible(barleyList);
            final barleySites = c.sourcePreview(grain.id, barleyId)!.sites;
            await tapVisible(siteButton(barleySites.last));
            expect(focusedNode, barleySites.last.id);
            expect(barleySites.where(highlighted), [barleySites.last]);
            expect(sites.where(highlighted), isEmpty);
            for (final site in [...barleySites, ...sites]) {
              expect(siteButton(site), findsOneWidget);
            }
            await tapVisible(siteButton(sites.first));
            expect(focusedNode, sites.first.id);
            expect(c.previewNodeId, sites.first.id);
            await tapVisible(barleyList);
            expect(siteButton(barleySites.first), findsNothing);
            expect(siteButton(barleySites.last), findsOneWidget);
            await tapVisible(barley);
            expect(siteButton(barleySites.last), findsNothing);
            for (final site in sites) {
              expect(siteButton(site), findsOneWidget);
            }
            expect(c.previewNodeId, sites.first.id);
            expect(c.plan, same(plan));
            expect(find.text('In plan'), findsNothing);
            expect(find.text('Corn Farming'), findsNothing);
            await tapVisible(corn);
            await tapVisible(crop);
            await tapVisible(
              find.byKey(ValueKey('worker-source-count-${grain.id}/null')),
            );
            await tapVisible(list);
            final farms = c.sourcePreview(grain.id, null)!.sites;
            expect(farms, hasLength(15));
            for (final farm in farms) {
              final item = farm.outputs.singleWhere((o) => o.isPrimary).name;
              final label = switch (farm.id) {
                '171' => 'Corn · West',
                '172' => 'Corn · East',
                _ => item,
              };
              final row = siteButton(farm);
              expect(
                find.descendant(of: row, matching: find.text(farm.siteName)),
                findsOneWidget,
              );
              expect(
                find.descendant(of: row, matching: find.text(label)),
                findsOneWidget,
              );
              final icon = find.descendant(
                of: row,
                matching: find.byType(ModeItemIcon),
              );
              expect(tester.widget<ModeItemIcon>(icon).name, item);
            }
            await tapVisible(find.text('Corn · West'));
            expect(focusedNode, '171');
            await tapVisible(find.text('Corn · East'));
            expect(focusedNode, '172');
            expect(c.plan, same(plan));
            expect(tester.takeException(), isNull);
          }
          final output = Platform.environment['BSL_RECIPE_WORKERS_CAPTURE_DIR'];
          if (output != null) {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(key),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final file = File('$output/workers-${spec.id}-$width-$scale.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await tester.pumpWidget(const SizedBox());
          c.dispose();
          await tester.runAsync(harness.dispose);
        });
      }
    }
  }
}
