import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/features/gathering/gathering_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/gathering_guide_link.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_theme_adapter.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_gathering_companion/domain/models.dart';
import 'package:bdo_gathering_companion/src/gathering_companion_home.dart';
import 'package:bdo_gathering_companion/src/recipe_checklist.dart';
import 'package:bdo_gathering_companion/src/services/session_store.dart';
import 'package:bdo_gathering_companion/src/ui/theme.dart';
import 'package:bdo_gathering_companion/src/widgets/spot_map.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/native_preview_fonts.dart';

class _MemoryStore extends SessionStore {
  _MemoryStore() : super(directory: Directory.systemTemp);
  int writes = 0;
  @override
  Future<void> save() async => writes++;
}

const _capture = ValueKey('map-guide-capture');
Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _save(WidgetTester tester, String name) async {
  final path = Platform.environment['MAP_GUIDE_AUDIT_DIR'];
  if (path == null) return;
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 140)),
    );
    await tester.pumpAndSettle();
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_capture),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$path/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Catalog catalog;
  late BdoResourceMapDataset dataset;
  final theme = RetainedThemeRegistry.sakuraNightGarden;
  setUpAll(() async {
    if (Platform.isWindows) await loadNativePreviewFonts();
    catalog = await Catalog.shared();
    dataset = await BdoResourceMapLoader.loadBundled();
  });

  test(
    'exact guide index covers each mapped spot once and respects tool restrictions',
    () async {
      expect(await Catalog.shared(), same(catalog));
      expect(catalog.guidesForLoot('Blood'), isEmpty);
      expect(catalog.guidesForLoot('  wOlF BLOOD ').first.methodId, 'fluid');
      expect(catalog.guidesForLoot('Wolf Blood'), hasLength(2));
      expect(catalog.guidesForLoot('Wolf Hide').first.methodId, 'tanning');
      final items = <String>{};
      var destinations = 0;
      for (final resource in dataset.resources) {
        final guides = catalog.guidesForLoot(resource.name);
        if (guides.isEmpty) continue;
        if (!items.add(resource.name)) continue;
        final expected = [
          for (final spot in catalog.spots)
            if (spot.mapped &&
                spot.methodIds.any(
                  (id) => catalog
                      .lootForSpot(spot, id)
                      .any((item) => item.name == resource.name),
                ))
              spot.id,
        ];
        expect(
          guides.map((guide) => guide.spot.id),
          expected,
          reason: resource.name,
        );
        for (final guide in guides) {
          expect(
            catalog
                .lootForSpot(guide.spot, guide.methodId)
                .map((item) => item.name),
            contains(resource.name),
          );
          destinations++;
        }
      }
      expect(items.length, greaterThan(100));
      debugPrint(
        'Map guides: ${items.length} materials, $destinations spot links.',
      );
    },
  );

  testWidgets(
    'Resource Map link follows the selected loot without changing the map',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 752);
      addTearDown(tester.view.reset);
      final cache = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('material-spot-test-'),
      ))!;
      final client = MockClient((_) async => http.Response('', 404));
      final controller = BdoResourceMapController();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
        client.close();
        await tester.runAsync(() => cache.delete(recursive: true));
      });
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme.materialTheme(),
          home: ResourceMapThemeAdapter(
            spec: theme,
            child: RepaintBoundary(
              key: _capture,
              child: BdoResourceMap(
                dataset: dataset,
                controller: controller,
                tileHttpClient: client,
                cacheDirectory: cache,
                showSourceNotice: false,
                resourceIconBuilder: (_, resource, size) => GameIcon(
                  catalog.guidesForLoot(resource.name).firstOrNull?.item.icon ??
                      '',
                  size: size,
                ),
                gatheringGuideBuilder: (name) => GatheringGuideLink(
                  material: name,
                  onOpen: (name) => opened = name,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.focus(
        const BdoResourceMapFocusRequest(
          materialName: 'Wolf Blood',
          source: BdoResourceMapFocusSource.manualGathering,
        ),
      );
      await tester.pumpAndSettle();
      final target = _key('open-material-gathering-guide');
      await _save(tester, 'resource-wolf-blood');
      expect(target, findsOneWidget);
      await tester.tap(target);
      expect(opened, 'Wolf Blood');
      await tester.tap(_key('resource-map-atlas-product-item:6014'));
      await tester.pumpAndSettle();
      await tester.tap(target);
      expect(opened, 'Wolf Hide');
      expect(controller.revision, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.0, 1.35]) {
    testWidgets(
      'hosted guide at $scale× preserves searches, rapid changes and checklist return',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 752);
        addTearDown(tester.view.reset);
        const channel = MethodChannel('bdo_gathering/native');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => true);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final controller = GatheringRecipeChecklistController()
          ..openMaterial('Wolf Hide')
          ..openMaterial('Wolf Blood', fromResourceMap: true);
        final store = _MemoryStore();
        int back = 0;
        await tester.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: GatheringWorkspace.presentation(
              theme: theme,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: companionTheme(
                  visualPalette: gatheringPaletteForTheme(theme),
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: scale > 1,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: companionBackdropBuilder(context, child),
                ),
                home: RepaintBoundary(
                  key: _capture,
                  child: CompanionHome(
                    catalog: catalog,
                    store: store,
                    glassOpacityPercent: 70,
                    onGlassOpacityChanged: (_) {},
                    onReturnToResourceMap: () => back++,
                    recipeChecklistController: controller,
                    recipeChecklistBuilder:
                        (_, hasSpot, showSpot, close, locations) => TextButton(
                          key: const ValueKey('test-open-hide'),
                          onPressed: () => showSpot('Wolf Hide'),
                          child: const Text('Wolf Hide'),
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final guides = catalog.guidesForLoot('Wolf Blood');
        SpotMap map() => tester.widget<SpotMap>(_key('spot-guide-map'));
        expect(map().selected?.id, guides.first.spot.id);
        expect(map().spots, hasLength(2));
        expect(_key('guide-tool-fluid'), findsOneWidget);
        expect(find.text('Fluid collecting'), findsOneWidget);
        expect(_key('guide-tool-butcher'), findsNothing);
        await _save(tester, 'gathering-wolf-blood-$scale');
        await tester.tap(_key('guide-material-next'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(map().selected?.id, guides.last.spot.id);
        expect(_key('guide-tool-${guides.last.methodId}'), findsOneWidget);
        await tester.tap(_key('guide-material-previous'));
        await tester.pumpAndSettle();
        expect(map().selected?.id, guides.first.spot.id);
        await tester.tap(_key('guide-change-spot'));
        await tester.pumpAndSettle();
        expect(back, 1);
        final search = _key('spot-search');
        await tester.enterText(search, 'deer');
        await tester.pumpAndSettle();
        MapZoomRail zoom() =>
            tester.widget<MapZoomRail>(find.byType(MapZoomRail));
        zoom().onZoomChanged(4.2);
        await tester.pumpAndSettle();
        controller.open();
        await tester.pumpAndSettle();
        await tester.tap(_key('test-open-hide'));
        await tester.pumpAndSettle();
        expect(_key('guide-tool-tanning'), findsOneWidget);
        expect(zoom().value, 6.1);
        await tester.tap(_key('guide-change-spot'));
        await tester.pumpAndSettle();
        expect(_key('test-open-hide'), findsOneWidget);
        expect(zoom().value, 4.2);
        expect(tester.widget<TextField>(search).controller!.text, 'deer');
        expect(back, 1);
        expect(store.sessions, isEmpty);
        expect(store.writes, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }
}
