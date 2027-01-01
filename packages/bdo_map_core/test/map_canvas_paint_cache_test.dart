import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bdo_map_core/src/engine/map_camera.dart';
import 'package:bdo_map_core/src/engine/tile_cache.dart';
import 'package:bdo_map_core/src/engine/tile_manager.dart';
import 'package:bdo_map_core/src/model/map_geometry.dart';
import 'package:bdo_map_core/src/model/resource_map_data.dart';
import 'package:bdo_map_core/src/model/tile_source.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _size = Size.square(256);
const _source = BdoTileSource(
  id: 'retained-map',
  displayName: 'Map paint fixture',
  urlTemplate: 'https://example.test/{z}/{x}_{y}.png',
  worldBounds: BdoMapBounds(left: -4096, top: -4096, right: 4096, bottom: 4096),
  attribution: 'Fixture',
  usageNotice: 'Fixture',
  worldUnitsAtZoomZero: 8192,
);

BdoWorkerNode _node(
  String id,
  double x,
  double y, [
  List<String> links = const [],
]) => BdoWorkerNode(
  id: id,
  name: id,
  nodeType: 'Connection',
  region: 'Test',
  location: BdoWorldPoint(x, -y),
  contributionPoints: 1,
  linkIds: links,
  outputs: const [],
  isResourceNode: false,
);

final _roads = {
  for (var i = 0; i <= 100; i++)
    'n$i': _node('n$i', i * 10.0 - 500, i.isEven ? -60 : 60, [
      if (i > 0) 'n${i - 1}',
      if (i < 100) 'n${i + 1}',
    ]),
};

final _points = [
  for (var i = 0; i <= 100; i++)
    BdoGatheringPoint(
      id: 'p$i',
      location: BdoWorldPoint(i * 10.0 - 500, 35),
      resourceIds: const ['ore'],
      target: 'Ore',
      kind: 'mining',
      label: 'Ore',
      verification: BdoGatheringVerification.crossChecked,
      provenanceId: 'fixture',
    ),
];

