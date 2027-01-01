import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_adjustment.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_controller.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_panel.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_preview.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart'
    show studioTrial;
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_worker_fixture.dart';

void main() {
  test('Toscani corn shares Bartali roads, including on removal', () {
    String input(String name) =>
        File('packages/bdo_map_core/assets/data/$name.json').readAsStringSync();
    final data = BdoResourceMapDataset.fromJson(
      jsonDecode(input('resource_map')),
    );
    final grain = BdoWorkerRecipeDemand(
      id: 'grain',
      name: 'Grain',
      quantity: 5,
      resourceUnits: {for (int i = 7001; i <= 7005; i++) 'item:$i': 1},
    );
    final allocator = BdoRecipeWorkerAllocator(
      data: data,
      roots: {'1'},
      demands: [grain],
      economics: BdoWorkerEconomicsDataset.fromJsonString(
        input('worker_economics'),
      ),
      lodging: LodgingDataset.fromJsonString(input('lodging_houses')),
    );
    final potato = allocator.restore(9, {'131'});
    final first = allocator.cheapestAdditions(potato)[('grain', 'item:7005')]!;
    final second = allocator.cheapestAdditions(first)[('grain', 'item:7005')]!;
    final remove = allocator.remove(second, 'grain', resourceId: 'item:7005')!;
    RecipeWorkerAdjustment preview(
      BdoRecipeWorkerPlan start,
      BdoRecipeWorkerPlan next,
      bool add,
    ) => RecipeWorkerAdjustment.compare(
      owner: Object(),
      data: data,
      before: start,
      after: next,
      add: add,
      demand: grain,
    )!;
    final a = preview(potato, first, true);
    expect(
      (a.material, a.place, a.nodeDelta, a.lodgingDelta, a.remaining),
      ('Corn', 'Toscani Farm', 3, 1, 3),
    );
    expect(a.edges.map((e) => (e.$1.id, e.$2.id)), [
      ('21', '45'),
      ('45', a.site.id),
    ]);
    final b = preview(first, second, true);
    expect((b.nodeDelta, b.lodgingDelta, b.remaining), (1, 1, 1));
    expect(b.edges.single.$1.id, '45');
    final undo = preview(second, remove, false);
    expect((undo.nodeDelta, undo.lodgingDelta, undo.remaining), (-1, -1, 3));
    expect(undo.edges.single.$1.id, undo.site.id);
    expect(undo.edges.single.$2.id, '45');
    expect(potato.paths.keys, ['131']);
  });

  if (!studioTrial) return;
  for (final reduce in [false, true]) {
    testWidgets(
      'Hover, keyboard and cancel leave the plan alone, reduced motion $reduce',
      (tester) async {
        const viewport = Size(1120, 790);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final saves = <BdoRecipeWorkerPreferences>[];
        final c = RecipeWorkerController(
          catalogBuilder: workerCatalog,
          loadMap: () async => workerMap(),
          loadEconomics: () async => workerEconomics(),
          initial: BdoRecipeWorkerPreferences(
            target: 'Target',
            budget: 10,
            hasSelection: true,
            nodeIds: {'A0'},
          ),
          onSave: saves.add,
        );
        addTearDown(c.dispose);
        await tester.runAsync(c.load);
        expect(c.error, isNull);
        final initial = c.plan!;
        final startSaves = saves.length;
        final camera = BdoMapCameraController(
          tileSource: BdoTileSource.workermanCommunity,
          initialCamera: const BdoMapCamera(
            center: BdoMapPoint(-38000, 0),
            zoom: 7,
          ),
        );
        addTearDown(camera.dispose);
        final spec = WaterThemes.koiRain;
        Widget art(String _, double size) => SizedBox.square(dimension: size);
        const safe = Rect.fromLTRB(732, 12, 1050, 770);
        await tester.pumpWidget(
          MaterialApp(
            theme: spec.materialTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                disableAnimations: reduce,
                textScaler: TextScaler.linear(reduce ? 1.5 : 1),
              ),
              child: Scaffold(
                body: ResourceMapThemeAdapter(
                  spec: spec,
                  uiOpacity: .6,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RecipeWorkerPreview(
                            controller: c,
                            camera: camera,
                            viewport: viewport,
                            safe: safe,
                            artwork: art,
                          ),
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 280,
                            child: SingleChildScrollView(
                              child: RecipeWorkerPanel(
                                hosted: true,
                                planRail: true,
                                controller: c,
                                onNode: (_) {},
                                artwork: art,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 436,
                            child: RecipeWorkerPanel(
                              hosted: true,
                              separateSidebar: true,
                              controller: c,
                              onNode: (_) {},
                              artwork: art,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final demand = c.demands.firstWhere(
          (d) => d.resourceUnits.containsKey('A'),
        );
        final plus = find.byKey(ValueKey('recipe-workers-plus-${demand.id}'));
        final minus = find.byKey(ValueKey('recipe-workers-minus-${demand.id}'));
        final preview = find.byKey(const ValueKey('worker-adjustment-preview'));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(plus));
        await tester.pump();
        expect(preview, findsOneWidget);
        expect(
          tester.getRect(preview).intersect(safe),
          tester.getRect(preview),
        );
        expect(c.adjustment.value?.total, 1);
        expect(c.adjustment.value?.remaining, 6);
        expect(find.text('7 → 6 CP left'), findsOneWidget);
        final roads = find.byKey(const ValueKey('worker-preview-roads'));
        final painter = tester.widget<CustomPaint>(roads).painter!;
        var paints = 0;
        void tick() => paints++;
        painter.addListener(tick);
        await tester.pump(const Duration(milliseconds: 120));
        expect(paints, reduce ? 0 : greaterThan(0));
        await tester.pump(const Duration(milliseconds: 500));
        paints = 0;
        await tester.pump(const Duration(milliseconds: 120));
        expect(paints, 0);
        painter.removeListener(tick);
        await mouse.moveTo(tester.getCenter(minus));
        await tester.pump();
        expect(c.adjustment.value?.total, -3);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(c.adjustment.value, isNull);
        expect(preview, findsNothing);
        await mouse.moveTo(tester.getCenter(plus));
        await tester.pump();
        expect(preview, findsOneWidget);
        camera.panBy(const Offset(12, 0), viewport);
        await tester.pump();
        expect(c.adjustment.value, isNull);
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();

        // Traverse the real IconButton focus stops, never a proxy button.
        for (int i = 0; i < 42 && c.adjustment.value == null; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
        }
        expect(c.adjustment.value, isNotNull);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(c.adjustment.value, isNull);
        expect(c.plan, same(initial));
        expect(saves, hasLength(startSaves));
        await mouse.moveTo(tester.getCenter(plus));
        await tester.pump();
        final forecast = c.adjustment.value!;
        await tester.runAsync(() async {
          tester.widget<IconButton>(plus).onPressed!();
          for (int i = 0; i < 100 && c.busy; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        });
        await tester.pumpAndSettle();
        expect(c.busy, isFalse);
        expect(c.adjustment.value, isNull);
        expect(c.plan?.remaining, forecast.remaining);
        expect(c.plan?.paths.containsKey(forecast.site.id), isTrue);
        expect(saves, hasLength(startSaves + 1));
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
