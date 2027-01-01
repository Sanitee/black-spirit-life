import 'dart:convert';
import 'dart:io';

import 'package:bdo_map_core/src/engine/map_camera.dart';
import 'package:bdo_map_core/src/engine/tile_cache.dart';
import 'package:bdo_map_core/src/engine/tile_manager.dart';
import 'package:bdo_map_core/src/model/map_geometry.dart';
import 'package:bdo_map_core/src/model/resource_map_data.dart';
import 'package:bdo_map_core/src/model/tile_source.dart';
import 'package:bdo_map_core/src/network/node_network_models.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _OfflineTiles extends BdoTileManager {
  _OfflineTiles()
    : super(
        source: BdoTileSource.workermanCommunity,
        diskCache: BdoMapDiskCache(
          rootDirectory: Directory.systemTemp,
          sourceNamespace: 'planned-connections-unused',
        ),
      );

  @override
  void updateViewport({
    required BdoMapBounds visibleBounds,
    required int zoom,
    int prefetchRing = 1,
  }) {}
}

BdoMapOverlayLayout _layout(WidgetTester tester) {
  final canvas = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is BdoMapPainter,
  );
  final painter = tester.widget<CustomPaint>(canvas).painter! as BdoMapPainter;
  return painter.overlayLayoutProvider!();
}

void main() {
  final root = File('assets/data/resource_map.json').existsSync()
      ? '.'
      : 'packages/bdo_map_core';
  final json =
      jsonDecode(File('$root/assets/data/resource_map.json').readAsStringSync())
          as Map<String, Object?>;
  final byId = <String, BdoWorkerNode>{
    for (final row
        in (json['workerNodes']! as List).cast<Map<String, Object?>>())
      row['id']! as String: BdoWorkerNode.fromJson(row),
  };
  // Port Epheria to Elder's Bridge, Velia to three fish drying yards.
  final edges = [
    for (final (a, b) in const [
      ('604', '71'),
      ('71', '63'),
      ('63', '209'),
      ('1', '1018'),
      ('1018', '1019'),
      ('1019', '1022'),
      ('1022', '1023'),
      ('1018', '1039'),
      ('1039', '1040'),
      ('1018', '1042'),
    ])
      BdoNodeNetworkEdgeChange(
        firstNodeId: a,
        secondNodeId: b,
        kind: BdoNodeNetworkChangeKind.connect,
      ),
  ];
  final routeIds = {
    for (final edge in edges) edge.firstNodeId,
    for (final edge in edges) edge.secondNodeId,
  };
  const junctions = ['71', '63', '1018', '1019', '1022', '1039'];

  test(
    'the planned junctions have real links and active and focused artwork',
    () {
      for (final edge in edges) {
        expect(byId[edge.firstNodeId]!.linkIds, contains(edge.secondNodeId));
      }
      for (final id in junctions) {
        final node = byId[id]!;
        for (final highlighted in [false, true]) {
          final icon = node.nodeIconAssetPath(
            active: true,
            highlighted: highlighted,
          );
          expect(File('$root/$icon').existsSync(), isTrue, reason: node.name);
        }
      }
    },
  );

  testWidgets('a filtered plan retains every route stop through zoom and pan', (
    tester,
  ) async {
    final tiles = _OfflineTiles();
    final camera = BdoMapCameraController(tileSource: tiles.source);
    addTearDown(tiles.dispose);
    addTearDown(camera.dispose);
    BdoMapHit? tapped;
    Future<void> display({
      String? selected,
      bool focus = true,
      bool plan = true,
    }) => tester.pumpWidget(
      MaterialApp(
        home: BdoMapCanvas(
          cameraController: camera,
          tileManager: tiles,
          workerNodes: [byId['209']!, byId['1040']!, byId['21']!],
          workerNodesById: byId,
          gatheringSpots: const [],
          gatheringRoutes: const [],
          showConnections: false,
          selectedNodeId: selected,
          prioritizePlannedNetwork: focus,
          nodeNetworkEdgeChanges: plan ? edges : const [],
          nodeNetworkChangeKinds: plan
              ? {
                  for (final id in routeIds)
                    id: BdoNodeNetworkChangeKind.connect,
                }
              : const {},
          onHit: (hit) => tapped = hit,
        ),
      ),
    );
    await display();
    final viewport = tester.getSize(find.byType(BdoMapCanvas));
    final center = viewport.center(Offset.zero);
    for (final zoom in [0.0, 3.75, 5.0, 5.5, 6.25, 8.3]) {
      camera.showPoint(byId['1018']!.location, viewport: viewport, zoom: zoom);
      await tester.pump();
      final layout = _layout(tester);
      final ids = layout.nodeClusters.expand((c) => c.nodes).map((n) => n.id);
      expect(ids, unorderedEquals(routeIds), reason: 'zoom $zoom');
      if (zoom == 0) {
        expect(layout.nodeClusters.length, lessThan(routeIds.length));
      }
      for (final cluster in layout.nodeClusters) {
        final marker = layout.livePositionFor(cluster.position);
        final node = camera.worldToScreen(
          cluster.nodes.first.location.mapPoint,
          viewport,
        );
        expect(
          (marker - node).distance,
          lessThan(0.001),
          reason: 'Route markers belong on a real node, even at zoom $zoom',
        );
        if (cluster.nodes.any((n) => n.isProductionNode)) {
          expect(cluster.nodes.first.isProductionNode, isTrue);
        }
      }
    }
    for (final id in junctions) {
      final node = byId[id]!;
      camera.showPoint(node.location, viewport: viewport, zoom: 8.3);
      await tester.pump();
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 350));
      expect(tapped?.id, id, reason: node.name);
    }
    // The active stop stays individually selectable even at overview zoom.
    camera.showPoint(byId['1039']!.location, viewport: viewport, zoom: 3.75);
    await display(selected: '1039');
    expect(_layout(tester).hitTest(center)?.hit.id, '1039');
    // Switching to a material preview keeps the route clickable. Clearing
    // the plan removes the restored junctions from the cached hit layout.
    await display(focus: false);
    expect(
      _layout(tester).workerNodes.map((n) => n.id),
      unorderedEquals({...routeIds, '21'}),
    );
    camera.showPoint(byId['71']!.location, viewport: viewport, zoom: 8.3);
    await tester.pump();
    expect(_layout(tester).hitTest(center)?.hit.id, '71');
    await display(plan: false, selected: '209');
    expect(_layout(tester).workerNodes.map((n) => n.id), ['209', '1040', '21']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