void main() {
  late BdoMapCameraController camera;
  late _NoTiles tiles;

  setUp(() {
    camera = BdoMapCameraController(
      tileSource: _source,
      initialCamera: const BdoMapCamera(center: BdoMapPoint.zero, zoom: 5),
    );
    tiles = _NoTiles();
  });

  tearDown(() {
    camera.dispose();
    tiles.dispose();
  });

  testWidgets(
    'dense roads and dots replay the live pixels and expire independently',
    (tester) async {
      await tester.runAsync(() async {
        final cache = BdoMapPaintCache();
        addTearDown(cache.dispose);
        BdoMapPainter painter({
          bool retain = true,
          String? selected,
          bool all = true,
        }) => BdoMapPainter(
          paintCache: retain ? cache : null,
          cameraController: camera,
          tileManager: tiles,
          workerNodes: const [],
          workerNodesById: _roads,
          gatheringSpots: const [],
          gatheringPoints: _points,
          gatheringRoutes: const [],
          showConnections: false,
          showAllNetworkConnections: all,
          selectedNodeId: null,
          selectedPointId: selected,
          selectedSpotId: null,
          selectedRouteId: null,
          colorScheme: const ColorScheme.dark(),
        );

        await _render(painter());
        final roads = cache.debugConnectionPicture!;
        final points = cache.debugGatheringPicture!;
        // Include new pins entering from the right, beyond the initial viewport.
        camera.panBy(const Offset(-96, 12), _size);
        final translated = await _render(painter());
        final direct = await _render(painter(retain: false));
        // A translated line and a line with translated endpoints can differ
        // by a few antialias coverage levels on steep diagonals. Limit both
        // the worst channel and the fraction affected across the whole frame.
        var different = 0;
        var maximumDelta = 0;
        for (var i = 0; i < translated.length; i++) {
          final diff = (translated[i] - direct[i]).abs();
          if (diff == 0) continue;
          different++;
          if (diff > maximumDelta) maximumDelta = diff;
        }
        expect(maximumDelta, lessThanOrEqualTo(4));
        expect(different / translated.length, lessThan(.002));
        expect(cache.debugConnectionPicture, same(roads));
        expect(cache.debugGatheringPicture, same(points));
        expect(cache.debugConnectionGraphBuildCount, 1);

        await _render(painter(selected: 'p60'));
        expect(points.debugDisposed, isTrue);
        expect(cache.debugConnectionPicture, same(roads));
        camera.panBy(const Offset(-260, 0), _size);
        await _render(painter());
        expect(roads.debugDisposed, isTrue);
        final replacement = cache.debugConnectionPicture!;
        final moved = await _render(painter(retain: false));
        expect(listEquals(moved, await _render(painter())), isTrue);

        camera.zoomAround(
          zoom: 3.75,
          anchor: _size.center(Offset.zero),
          viewport: _size,
        );
        final zoomed = await _render(painter());
        expect(
          listEquals(zoomed, await _render(painter(retain: false))),
          isTrue,
        );
        expect(replacement.debugDisposed, isTrue);
        expect(cache.debugConnectionGraphBuildCount, 1);
        expect(cache.debugConnectionPicture, isNull);
        await _render(painter());
        final settled = cache.debugConnectionPicture!;
        final dots = cache.debugGatheringPicture!;
        await _render(painter(all: false));
        expect(settled.debugDisposed, isTrue);
        expect(cache.debugGatheringPicture, same(dots));
        camera.zoomAround(
          zoom: 5,
          anchor: _size.center(Offset.zero),
          viewport: _size,
        );
        await _render(painter(all: false));
        await _render(painter(all: false));
        final pins = cache.debugGatheringPicture!;
        camera.panBy(const Offset(43, 9), _size);
        final translatedDots = await _render(painter(all: false));
        final directDots = await _render(painter(all: false, retain: false));
        expect(cache.debugGatheringPicture, same(pins));
        expect(listEquals(translatedDots, directDots), isTrue);
        final pin = camera.worldToScreen(_points[81].location.mapPoint, _size);
        final offset = (pin.dy.round() * 256 + pin.dx.round()) * 4;
        expect(translatedDots.sublist(offset, offset + 4), [
          0xf2,
          0xa0,
          0x5f,
          0xff,
        ]);
        cache.dispose();
        expect(pins.debugDisposed, isTrue);
        expect(dots.debugDisposed, isTrue);
      });
    },
  );

  testWidgets(
    'workers translate with hit targets until a new node enters the layout',
    (tester) async {
      final nodes = [_node('center', 0, 0), _node('outside', 180, 0)];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: _size,
              child: BdoMapCanvas(
                cameraController: camera,
                tileManager: tiles,
                workerNodes: nodes,
                workerNodesById: {
                  ..._roads,
                  for (final node in nodes) node.id: node,
                },
                gatheringSpots: const [],
                gatheringRoutes: const [],
                showConnections: false,
                showAllNetworkConnections: true,
                onHit: (_) {},
              ),
            ),
          ),
        ),
      );
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is BdoMapPainter,
                    ),
                  )
                  .painter!
              as BdoMapPainter;
      final picture = painter.paintCache.debugConnectionPicture!;
      final layout = painter.overlayLayoutProvider!;
      final initial = layout();
      expect(initial.nodeClusters, hasLength(1));

      camera.panBy(const Offset(-8, 0), _size);
      await tester.pump();
      expect(layout(), same(initial));
      expect(
        layout().livePositionFor(initial.nodeClusters.single.position),
        const Offset(120, 128),
      );
      expect(layout().hitTest(const Offset(101, 128))?.hit.id, 'center');
      expect(layout().hitTest(const Offset(147, 128)), isNull);

      camera.panBy(const Offset(-60, 0), _size);
      await tester.pump();
      expect(layout(), isNot(same(initial)));
      expect(layout().nodeClusters, hasLength(2));
      expect(layout().hitTest(const Offset(240, 128))?.hit.id, 'outside');
      expect(painter.paintCache.debugConnectionPicture, same(picture));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(picture.debugDisposed, isTrue);
    },
  );
}

Future<Uint8List> _render(BdoMapPainter painter) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), _size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(256, 256);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

class _NoTiles extends BdoTileManager {
  _NoTiles()
    : super(
        source: _source,
        diskCache: BdoMapDiskCache(
          rootDirectory: Directory.systemTemp,
          sourceNamespace: 'paint-cache-test-unused',
        ),
      );

  @override
  void updateViewport({
    required BdoMapBounds visibleBounds,
    required int zoom,
    int prefetchRing = 1,
  }) {}
}
