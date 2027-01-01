import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all marker families grow continuously at the camera zoom', () {
    for (var type = 0; type <= 15; type++) {
      var last = mapNodeIconExtent(type, 3.25);
      for (var i = 1; i <= 490; i++) {
        final next = mapNodeIconExtent(type, 3.25 + .01 * i);
        expect(next, inInclusiveRange(last, last + .06));
        last = next;
      }
      expect(last, greaterThan(1.5 * mapNodeIconExtent(type, 3.25)));
      expect(last, equals(mapNodeIconExtent(type, 10)));
    }
  });

  test('normalizing the padded assets keeps every visible pixel', () async {
    for (final type in [0, 9, 10, 11, 12, 13]) {
      for (final active in [true, false]) {
        final bytes = await File(
          bdoNodeIconAssetPath(type, active: active),
        ).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final image = (await codec.getNextFrame()).image;
        try {
          final source = mapNodeIconSource(type, image);
          final rgba = (await image.toByteData())!;
          var minX = image.width, minY = image.height, maxX = 0, maxY = 0;
          for (int y = 0; y < image.height; y++) {
            for (int x = 0; x < image.width; x++) {
              if (rgba.getUint8(4 * (y * image.width + x) + 3) < 128) continue;
              if (x < minX) minX = x;
              if (y < minY) minY = y;
              if (x > maxX) maxX = x;
              if (y > maxY) maxY = y;
            }
          }
          final visible = Rect.fromLTRB(
            minX.toDouble(),
            minY.toDouble(),
            maxX + 1.0,
            maxY + 1.0,
          );
          expect(source.intersect(visible), visible, reason: 'type $type');
          expect((source.center - visible.center).distance, lessThan(1.1));
          expect(visible.longestSide / source.width, closeTo(.875, .012));
        } finally {
          image.dispose();
          codec.dispose();
        }
      }
    }
  });

  late BdoResourceMapDataset dataset;
  setUpAll(() async {
    dataset = await BdoResourceMapLoader.loadBundled();
  });
  const viewport = Size(1120, 720);
  const anchor = Offset(680, 315);
  for (final reduced in [false, true]) {
    testWidgets(
      'bridge pin, wheel accumulation, reversal and takeover, reduced motion $reduced',
      (tester) async {
        final bridge = dataset.workerNodesById['63']!;
        expect(bridge.siteName, "Elder's Bridge");
        expect(bridge.supportedSourceIconType, 0);
        expect(dataset.workerNodesById['71']!.supportedSourceIconType, 0);
        final cache = Directory.systemTemp.createTempSync('map_zoom_');
        final client = MockClient((_) async => http.Response('', 404));
        addTearDown(client.close);
        addTearDown(() => cache.deleteSync(recursive: true));
        await tester.binding.setSurfaceSize(viewport);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: viewport,
                disableAnimations: reduced,
                textScaler: TextScaler.linear(1.45),
              ),
              child: BdoResourceMap(
                dataset: dataset,
                cacheDirectory: cache,
                tileHttpClient: client,
                showSourceNotice: false,
                nodeNetworkPreferences: BdoNodeNetworkPreferences(
                  showAllMapNodes: true,
                  showAllNodeConnections: true,
                  showWorkerOutputIcons: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final controller = tester
            .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
            .cameraController;
        double zoom() => controller.camera.zoom;
        controller.showPoint(bridge.location, viewport: viewport, zoom: 5.25);
        await tester.pumpAndSettle();
        final world = controller.screenToWorld(anchor, viewport);
        void wheel(double dy) => tester.binding.handlePointerEvent(
          PointerScrollEvent(position: anchor, scrollDelta: Offset(0, dy)),
        );
        void check() {
          expect(
            (controller.worldToScreen(world, viewport) - anchor).distance,
            lessThan(.001),
          );
          final pin = find.byKey(
            const ValueKey('resource-map-orientation-node-63'),
          );
          final rect = tester.getRect(pin);
          final center = controller.worldToScreen(
            bridge.location.mapPoint,
            viewport,
          );
          expect(rect.center.dx, closeTo(center.dx, .01));
          expect(
            rect.bottom - center.dy,
            closeTo(zoom() >= 5.45 ? 22 : 20, .01),
          );
          if (zoom() >= 5.45) {
            expect(
              tester
                  .getBottomLeft(
                    find.descendant(
                      of: pin,
                      matching: find.text(bridge.siteName),
                    ),
                  )
                  .dy,
              lessThan(center.dy - 20),
            );
          }
        }

        check();
        wheel(-120);
        await tester.pump();
        expect(zoom(), reduced ? equals(5.75) : inExclusiveRange(5.25, 5.75));
        check();
        await tester.pump(const Duration(milliseconds: 48));
        check();
        wheel(-120);
        await tester.pumpAndSettle();
        expect(zoom(), closeTo(6.25, 1e-6));
        check();
        wheel(-120);
        await tester.pump();
        final middle = zoom();
        wheel(120);
        expect(zoom(), lessThan(middle));
        await tester.pumpAndSettle();
        expect(zoom(), closeTo(middle - .5, 1e-6));
        check();
        wheel(-120);
        await tester.pump();
        controller.panBy(const Offset(-12, 10), viewport);
        final stopped = zoom();
        await tester.pumpAndSettle();
        expect(zoom(), stopped);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
