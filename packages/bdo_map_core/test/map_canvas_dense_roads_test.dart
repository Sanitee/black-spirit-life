import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bdo_map_core/src/engine/map_camera.dart';
import 'package:bdo_map_core/src/engine/tile_cache.dart';
import 'package:bdo_map_core/src/engine/tile_manager.dart';
import 'package:bdo_map_core/src/model/map_geometry.dart';
import 'package:bdo_map_core/src/model/resource_map_data.dart';
import 'package:bdo_map_core/src/model/tile_source.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _size = Size.square(512);
const _source = BdoTileSource(
  id: 'road-test',
  displayName: 'Road test',
  urlTemplate: 'https://example.test/{z}/{x}_{y}.png',
  worldBounds: BdoMapBounds(left: -4096, top: -4096, right: 4096, bottom: 4096),
  attribution: 'Fixture',
  usageNotice: 'Fixture',
  worldUnitsAtZoomZero: 8192,
);

final _roads = {
  for (var i = 0; i < 288; i++)
    'n$i': BdoWorkerNode(
      id: 'n$i',
      name: 'Road $i',
      nodeType: 'Connection',
      region: 'Test',
      location: BdoWorldPoint(
        (i % 16 - 7.5) * 29 + 10 * math.sin(i),
        (i ~/ 16 - 8.5) * 24 + 10 * math.cos(i),
      ),
      contributionPoints: 1,
      linkIds: [if (i % 16 != 0) 'n${i - 1}', if (i >= 16) 'n${i - 16}'],
      outputs: const [],
      isResourceNode: false,
    ),
  // Longer crossing diagonals are painted on top of the grid and its joins.
  for (var i = 0; i < 4; i++)
    'c$i': BdoWorkerNode(
      id: 'c$i',
      name: 'Crossing $i',
      nodeType: 'Connection',
      region: 'Test',
      location: BdoWorldPoint(
        i.isEven ? -185 : 185,
        i == 0 || i == 3 ? -95 : 95,
      ),
      contributionPoints: 1,
      linkIds: [if (i.isEven) 'c${i + 1}'],
      outputs: const [],
      isResourceNode: false,
    ),
};

void main() {
  testWidgets('dense road mesh retains smooth strokes and crossings', (
    tester,
  ) async {
    final tiles = BdoTileManager(
      source: _source,
      diskCache: BdoMapDiskCache(
        rootDirectory: Directory.systemTemp,
        sourceNamespace: 'road-test-unused',
      ),
    );
    final camera = BdoMapCameraController(
      tileSource: _source,
      initialCamera: const BdoMapCamera(center: BdoMapPoint.zero, zoom: 5),
    );
    addTearDown(tiles.dispose);
    addTearDown(camera.dispose);
    await tester.runAsync(() async {
      for (final ratio in [1.0, 1.5, 2.0]) {
        Future<Uint8List> render({required bool batch}) async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder)..scale(ratio);
          BdoMapPainter(
            roadPixelRatio: batch ? ratio : null,
            cameraController: camera,
            tileManager: tiles,
            workerNodes: const [],
            workerNodesById: _roads,
            gatheringSpots: const [],
            gatheringRoutes: const [],
            showConnections: false,
            showAllNetworkConnections: true,
            selectedNodeId: null,
            selectedSpotId: null,
            selectedRouteId: null,
            colorScheme: const ColorScheme.dark(),
          ).paint(canvas, _size);
          final picture = recorder.endRecording();
          final side = (_size.width * ratio).round();
          final image = await picture.toImage(side, side);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          picture.dispose();
          return bytes!.buffer.asUint8List();
        }

        final old = await render(batch: false);
        final current = await render(batch: true);
        var delta = 0, maximum = 0, before = 0, after = 0, large = 0;
        for (var i = 0; i < old.length; i++) {
          if (i % 4 == 3) continue;
          final difference = (old[i] - current[i]).abs();
          if (difference > 30) large++;
          maximum = math.max(maximum, difference);
          delta += difference;
          before += old[i];
          after += current[i];
        }
        final channels = old.length * 3 ~/ 4;
        // Antialias coverage differs a little at oblique edges and round
        // joins. Require comparable brightness and constrain both average
        // error and rare outliers so gaps and reordered crossings fail.
        expect(delta / channels, lessThan(1.0), reason: 'DPR $ratio');
        expect(after / before, closeTo(1.0, .005), reason: 'DPR $ratio');
        expect(maximum, lessThan(45), reason: 'DPR $ratio');
        expect(large / channels, lessThan(.00002), reason: 'DPR $ratio');
      }
    });
  });
}
