import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_catalog.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/features/shared/mode_item_icon.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  setUpAll(loadNativePreviewFonts);
  for (final grains in [false, true]) {
    testWidgets(
      grains
          ? 'Node guide, investment list and Grain show the same farm plots'
          : 'Plan entry shows the guide, targets and CP together on the left',
      (tester) async {
        configureApplicationTestSurface(tester, const Size(1540, 940));
        final loaded = (await tester.runAsync(
          () => ApplicationTestHarness.create(
            backgroundId: WaterThemes.koiRain.id,
          ),
        ))!;
        await tester.runAsync(loaded.disposeControllerOnly);
        final harness = loaded.rebindControllerInCurrentZone();
        final app = harness.bundle.controller;
        final data = (await tester.runAsync(BdoResourceMapLoader.loadBundled))!;
        final eco = (await tester.runAsync(
          BdoWorkerEconomicsLoader.loadBundled,
        ))!;
        final lodging = (await tester.runAsync(LodgingDataLoader.loadBundled))!;
        final modes = {
          for (final e in app.modes.entries) e.key.key: e.value.recipes,
        };
        final full = RecipeWorkerCatalog.fromModes(modes, app.plannerRules);
        final c = RecipeWorkerController(
          catalogBuilder: () => full,
          loadMap: () async => data,
          loadEconomics: () async => eco,
          loadLodging: () async => lodging,
          workerSettings: () =>
              BdoNodeNetworkPreferences(contributionPointBudget: 550),
          initial: BdoRecipeWorkerPreferences(
            targets: grains
                ? ['Beer']
                : ['Beer', 'Harmony Draught - Edania', 'Organic Feed'],
            budget: 550,
            includesLodging: true,
          ),
          onSave: (_) {},
        );
        await tester.runAsync(c.load);
        expect(c.error, isNull);
        final plan = c.plan!;
        if (grains) {
          expect(plan.nodeCp, 41);
          expect(plan.lodgingCp, 11);
        } else {
          expect(plan.spent, 550);
          expect(plan.lodgingCp, 92);
          expect(plan.paths.length, 145);
        }
        final spec = WaterThemes.koiRain;
        final out = Platform.environment['BSL_RECIPE_WORKERS_CAPTURE_DIR'];
        final tiles = Platform.environment['BSL_TILE_SOURCE'];
        final phase = grains ? 'grains-after' : 'after';
        final cache = Directory.systemTemp.createTempSync(
          'bsl-recipe-sidebar-',
        );
        addTearDown(() => cache.deleteSync(recursive: true));
        final client = MockClient((request) async {
          if (tiles == null) return http.Response('', 404);
          final path = request.url.pathSegments;
          final file = File('$tiles/${path[path.length - 2]}_${path.last}');
          if (!file.existsSync()) return http.Response('', 404);
          return http.Response.bytes(
            file.readAsBytesSync(),
            200,
            headers: {'content-type': 'image/webp'},
          );
        });
        final scale = ValueNotifier<double>(1);
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('screen'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: spec.materialTheme(),
              builder: (context, child) => ValueListenableBuilder<double>(
                valueListenable: scale,
                builder: (context, value, _) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(value)),
                  child: child!,
                ),
              ),
              home: ThemeSpecScope(
                spec: spec,
                child: ResourceMapThemeAdapter(
                  spec: spec,
                  uiOpacity: .6,
                  child: RepaintBoundary(
                    key: const ValueKey('capture'),
                    child: AnimatedBuilder(
                      animation: c,
                      builder: (context, _) => BdoResourceMap(
                        dataset: data,
                        workerEconomics: eco,
                        lodgingDataset: lodging,
                        cacheDirectory: cache,
                        tileHttpClient: client,
                        showSourceNotice: false,
                        uiOpacity: .6,
                        workerOutputIconBuilder: (context, resource, size) =>
                            ModeItemIcon(
                              controller: app.active,
                              name: resource.name,
                              size: size,
                              catalogRepository: CatalogRepository(
                                harness.bundle.catalog,
                              ),
                              searchAcrossModes: true,
                            ),
                        recipePlanArtwork: ModeItemIcon(
                          controller: app.active,
                          name: 'Harmony Draught',
                          size: 30,
                          catalogRepository: CatalogRepository(
                            harness.bundle.catalog,
                          ),
                          searchAcrossModes: true,
                        ),
                        recipeWorkerPlan: c.visibleNetwork,
                        isolateRecipeRoutes: c.isolatesRoutes,
                        recipeWorkerPreviewNodeId: c.previewNodeId,
                        recipeWorkerTitle: c.pageTitle,
                        onRecipeWorkerBack: c.back,
                        recipeWorkerSidebar: (setup, node) => RecipeWorkerPanel(
                          controller: c,
                          hosted: true,
                          onNode: node,
                          planRail: true,
                          onSetup: setup,
                          artwork: (name, size) => ModeItemIcon(
                            controller: app.active,
                            name: name,
                            size: size,
                            catalogRepository: CatalogRepository(
                              harness.bundle.catalog,
                            ),
                            searchAcrossModes: true,
                          ),
                        ),
                        recipeWorkerBuilder: (_, setup, node) =>
                            RecipeWorkerPanel(
                              controller: c,
                              hosted: true,
                              onSetup: setup,
                              separateSidebar: setup == null,
                              onNode: node,
                              artwork: (name, size) => ModeItemIcon(
                                controller: app.active,
                                name: name,
                                size: size,
                                searchAcrossModes: true,
                                catalogRepository: CatalogRepository(
                                  harness.bundle.catalog,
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
        Future<void> settle() async {
          for (var i = 0; i < 135; i++) {
            await tester.pump(const Duration(milliseconds: 40));
            await tester.runAsync(
              () => Future.delayed(const Duration(milliseconds: 5)),
            );
            final mgr = tester
                .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
                .tileManager;
            if (i > 40 &&
                mgr.activeRequestCount == 0 &&
                mgr.queuedRequestCount == 0) {
              break;
            }
          }
          await tester.pump();
        }

        Future<void> save(String name) async {
          await settle();
          expect(tester.takeException(), isNull);
          if (out == null) return;
          Directory(out).createSync(recursive: true);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('screen')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '$out/$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
          debugPrint('Saved $name');
        }

        Future<void> tap(String key) async {
          final btn = find.byKey(ValueKey(key));
          await tester.ensureVisible(btn);
          await tester.pumpAndSettle();
          await tester.tap(btn);
          await tester.pumpAndSettle();
        }

        await settle();
        await tap('resource-map-home-worker-income');
        final camera = tester
            .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
            .cameraController;
        void lookAt(BdoWorldPoint p, double zoom) {
          camera.showPoint(
            p,
            viewport: tester.getSize(find.byType(BdoMapCanvas)),
            zoom: zoom,
          );
        }

        Future<void> close() async {
          await tester.pumpWidget(const SizedBox());
          c.dispose();
          scale.dispose();
          client.close();
          await tester.runAsync(harness.dispose);
        }

        lookAt(const BdoWorldPoint(-342000, 84000), 6.6);
        if (grains) {
          final grain = c.groupForRecipe('Beer')!.demands.single;
          await tap('recipe-focus-demand-${grain.id}');
          expect(c.focusLabel, 'Grain');
          expect(c.selected(grain.id), 15);
          final walk = c.investmentNodes;
          expect(walk, hasLength(30));
          final sites = walk.where((n) => n.isProductionNode);
          expect(sites, hasLength(15));
          expect(walk.map((n) => n.id).toSet().length, walk.length);
          expect(
            walk.fold<int>(0, (v, n) => v + n.contributionPoints),
            plan.nodeCp,
          );
          await tap('recipe-walk-start');
          await save('$phase-link');
          void checkPlot(String label) {
            final card = find.byKey(const ValueKey('recipe-walk-recenter'));
            for (final text in [
              label,
              c.walkNode!.siteName,
              '${c.walkNode!.contributionPoints} CP',
            ]) {
              expect(
                find.descendant(of: card, matching: find.text(text)),
                findsOneWidget,
              );
            }
            expect(
              find.descendant(of: card, matching: find.byType(ModeItemIcon)),
              findsOneWidget,
            );
          }

          Future<void> checkArrowPositions() async {
            final previous = find.byKey(const ValueKey('recipe-walk-previous'));
            final next = find.byKey(const ValueKey('recipe-walk-next'));
            final previousRect = tester.getRect(previous);
            final nextRect = tester.getRect(next);
            final from = c.walkPosition;
            for (final (button, offset) in [
              (nextRect, 1),
              (nextRect, 2),
              (previousRect, 1),
              (previousRect, 0),
            ]) {
              await tester.tapAt(
                button.center,
                kind: ui.PointerDeviceKind.mouse,
              );
              await tester.pumpAndSettle();
              expect(c.walkPosition, from + offset);
              expect(tester.getRect(next), nextRect);
              expect(tester.getRect(previous), previousRect);
            }
          }

          await checkArrowPositions();
          await tap('recipe-walk-next');
          final node = c.walkNode!;
          expect(node.outputs.any((o) => o.name == 'Potato'), isTrue);
          checkPlot('Potato');
          await save(phase);
          tester.view.physicalSize = const Size(1210, 800);
          scale.value = 1.4;
          await save('$phase-small');
          scale.value = 2;
          await save('$phase-large');
          await checkArrowPositions();
          final nextButton = find.byKey(const ValueKey('recipe-walk-next'));
          final nextRect = tester.getRect(nextButton);
          // Use physical clicks. The helper above calls ensureVisible, which
          // intentionally moves this scrollable to align a child at the top.
          final check = find.byKey(const ValueKey('recipe-walk-invested'));
          final checkRect = tester.getRect(check);
          await tester.tapAt(
            checkRect.center,
            kind: ui.PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(c.investedNodeIds, contains(node.id));
          expect(c.walkPosition, 3);
          expect(tester.getRect(nextButton), nextRect);
          expect(tester.getRect(check), checkRect);
          expect(find.text('29 left'), findsOneWidget);
          await tap('recipe-walk-previous');
          expect(c.walkPosition, 2);
          await tap('recipe-walk-previous');
          expect(c.walkPosition, 1);
          await tap('recipe-walk-next');
          expect(c.walkPosition, 3);
          await tap('recipe-walk-previous');
          expect(c.walkNode!.id, node.id);
          scale.value = 1;
          tester.view.physicalSize = const Size(1540, 940);
          await tester.pumpAndSettle();
          await tap('recipe-walk-previous');
          await tap('recipe-walk-invested');
          await tap('recipe-walk-close');
          expect(find.text('28 left'), findsOneWidget);
          await save('grains-progress');
          await tap('recipe-walk-start');
          expect(c.walkPosition, 3);
          await save('grains-resume');
          await tap('recipe-walk-previous');
          await tap('recipe-walk-previous');
          await tap('recipe-walk-invested');
          await tap('recipe-walk-next');
          await tap('recipe-walk-previous');
          const plots = {
            '171': 'Corn · West',
            '172': 'Corn · East',
            '1671': 'Barley',
            '1672': 'Corn',
          };
          for (final entry in plots.entries) {
            final id = entry.key;
            final index = walk.indexWhere((node) => node.id == id);
            while (c.walkPosition < index) {
              c.stepWalk(1);
            }
            await tap('recipe-walk-next');
            expect(c.walkNode!.id, id);
            checkPlot(entry.value);
            await save('$phase-$id');
          }
          await tap('recipe-walk-close');
          await tap('recipe-workers-nodes');
          await save('$phase-checklist');
          expect(find.text('Corn · West'), findsOneWidget);
          expect(find.text('Corn · East'), findsOneWidget);
          await tap('resource-map-task-back');
          await tap('worker-source-count-${grain.id}/null');
          await tap('recipe-worker-source-list');
          for (final entry in plots.entries) {
            expect(
              find.descendant(
                of: find.byKey(ValueKey('recipe-worker-focus-${entry.key}')),
                matching: find.text(entry.value),
              ),
              findsOneWidget,
            );
          }
          await save('$phase-sources');
          expect(c.plan, same(plan));
          await close();
          return;
        }
        await save(phase);
        final desk = find.byKey(const ValueKey('resource-map-field-desk'));
        for (final item in [
          'recipe-walk-start',
          'recipe-workers-picker',
          'recipe-workers-nodes',
          'recipe-workers-lodging',
          'recipe-shelf-Beer',
          'recipe-shelf-Harmony Draught - Edania',
          'recipe-shelf-Organic Feed',
        ]) {
          final target = find.byKey(ValueKey(item));
          expect(target, findsOneWidget);
          expect(find.descendant(of: desk, matching: target), findsOneWidget);
          expect(target.hitTestable(), findsOneWidget, reason: item);
        }
        expect(c.walkNode, isNull);
        await tap('recipe-workers-summary');
        expect(find.byKey(const ValueKey('recipe-shelf-Beer')), findsNothing);
        await tap('recipe-workers-summary');
        await tap('recipe-focus-shelf-recipe:Beer');
        expect(c.focusLabel, 'Beer');
        expect(find.byKey(const ValueKey('recipe-walk-start')), findsOneWidget);
        await tap('recipe-focus-clear');
        expect(c.focusLabel, isNull);
        await tap('recipe-walk-start');
        expect(c.walkPosition, 1);
        await save('guide');
        final id = c.walkNode!.id;
        await tap('recipe-walk-invested');
        expect(c.investedNodeIds, contains(id));
        expect(c.walkPosition, 2);
        await tap('recipe-walk-undo');
        expect(c.walkNode!.id, id);
        expect(c.investedNodeIds, isNot(contains(id)));
        await tap('recipe-walk-next');
        expect(c.walkPosition, 2);
        await tap('recipe-walk-previous');
        expect(c.walkPosition, 1);
        await tap('recipe-walk-recenter');
        await tap('recipe-walk-close');
        await tap('recipe-workers-picker');
        await tester.enterText(
          find.byKey(const ValueKey('recipe-workers-recipe-search')),
          'pickled',
        );
        await save('chooser');
        await tap('recipe-workers-picker');
        expect(find.text('458 CP'), findsOneWidget);
        expect(find.text('92 CP'), findsOneWidget);
        expect(find.text('0 CP left'), findsOneWidget);
        await tap('recipe-workers-lodging');
        await save('lodging');
        await tap('recipe-workers-lodging-close');
        await tap('recipe-workers-nodes');
        expect(c.page, RecipeWorkerPage.nodes);
        c.back();
        await tester.pumpAndSettle();
        final beer = c.groupForRecipe('Beer')!;
        final grain = beer.demands.single;
        final potato = c
            .materialChoices(grain)
            .firstWhere((e) => e.resource.name == 'Potato');
        final toggle = 'recipe-material-group-${grain.id}';
        final key = 'recipe-focus-demand-${grain.id}/${potato.resource.id}';
        expect(find.byKey(ValueKey(key)), findsNothing);
        expect(find.text('Potato'), findsOneWidget);
        final ash = c
            .groupForRecipe('Harmony Draught - Edania')!
            .demands
            .firstWhere((d) => d.name == 'Ash Sap');
        for (final demand in [grain, ash]) {
          final field = find.byKey(
            ValueKey('recipe-workers-count-${demand.id}'),
          );
          final label = tester.widget<Text>(field).textSpan!.toPlainText();
          expect(label, '${c.selected(demand.id)} / ${c.available(demand.id)}');
        }
        await tester.tap(find.byKey(ValueKey(toggle)));
        await tester.pumpAndSettle();
        await save('$phase-toggle');
        if (find.byKey(ValueKey(key)).evaluate().isEmpty) await tap(toggle);
        await tap(key);
        expect(c.focusLabel, 'Potato');
        await tap('recipe-workers-nodes');
        expect(c.page, RecipeWorkerPage.nodes);
        expect(
          find.byKey(const ValueKey('recipe-focus-clear')).hitTestable(),
          findsOneWidget,
        );
        await tap('resource-map-task-back');
        expect(c.page, RecipeWorkerPage.recipe);
        await tap('recipe-walk-start');
        if (c.walkCount > 1) await tap('recipe-walk-next');
        await tap('recipe-walk-close');
        await tap('recipe-focus-clear');
        expect(c.plan, same(plan));
        tester.view.physicalSize = const Size(1210, 800);
        scale.value = 1.4;
        await save('$phase-small');
        await tap('recipe-workers-lodging');
        await tap('recipe-workers-lodging-close');
        await tester.ensureVisible(
          find.byKey(const ValueKey('recipe-walk-start')),
        );
        await tester.pumpAndSettle();
        scale.value = 2;
        await save('large');
        await tap('recipe-walk-start');
        await save('guide-large');
        await tap('recipe-walk-close');
        scale.value = 1.4;
        await tester.pumpAndSettle();
        await tap(toggle);
        expect(find.byKey(ValueKey(key)), findsNothing);
        final sourceKey = 'worker-source-count-${grain.id}/null';
        await tap(sourceKey);
        expect(
          find.byKey(ValueKey('recipe-worker-sources-${grain.id}/null')),
          findsOneWidget,
        );
        await tap(sourceKey);
        expect(
          find.byKey(ValueKey('recipe-worker-sources-${grain.id}/null')),
          findsNothing,
        );
        expect(c.plan, same(plan));
        await tap('recipe-workers-nodes');
        await tap('resource-map-home-find-material');
        expect(find.byKey(const ValueKey('recipe-walk-start')), findsNothing);
        await tap('resource-map-home-worker-income');
        expect(c.page, RecipeWorkerPage.recipe);
        expect(find.byKey(const ValueKey('recipe-walk-start')), findsOneWidget);
        await close();
      },
    );
  }
}
