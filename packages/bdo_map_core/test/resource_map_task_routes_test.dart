import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BdoResourceMapDataset bundled;
  late List<int> tileBytes;
  late Directory cache;
  late MockClient client;

  setUpAll(() async {
    bundled = await BdoResourceMapLoader.loadBundled();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF182D38), BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(16, 16);
    tileBytes = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
  });

  setUp(() {
    cache = Directory.systemTemp.createTempSync('map_task_routes_');
    client = MockClient(
      (_) async => http.Response.bytes(
        tileBytes,
        HttpStatus.ok,
        headers: {'content-type': 'image/png'},
      ),
    );
  });

  tearDown(() async {
    client.close();
    for (var attempt = 0; attempt < 30 && cache.existsSync(); attempt++) {
      try {
        await cache.delete(recursive: true);
      } on FileSystemException {
        if (attempt == 29) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  });

  Future<void> open(
    WidgetTester tester, {
    required Size size,
    BdoResourceMapDataset? dataset,
    bool reduceMotion = true,
    BdoNodeNetworkPreferences? preferences,
    ValueChanged<BdoNodeNetworkPreferences>? onPreferences,
    ValueChanged<Set<String>>? onFavorites,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: reduceMotion),
          child: BdoResourceMap(
            dataset: dataset ?? bundled,
            cacheDirectory: cache,
            tileHttpClient: client,
            showSourceNotice: false,
            nodeNetworkPreferences: preferences,
            onNodeNetworkPreferencesChanged: onPreferences,
            onFavoriteResourceIdsChanged: onFavorites,
            tileSource: BdoTileSource(
              id: 'task-route-test',
              displayName: 'Local test fixture',
              urlTemplate: 'https://example.test/{z}/{x}_{y}.png',
              worldBounds: BdoTileSource.workermanCommunity.worldBounds,
              attribution: 'Local test fixture',
              usageNotice: 'Automated tests only.',
              fileExtension: 'png',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 250));
    final preview = find.byKey(
      const ValueKey('resource-map-node-target-preview-loading'),
    );
    for (
      var attempt = 0;
      attempt < 200 && preview.evaluate().isNotEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(
      preview,
      findsNothing,
      reason: 'The background preview must finish.',
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Switching Copper loot keeps one detail page and one Back step', (
    tester,
  ) async {
    await open(tester, size: const Size(1500, 900));
    await tap(tester, 'resource-map-home-find-material');
    await tap(tester, 'resource-map-section-oresMinerals');
    final source = bundled.fieldSources.singleWhere((s) => s.name == 'Copper');
    final key = 'resource-map-browser-source-${source.id}';
    final row = find.byKey(ValueKey(key));
    await tester.scrollUntilVisible(
      row,
      180,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('resource-map-resource-browser')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    final y = tester.getCenter(row).dy;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(source.products.map((product) => product.tool), [
      'Pickaxe',
      'Pickaxe',
    ]);
    for (var i = 0; i < 14; i++) {
      await tap(tester, 'resource-map-atlas-product-item:4057');
      await tap(tester, 'resource-map-atlas-product-item:4003');
    }
    await tap(tester, 'resource-map-task-back');
    expect(row, findsOneWidget);
    expect(tester.getCenter(row).dy, closeTo(y, 1));
  });

  for (final width in [900.0, 1500.0]) {
    for (final income in [true, false]) {
      testWidgets(
        'direct ${income ? 'income' : 'materials'} task returns home at $width',
        (tester) async {
          final original = BdoNodeNetworkPreferences(
            contributionPointBudget: 333,
            desiredResourceNodeCounts: {'item:4001': 2},
            currentNodeIds: {'42'},
            currentOwnedHouseIds: {'fixture-owned-house'},
          );
          final savedChanges = <BdoNodeNetworkPreferences>[];
          await open(
            tester,
            size: Size(width, 850),
            preferences: original,
            onPreferences: savedChanges.add,
          );
          if (!income) {
            await tap(tester, 'resource-map-home-more-tools');
          }
          await tap(
            tester,
            income
                ? 'resource-map-home-worker-income'
                : 'resource-map-home-plan-materials',
          );
          expect(
            find.byKey(
              ValueKey(
                income
                    ? 'resource-map-market-value-page'
                    : 'resource-map-node-planner-targets',
              ),
            ),
            findsOneWidget,
          );
          expect(find.text('What should your workers collect?'), findsNothing);
          await tap(tester, 'resource-map-task-back');
          expect(
            find.byKey(const ValueKey('resource-map-home-find-material')),
            findsOneWidget,
          );
          expect(find.text('What should your workers collect?'), findsNothing);
          expect(
            find.byKey(const ValueKey('resource-map-node-planner-targets')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('resource-map-market-value-page')),
            findsNothing,
          );
          expect(savedChanges, isEmpty);
          expect(original.contributionPointBudget, 333);
          expect(original.desiredResourceNodeCounts, {'item:4001': 2});
          expect(original.currentNodeIds, {'42'});
          expect(original.currentOwnedHouseIds, {'fixture-owned-house'});
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'material shortcuts keep the scrolled row and allow another pick',
    (tester) async {
      final changes = <BdoNodeNetworkPreferences>[];
      await open(
        tester,
        size: const Size(1200, 695),
        onPreferences: changes.add,
      );
      await tap(tester, 'resource-map-home-find-material');
      await tap(tester, 'resource-map-section-oresMinerals');
      Finder byId(String suffix) =>
          find.byKey(ValueKey('resource-map-$suffix'));
      const crystal = 'item:820039';
      const darkness = 'item:820037';
      final shortcut = byId('plan-workers-$crystal');
      final scroll = find.descendant(
        of: byId('resource-browser'),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(shortcut, 180, scrollable: scroll);
      await tester.pumpAndSettle();
      expect(find.text('Worker materials'), findsNothing);
      final hand = byId('gather-$crystal');
      final star = byId('favorite-$crystal');
      final y = tester.getCenter(shortcut).dy;
      expect(
        tester.state<ScrollableState>(scroll).position.pixels,
        greaterThan(100),
      );
      expect(tester.getCenter(hand).dy, closeTo(y, 1));
      expect(tester.getCenter(star).dy, closeTo(y, 1));
      expect(tester.getSize(shortcut), const Size.square(40));
      expect(tester.getSize(hand), const Size.square(40));
      expect(byId('gather-item:820035'), findsNothing);
      expect(byId('plan-workers-item:820035'), findsOneWidget);
      await tester.tap(hand);
      await tester.pumpAndSettle();
      expect(find.textContaining('Marni Sniper Hunting'), findsWidgets);
      expect(changes, isEmpty);
      await tap(tester, 'resource-map-task-back');
      expect(tester.getCenter(shortcut).dy, closeTo(y, 1));

      await tap(tester, 'resource-map-plan-workers-$crystal');
      final canvas = tester.widget<BdoMapCanvas>(find.byType(BdoMapCanvas));
      expect(canvas.nodeNetworkEdgeChanges, isNotEmpty);
      expect(
        canvas.nodeNetworkChangeKinds.values,
        contains(BdoNodeNetworkChangeKind.connect),
      );
      expect(byId('target-cost'), findsOneWidget);
      final search = byId('node-target-search');
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(tester.getSize(search).width, greaterThan(300));
      expect(byId('node-target-remove-$crystal'), findsOneWidget);
      expect(changes.last.desiredResourceNodeCounts, {crystal: 1});
      await tester.enterText(search, 'Crystal of D');
      await tester.pumpAndSettle();
      await tap(tester, 'resource-map-node-target-$darkness');
      expect(changes.last.desiredResourceNodeCounts, {crystal: 1, darkness: 1});
      await tap(tester, 'resource-map-node-target-view-selected');
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(byId('node-target-remove-$crystal'), findsOneWidget);
      expect(byId('node-target-remove-$darkness'), findsOneWidget);
      // Searching from Selected can still add a new worker material.
      await tester.enterText(search, 'Fiery Black Ore');
      await tester.pumpAndSettle();
      await tap(tester, 'resource-map-node-target-item:8933');
      expect(changes.last.desiredResourceNodeCounts, {
        crystal: 1,
        darkness: 1,
        'item:8933': 1,
      });
      await tap(tester, 'resource-map-task-back');
      expect(tester.getCenter(shortcut).dy, closeTo(y, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion opens the drawer and focuses without travel', (
    tester,
  ) async {
    const size = Size(1200, 752);
    await open(tester, size: size);
    Finder key(String id) => find.byKey(ValueKey('resource-map-$id'));
    final camera = tester
        .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
        .cameraController;
    final start = camera.camera;
    await tester.tap(key('home-find-material'));
    await tester.pump();
    expect(
      tester.getRect(key('atlas-dock')).left,
      tester.getRect(key('field-desk')).right + 16,
    );
    await tap(tester, 'resource-map-section-oresMinerals');
    final sulfur = bundled.resources.singleWhere((r) => r.name == 'Sulfur');
    final row = key('browser-resource-${sulfur.id}');
    await tester.scrollUntilVisible(
      row,
      330,
      scrollable: find.descendant(
        of: key('resource-browser'),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(row);
    await tester.pump();
    final arrived = camera.camera;
    expect(arrived.center, isNot(start.center));
    await tester.pumpAndSettle();
    expect(camera.camera.center, arrived.center);
    expect(camera.camera.zoom, arrived.zoom);
  });

  testWidgets(
    'Sulfur stays beside the rail through travel, Back and interruption',
    (tester) async {
      const size = Size(1200, 752);
      await open(tester, size: size, reduceMotion: false);
      Finder key(String id) => find.byKey(ValueKey('resource-map-$id'));
      final camera = tester
          .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
          .cameraController;
      final start = camera.camera;
      final dock = key('atlas-dock');
      final left = tester.getRect(key('field-desk')).right + 16;
      await tester.tap(key('home-find-material'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(tester.getRect(dock).left, lessThan(left));
      await tester.pumpAndSettle();
      expect(tester.getRect(dock).left, left);
      await tester.tap(key('section-oresMinerals'));
      await tester.pump();
      final list = key('resource-browser');
      final initialX = tester.getRect(list).left;
      await tester.pump(const Duration(milliseconds: 70));
      expect(tester.getRect(list).left, lessThan(initialX));
      await tester.pumpAndSettle();

      final sulfur = bundled.resources.singleWhere((r) => r.name == 'Sulfur');
      final row = key('browser-resource-${sulfur.id}');
      await tester.scrollUntilVisible(
        row,
        330,
        scrollable: find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      final y = tester.getCenter(row).dy;
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final mid = camera.camera;
      expect(mid.center, isNot(start.center));
      await tester.pumpAndSettle();
      expect(camera.camera.center, isNot(mid.center));
      expect(tester.getRect(dock).left, left);
      final node = bundled.workerNodesForResource(sulfur.id).first;
      final pin = camera.worldToScreen(node.location.mapPoint, size);
      expect(pin.dx, greaterThan(tester.getRect(dock).right));
      expect(pin.dx, lessThan(size.width - 64));
      await tester.tap(key('atlas-node-${node.id}'));
      await tester.pumpAndSettle();
      expect(tester.getRect(dock).left, left);
      expect(tester.takeException(), isNull);
      await tester.tap(key('task-back'));
      await tester.pumpAndSettle();
      await tester.tap(key('task-back'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(row).dy, closeTo(y, 1));
      expect(camera.camera.center, start.center);
      expect(camera.camera.zoom, start.zoom);
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      camera.panBy(const Offset(35, 18), size);
      final manual = camera.camera;
      await tester.pumpAndSettle();
      expect(camera.camera, same(manual));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('known browse row keeps its exact ID when names are identical', (
    tester,
  ) async {
    Set<String>? favorites;
    final data = _sameNameResources(bundled.manifest);
    final firstTextMatch = data
        .search('Shared Ore')
        .firstWhere((result) => result.kind == BdoSearchKind.resource);
    final selectedId = firstTextMatch.resourceId == 'ore-a' ? 'ore-b' : 'ore-a';
    await open(
      tester,
      size: const Size(1500, 850),
      dataset: data,
      onFavorites: (value) => favorites = value,
    );
    await tap(tester, 'resource-map-home-find-material');
    await tap(tester, 'resource-map-section-oresMinerals');
    await tap(tester, 'resource-map-browser-resource-$selectedId');
    expect(
      find.byKey(const ValueKey('resource-map-sidebar-details')),
      findsOneWidget,
    );
    await tap(tester, 'resource-map-detail-favorite-$selectedId');
    expect(favorites, {selectedId});
    expect(favorites, isNot(contains(firstTextMatch.resourceId)));
    await tap(tester, 'resource-map-task-back');
    expect(
      find.byKey(ValueKey('resource-map-browser-resource-$selectedId')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

BdoResourceMapDataset _sameNameResources(BdoDatasetManifest manifest) {
  final resources = [
    for (final id in ['ore-a', 'ore-b'])
      BdoResourceDefinition(
        id: id,
        name: 'Shared Ore',
        category: 'Ore',
        section: BdoResourceSection.oresMinerals,
        aliases: const [],
        acquisitionModes: const {BdoAcquisitionMode.fieldGathering},
      ),
  ];
  return BdoResourceMapDataset(
    manifest: manifest,
    resources: resources,
    workerNodes: const [],
    gatheringSpots: const [],
    gatheringRoutes: const [],
    gatheringPoints: [
      for (final resource in resources)
        BdoGatheringPoint(
          id: 'point-${resource.id}',
          location: BdoWorldPoint(resource.id == 'ore-a' ? -1000 : 1000, 1000),
          resourceIds: [resource.id],
          target: resource.name,
          kind: 'mining',
          label: resource.name,
          verification: BdoGatheringVerification.crossChecked,
          provenanceId: 'fixture',
        ),
    ],
  );
}
