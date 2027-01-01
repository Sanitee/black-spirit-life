import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/window/app_title_bar.dart';
import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

enum _TeacherOrigin { guide, pinned, search, mapSearch }

void main() {
  final out = Platform.environment['BSL_GALLERY'];
  if (Platform.isWindows) {
    setUpAll(() async {
      await loadNativePreviewFonts();
      await (FontLoader('BSLProcessing')..addFont(
            File(
              'assets/fonts/processing.otf',
            ).readAsBytes().then(ByteData.sublistView),
          ))
          .load();
    });
  }
  testWidgets(
    'Gukbap recipes open all worker fields and their exact recipe teachers on the map',
    (tester) async {
      configureApplicationTestSurface(tester, const Size(1500, 940));
      final harness = await _createHarness(tester);
      final root = Platform.environment['BSL_MAP_TILES'];
      if (root != null) {
        final cache = Directory(
          '${harness.temporaryDirectory.path}/map-cache/workerman-community-120138d',
        )..createSync(recursive: true);
        for (final f in Directory(root).listSync().whereType<File>()) {
          final leaf = f.uri.pathSegments.last;
          // Seed the cached parent tiles for each region in the screenshots.
          if (RegExp(
            r'^(3_|6_-2[0-9]_-2[1-7]\.|6_[1-3]_(?:[4-6]|9|10)\.)',
          ).hasMatch(leaf)) {
            f.copySync('${cache.path}/$leaf');
          }
        }
      }
      final tileClient = MockClient((req) async {
        final root = Platform.environment['BSL_MAP_TILES'];
        final seg = req.url.pathSegments;
        final name = '${seg[seg.length - 2]}_${seg.last}';
        final file = File('$root/$name');
        if (root != null && file.existsSync()) {
          return http.Response.bytes(
            file.readAsBytesSync(),
            200,
            headers: {'content-type': 'image/webp'},
          );
        }
        return http.Response('', 404);
      });
      addTearDown(tileClient.close);

      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('screen'),
          child: BdoCraftPlannerApp(
            enableOpportunityAutoCheck: false,
            applicationFuture: Future.value(harness.bundle),
            marketGateway: const EmptyMarketGateway(),
            resourceMapConfiguration: _testMapConfiguration(
              harness,
              tileClient,
            ),
          ),
        ),
      );
      await _pumpWorkspace(tester);

      final actions = tester
          .widget<PlannerView>(find.byType(PlannerView))
          .externalActions;
      await tester.tap(find.byKey(PlannerActionKeys.p03));
      await _pumpWorkspace(tester);
      expect(find.byKey(RecipeBookKeys.modal), findsOneWidget);

      final search = find.descendant(
        of: find.byKey(RecipeBookKeys.r03Search),
        matching: find.byType(TextField),
      );
      Future<void> save(String name) async {
        if (out == null ||
            (Platform.environment['BSL_GUIDE_ONLY'] == '1' &&
                !name.startsWith('guide'))) {
          return;
        }
        final mapShot =
            name.startsWith('map-') ||
            name.startsWith('site-') ||
            name.endsWith('-map');
        for (var i = 0; i < (mapShot ? 120 : 30); i++) {
          await tester.pump(const Duration(milliseconds: 45));
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 7)),
          );
        }
        expect(tester.takeException(), isNull);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('screen')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$out/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      final finder = find.byKey(const ValueKey('lantern-search'));
      final finderInput = find.descendant(
        of: find.byKey(const ValueKey('lantern-input')),
        matching: find.byType(TextField),
      );
      Future<void> openCookbook() async {
        await tester.tap(find.byKey(const ValueKey('lantern-open')));
        await _pumpWorkspace(tester);
        await tester.enterText(finderInput, 'cookbook');
        await _pumpWorkspace(tester);
      }

      // Exercise an actual mouse click inside the reference. The old check
      // only found the pin, even if a popup was still covering the map.
      Future<void> visitTeacher(String meal, _TeacherOrigin origin) async {
        final pinned = origin == _TeacherOrigin.pinned;
        final cellKey = switch (origin) {
          _TeacherOrigin.guide => ValueKey('gukbap-guide:$meal'),
          _TeacherOrigin.pinned => RecipeBookKeys.itemInfoAnchor(
            meal,
            'card:$meal',
          ),
          _ => ValueKey('lantern-hit-$meal'),
        };
        final cell = find.byKey(cellKey);
        final teacher = GukbapLab.teachers[GukbapLab.find(meal)!.baseName]!;
        final card = find.byKey(
          pinned
              ? RecipeBookKeys.pinnedItemInfo(meal, 'card:$meal')
              : RecipeBookKeys.itemInfo(meal),
        );
        final link = find.descendant(
          of: card,
          matching: find.byKey(ValueKey('gukbap-knowledge-$meal')),
        );
        final pointer = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        await pointer.addPointer(location: Offset.zero);
        if (pinned) {
          await tester.ensureVisible(cell);
          await _pumpWorkspace(tester);
          await tester.tap(cell);
        } else {
          await pointer.moveTo(
            tester.getCenter(
              find.descendant(
                of: cell,
                matching: find.byType(RecipeBookItemInfoHover),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 600));
        }
        await _pumpWorkspace(tester);
        expect(link.hitTestable(), findsOneWidget);
        if (origin == _TeacherOrigin.guide) await save('guide-teacher');
        if (pinned) await save('guide-teacher-pinned');
        final point = tester.getCenter(link);
        await pointer.moveTo(point);
        await tester.pump();
        await pointer.down(point);
        await pointer.up();
        await _pumpUntilMapIsReady(tester);
        await _pumpWorkspace(tester);
        expect(_isSelected(tester, _workspaceTab('Resource Map')), isTrue);
        expect(cell, findsNothing);
        expect(card, findsNothing);
        expect(finder, findsNothing);
        expect(find.byKey(RecipeBookKeys.modal), findsNothing);
        // Offstage hides the original widgets from ordinary finders even if
        // the root overlay still paints them and intercepts the map's clicks.
        for (final key in [cellKey, ValueKey('gukbap-knowledge-$meal')]) {
          expect(
            find.byKey(key, skipOffstage: false).hitTestable(),
            findsNothing,
          );
        }
        expect(
          find.byKey(ValueKey('resource-map-vendor-details-${teacher.id}')),
          findsOneWidget,
        );
        final marker = find.byKey(
          ValueKey('resource-map-vendor-marker-${teacher.id}'),
        );
        // The first jump can start far enough away for the teacher to be
        // outside the map viewport until the camera has arrived.
        for (
          var i = 0;
          i < 16 && marker.hitTestable().evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(marker, findsOneWidget);
        expect(marker.hitTestable(), findsOneWidget);
        expect(find.text('Recipe knowledge'), findsOneWidget);
        if (origin == _TeacherOrigin.guide) await save('guide-teacher-map');
        await pointer.removePointer();
        if (origin == _TeacherOrigin.mapSearch) return;

        final back = origin == _TeacherOrigin.search
            ? _workspaceTab('Craft Planner')
            : find.byKey(AppTitleTabStrip.returnButtonKey);
        await tester.tap(back);
        await _pumpWorkspace(tester);
        expect(_isSelected(tester, _workspaceTab('Craft Planner')), isTrue);
        expect(cell, findsOneWidget);
        expect(link.hitTestable(), findsOneWidget);
        if (origin == _TeacherOrigin.guide) await save('guide-teacher-return');
        if (pinned) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          final close = find.byWidgetPredicate(
            (w) =>
                w is AppButton && w.semanticLabel == 'Close $meal information',
          );
          await tester.tap(close);
        }
        await _pumpWorkspace(tester);
        expect(card, findsNothing);
        expect(cell.hitTestable(), findsOneWidget);
      }

      final guide = find.byKey(const ValueKey('gukbap-guide-open'));
      expect(guide, GukbapLab.enabled ? findsOneWidget : findsNothing);
      if (GukbapLab.enabled) {
        final controller = tester
            .widget<RecipeBookModal>(find.byType(RecipeBookModal))
            .controller;
        // The level guide stays available even with an unrelated filter.
        await tester.enterText(search, 'Beer');
        await _pumpWorkspace(tester);
        await save('guide-entry');
        await tester.tap(guide);
        await _pumpWorkspace(tester);
        await save('guide');
        await visitTeacher('Byeot County Gukbap', _TeacherOrigin.guide);
        expect(tester.widget<TextField>(search).controller?.text, 'Beer');

        const bowl = 'Special: Bukpo Gukbap';
        final cell = find.byKey(const ValueKey('gukbap-guide:$bowl'));
        final art = find.descendant(
          of: cell,
          matching: find.byType(RecipeBookItemInfoHover),
        );
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await mouse.addPointer(location: Offset.zero);
        final point = tester.getCenter(art);
        final cooking = harness.bundle.controller.modes[CraftMode.cooking]!;
        final before = cooking.state.value.target;
        await mouse.moveTo(point);
        await tester.pump(const Duration(milliseconds: 600));
        await _pumpWorkspace(tester);
        final info = find.byKey(RecipeBookKeys.itemInfo(bowl));
        expect(info, findsOneWidget);
        await save('guide-hover');
        await mouse.down(point);
        await mouse.up();
        await _pumpWorkspace(tester);
        expect(info, findsNothing);
        final setTarget = find.descendant(
          of: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
          matching: find.text('Set planner target'),
        );
        expect(setTarget, findsOneWidget);
        await save('guide-menu');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await mouse.moveTo(Offset.zero);
        await _pumpWorkspace(tester);
        expect(cell, findsOneWidget);
        expect(setTarget, findsNothing);
        expect(cooking.state.value.target, before);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await _pumpWorkspace(tester);
        expect(guide, findsOneWidget);
        expect(find.text('Fitness EXP'), findsNothing);
        for (final meal in GukbapLab.meals) {
          final small = meal == GukbapLab.meals.last;
          if (small) {
            tester.view.physicalSize = const Size(1100, 760);
            tester.platformDispatcher.textScaleFactorTestValue = 1.3;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await _pumpWorkspace(tester);
          }
          await tester.tap(guide);
          await _pumpWorkspace(tester);
          final cell = find.byKey(ValueKey('gukbap-guide:${meal.name}'));
          await tester.ensureVisible(cell);
          await _pumpWorkspace(tester);
          if (small) await save('guide-small');
          await tester.tap(cell);
          await _pumpWorkspace(tester);
          expect(controller.previewName, meal.name);
          expect(find.byKey(RecipeBookKeys.previewPanel), findsOneWidget);
          expect(tester.widget<TextField>(search).controller?.text, 'Beer');
          if (meal.name == 'Special: Bukpo Gukbap') await save('guide-recipe');
          controller.closePreview();
          await _pumpWorkspace(tester);
          if (small) {
            tester.platformDispatcher.clearTextScaleFactorTestValue();
            tester.view.physicalSize = const Size(1500, 940);
            await _pumpWorkspace(tester);
          }
        }
        await tester.tap(guide);
        await _pumpWorkspace(tester);
        await mouse.down(tester.getCenter(cell));
        await mouse.up();
        await _pumpWorkspace(tester);
        await tester.tap(setTarget);
        await mouse.removePointer();
        await _pumpWorkspace(tester);
        expect(find.byKey(RecipeBookKeys.modal), findsNothing);
        expect(cooking.state.value.target, bowl);
        expect(
          cooking.plan.value.steps.map((step) => step.name),
          contains('Bukpo Gukbap'),
        );

        // Keep the selected result distinct from the hovered recipe.
        await openCookbook();
        await tester.tap(
          find.byKey(const ValueKey('lantern-hit-Yukjo Gukbap')),
        );
        await _pumpWorkspace(tester);
        await visitTeacher('Special: Dalbeol Gukbap', _TeacherOrigin.search);
        expect(
          tester.widget<TextField>(finderInput).controller?.text,
          'cookbook',
        );
        expect(
          find.byKey(const ValueKey('lantern-product-Special: Yukjo Gukbap')),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: finder,
            matching: find.byIcon(Icons.close_rounded),
          ),
        );
        await _pumpWorkspace(tester);
        expect(finder, findsNothing);
        expect(cooking.state.value.target, bowl);

        await tester.tap(find.byKey(PlannerActionKeys.p03));
        await _pumpWorkspace(tester);
      }
      await tester.enterText(search, 'gukbap');
      await _pumpWorkspace(tester);
      await save(GukbapLab.enabled ? 'book' : 'book-before');
      if (!GukbapLab.enabled) {
        await _disposeWidgetHarness(tester, harness);
        return;
      }
      await tester.enterText(search, 'Moodle Gukbap');
      await _pumpWorkspace(tester);
      await visitTeacher('Moodle Gukbap', _TeacherOrigin.pinned);
      expect(
        tester.widget<TextField>(search).controller?.text,
        'Moodle Gukbap',
      );
      const rice = {
        '1826': ('Rice', "Nopsae's Byeot County"),
        '1880': ('Rice', 'Godu Village · North'),
        '1879': ('Rice', 'Godu Village · South'),
      };
      const greens = {
        ...rice,
        '1827': ('Napa Cabbage', "Nopsae's Byeot County"),
        '1881': ('Napa Cabbage', 'Godu Village'),
      };
      const vegetables = {
        ...greens,
        '1828': ('Radish', "Nopsae's Byeot County"),
        '1882': ('Radish', 'Godu Village'),
      };
      const wild = {
        ...rice,
        '1816': ('Bracken', 'Honglim Base'),
        '1814': ('Bracken', 'Bomnae County'),
        '1803': ('Bracken', 'Solgaji Forest'),
        '1677': ('Bracken', 'Tshira Ruins'),
        '1776': ('Bracken', 'Tori Woods'),
      };
      Future<void> workerTest(
        String name,
        Map<String, (String, String)> sources,
        String id, {
        bool small = false,
        String? capture,
      }) async {
        if (small) {
          tester.view.physicalSize = const Size(1100, 760);
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await _pumpWorkspace(tester);
        }
        await tester.enterText(search, name);
        await _pumpWorkspace(tester);
        final details = find.byKey(RecipeBookKeys.r13Details(name)).first;
        await tester.ensureVisible(details);
        await _pumpWorkspace(tester);
        await tester.tap(details);
        await _pumpWorkspace(tester);
        final btn = find.byKey(ValueKey('worker-setup:$name'));
        await tester.ensureVisible(btn);
        if (name == 'Special: Bukpo Gukbap') await save('special-with-workers');
        await tester.tap(btn);
        await _pumpWorkspace(tester);
        final jump = find.byKey(ValueKey('worker-map:$id'));
        for (var i = 0; i < 80 && jump.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(find.textContaining('Hire '), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is AppButton &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('worker-map:'),
          ),
          findsNWidgets(sources.length),
        );
        for (final entry in sources.entries) {
          final (crop, place) = entry.value;
          final link = find.byKey(ValueKey('worker-map:${entry.key}'));
          expect(
            tester.widget<AppButton>(link).semanticLabel,
            'Show $crop at $place on the map',
          );
          expect(
            find.descendant(of: link, matching: find.text(place)),
            findsOneWidget,
          );
        }
        if (capture != null) await save(capture);
        await tester.ensureVisible(jump);
        await _pumpWorkspace(tester);
        await tester.tap(jump);
        await _pumpUntilMapIsReady(tester);
        await _pumpWorkspace(tester);
        final canvas = tester.widget<BdoMapCanvas>(
          find.byType(BdoMapCanvas).last,
        );
        expect(canvas.selectedNodeId, id);
        final node = canvas.workerNodesById[id]!;
        final (output, place) = sources[id]!;
        expect(node.outputs.first.name, output);
        expect(
          canvas.workerNodes.singleWhere((n) => n.id == node.parentId).name,
          place.split(' · ').first,
        );
        expect(canvas.showConnections, isTrue);
        if (!small || id == '1776') await save('site-$id');
        await tester.tap(_workspaceTab('Craft Planner'));
        await _pumpWorkspace(tester);
        expect(find.byKey(RecipeBookKeys.previewPanel), findsOneWidget);
        expect(tester.widget<TextField>(search).controller?.text, name);
        tester
            .widget<RecipeBookModal>(find.byType(RecipeBookModal))
            .controller
            .closePreview();
        await _pumpWorkspace(tester);
        if (small) {
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.physicalSize = const Size(1500, 940);
          await _pumpWorkspace(tester);
        }
      }

      // Test every site, each meal and its Special. Each jump should retain
      // the recipe and point to the exact field, including Godu's second one.
      await workerTest(
        'Special: Bukpo Gukbap',
        vegetables,
        '1828',
        capture: 'bukpo',
      );
      await workerTest('Yukjo Gukbap', greens, '1881', capture: 'yukjo');
      await workerTest('Dalbeol Gukbap', wild, '1816', capture: 'dalbeol');
      await workerTest('Moodle Gukbap', rice, '1879', capture: 'moodle-nodes');
      await workerTest('Special: Moodle Gukbap', rice, '1880');
      await workerTest('Special: Yukjo Gukbap', greens, '1826');
      await workerTest('Byeot County Gukbap', vegetables, '1827');
      await workerTest('Special: Byeot County Gukbap', vegetables, '1882');
      await workerTest('Special: Dalbeol Gukbap', wild, '1814');
      await workerTest('Dalbeol Gukbap', wild, '1803');
      await workerTest('Dalbeol Gukbap', wild, '1677');
      await workerTest(
        'Dalbeol Gukbap',
        wild,
        '1776',
        small: true,
        capture: 'dalbeol-small',
      );
      await workerTest('Unjongga Gukbap', vegetables, '1826');
      await workerTest('Special: Unjongga Gukbap', vegetables, '1828');
      await workerTest(
        'Bukpo Gukbap',
        vegetables,
        '1827',
        small: true,
        capture: 'bukpo-small',
      );
      final sources = GukbapLab.teachers.entries;
      // Revisit the first teacher after the other five to catch stale pin state.
      for (final entry in [...sources, sources.first]) {
        final meal = entry.key;
        final teacher = entry.value;
        await tester.enterText(search, meal);
        await _pumpWorkspace(tester);
        final details = find.byKey(RecipeBookKeys.r13Details(meal));
        await tester.ensureVisible(details.first);
        await _pumpWorkspace(tester);
        await tester.tap(details.first);
        await _pumpWorkspace(tester);
        final preview = find.byKey(RecipeBookKeys.previewPanel);
        expect(preview, findsOneWidget);
        final link = find.descendant(
          of: preview,
          matching: find.byKey(ValueKey('gukbap-knowledge-$meal')),
        );
        await tester.ensureVisible(link.first);
        await _pumpWorkspace(tester);
        if (teacher.name == 'Wolim') await save('moodle');
        await tester.tap(link.first);
        await _pumpUntilMapIsReady(tester);
        await _pumpWorkspace(tester);
        await save('map-${teacher.name}');
        expect(
          find.byKey(ValueKey('resource-map-vendor-details-${teacher.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey('resource-map-vendor-marker-${teacher.id}')),
          findsOneWidget,
        );
        expect(find.text('Recipe knowledge'), findsOneWidget);
        expect(find.text('Sells'), findsNothing);
        expect(find.text(teacher.name), findsWidgets);
        expect(_isSelected(tester, _workspaceTab('Resource Map')), isTrue);
        await tester.tap(_workspaceTab('Craft Planner'));
        await _pumpWorkspace(tester);
        expect(preview, findsOneWidget);
        expect(tester.widget<TextField>(search).controller?.text, meal);
        tester
            .widget<RecipeBookModal>(find.byType(RecipeBookModal))
            .controller
            .closePreview();
        await _pumpWorkspace(tester);
        expect(preview, findsNothing);
        await _pumpWorkspace(tester);
      }
      await tester.enterText(search, 'Special: Bukpo Gukbap');
      await _pumpWorkspace(tester);
      await tester.tap(
        find.byKey(RecipeBookKeys.r13Details('Special: Bukpo Gukbap')).first,
      );
      await _pumpWorkspace(tester);
      await save('special');
      expect(find.textContaining('unconfirmed on Global Lab'), findsNothing);
      expect(
        find.byKey(const ValueKey('gukbap-knowledge-Special: Bukpo Gukbap')),
        findsWidgets,
      );
      for (final item in [GukbapLab.broth, GukbapLab.sauce, 'Buckwheat']) {
        actions.openMapLookup!(
          PlannerMapLookupRequest(
            materialName: item,
            source: PlannerMapLookupSource.npcVendors,
          ),
        );
        await _pumpUntilMapIsReady(tester);
        await _pumpWorkspace(tester);
        await save('map-$item');
        expect(find.text('Recipe knowledge'), findsNothing);
        expect(
          find.byKey(
            const ValueKey('resource-map-vendor-marker-npc:47207:1:location:0'),
          ),
          findsOneWidget,
        );
      }

      // Search opened on the destination itself must get out of the way.
      await openCookbook();
      await visitTeacher('Special: Dalbeol Gukbap', _TeacherOrigin.mapSearch);
      await _disposeWidgetHarness(tester, harness);
    },
  );
}

