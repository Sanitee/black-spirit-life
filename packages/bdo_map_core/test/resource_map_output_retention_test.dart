import 'dart:io';

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BdoResourceMapDataset bundled;
  late Directory cache;

  setUpAll(() async {
    bundled = await BdoResourceMapLoader.loadBundled();
    cache = await Directory.systemTemp.createTemp('bdo_output_retention_');
  });
  tearDownAll(() async {
    if (cache.existsSync()) await cache.delete(recursive: true);
  });

  testWidgets('cluster artwork stays mounted when an earlier cluster leaves', (
    tester,
  ) async {
    const source = BdoTileSource.workermanCommunity;
    const viewport = Size(1000, 700);
    final center = source.worldBounds.center;
    final items = bundled.resources.take(4).toList();
    BdoNodeOutput output(int index, {bool primary = true}) => BdoNodeOutput(
      resourceId: items[index].id,
      name: items[index].name,
      isPrimary: primary,
    );
    BdoWorkerNode site(
      String id,
      List<BdoNodeOutput> outputs, {
      double x = 0,
    }) => BdoWorkerNode(
      id: id,
      name: id,
      nodeType: 'Farm',
      region: 'Test',
      location: center.translate(x / source.scaleForZoom(4.5), 0).worldPoint,
      contributionPoints: 1,
      linkIds: const [],
      outputs: outputs,
      isResourceNode: true,
      isProductionNode: true,
    );

    final dataset = BdoResourceMapDataset(
      manifest: bundled.manifest,
      resources: items,
      workerNodes: [
        site('edge', [output(3)], x: 760),
        site('first', [output(1, primary: false), output(0)]),
        site('second', [output(2), output(1, primary: false)]),
      ],
      gatheringSpots: const [],
      gatheringPoints: const [],
      gatheringRoutes: const [],
    );
    final client = MockClient(
      (_) async => http.Response('', HttpStatus.notFound),
    );
    addTearDown(client.close);
    await tester.binding.setSurfaceSize(viewport);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: viewport, disableAnimations: true),
          child: BdoResourceMap(
            dataset: dataset,
            tileSource: source,
            cacheDirectory: cache,
            tileHttpClient: client,
            showSourceNotice: false,
            nodeNetworkPreferences: BdoNodeNetworkPreferences(
              showAllMapNodes: true,
              showWorkerOutputIcons: true,
            ),
            workerOutputIconBuilder: (_, resource, size) => SizedBox.square(
              key: ValueKey('art-${resource.id}'),
              dimension: size,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final camera = tester
        .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
        .cameraController;
    Finder art(int index) => find.byKey(ValueKey('art-${items[index].id}'));
    Future<void> zoom(double level) async {
      camera.setCamera(BdoMapCamera(center: center, zoom: level), viewport);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(art(0)).dx,
        lessThan(tester.getCenter(art(1)).dx),
      );
      expect(art(2), findsNothing);
      expect(find.text('+1'), findsOneWidget);
    }

    await zoom(4.5);
    final primary = tester.element(art(0));
    final secondary = tester.element(art(1));
    await zoom(5.1);
    expect(tester.element(art(0)), same(primary));
    expect(tester.element(art(1)), same(secondary));
    expect(tester.takeException(), isNull);
  });
}