Finder _workspaceTab(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.properties.button == true &&
      widget.properties.label == label,
  description: '$label top-level workspace tab',
);

bool? _isSelected(WidgetTester tester, Finder tab) =>
    tester.widget<Semantics>(tab).properties.selected;

ResourceMapWorkspaceConfiguration _testMapConfiguration(
  ApplicationTestHarness harness,
  http.Client tileClient,
) {
  return ResourceMapWorkspaceConfiguration(
    cacheDirectory: Directory(
      '${harness.temporaryDirectory.path}${Platform.pathSeparator}map-cache',
    ),
    tileHttpClient: tileClient,
    showSourceNotice: false,
  );
}

Future<ApplicationTestHarness> _createHarness(WidgetTester tester) async {
  var harness = (await tester.runAsync(
    () => ApplicationTestHarness.create(
      backgroundId: WaterThemes.koiRain.id,
      activeMode: CraftMode.cooking,
    ),
  ))!;
  await tester.runAsync(harness.disposeControllerOnly);
  await tester.runAsync(BdoResourceMapLoader.loadBundled);
  await tester.runAsync(BdoWorkerEconomicsLoader.loadBundled);
  await tester.runAsync(LodgingDataLoader.loadBundled);
  harness = harness.rebindControllerInCurrentZone();
  return harness;
}

Future<void> _pumpWorkspace(WidgetTester tester) async {
  for (var index = 0; index < 4; index++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _pumpUntilMapIsReady(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  for (var attempt = 0; attempt < 20; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (find.byType(BdoResourceMap).evaluate().isNotEmpty) {
      await tester.pump();
      return;
    }
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  expect(
    find.byType(BdoResourceMap),
    findsOneWidget,
    reason: 'the bundled resource-map dataset should load without networking',
  );
}

Future<void> _disposeWidgetHarness(
  WidgetTester tester,
  ApplicationTestHarness harness,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  var disposed = false;
  final disposeFuture = harness.bundle.controller.dispose().whenComplete(
    () => disposed = true,
  );
  for (var attempt = 0; attempt < 20 && !disposed; attempt++) {
    await tester.pump();
  }
  expect(disposed, isTrue, reason: 'controller disposal must drain in-zone');
  await disposeFuture;
  await tester.runAsync(() async {
    if (await harness.temporaryDirectory.exists()) {
      for (var retry = 0; ; retry++) {
        try {
          await harness.temporaryDirectory.delete(recursive: true);
          break;
        } on FileSystemException catch (e) {
          if (e.osError?.errorCode != 32 || retry >= 5) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
      }
    }
  });
}
