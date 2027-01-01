import 'dart:io';

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const viewport = Size(1200, 800);
  final source = BdoTileSource.workermanCommunity;
  late BdoResourceMapDataset bundled;
  late Directory cache;
  late MockClient client;

  setUpAll(() async {
    bundled = await BdoResourceMapLoader.loadBundled();
    cache = await Directory.systemTemp.createTemp('bdo_node_retention_');
    client = MockClient((_) async => http.Response('', HttpStatus.notFound));
  });

  tearDownAll(() async {
    client.close();
    if (cache.existsSync()) await cache.delete(recursive: true);
  });

  Future<void> openMap(
    WidgetTester tester,
    BdoResourceMapDataset dataset,
  ) async {
    await tester.binding.setSurfaceSize(viewport);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: viewport, disableAnimations: true),
          child: BdoResourceMap(
            dataset: dataset,
            cacheDirectory: cache,
            tileHttpClient: client,
            tileSource: source,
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
  }

  BdoMapCanvas canvas(WidgetTester tester) =>
      tester.widget<BdoMapCanvas>(find.byType(BdoMapCanvas));

  Finder keyed(String key) => find.byKey(ValueKey(key));

  Map<Key, Positioned> markers(WidgetTester tester) => {
    for (final widget in tester.widgetList<Positioned>(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return widget is Positioned &&
            key is ValueKey<String> &&
            (key.value.startsWith('resource-map-orientation-node-') ||
                key.value.startsWith('resource-map-landmark-'));
      }),
    ))
      widget.key!: widget,
  };

  testWidgets(
    'dense markers reuse their contents through Materials, zoom and a long pan',
    (tester) async {
      await openMap(tester, bundled);
      final camera = canvas(tester).cameraController;
      final center = bundled.workerNodes
          .firstWhere((node) => node.siteName == 'Heidel')
          .location
          .mapPoint;
      camera.setCamera(BdoMapCamera(center: center, zoom: 3.75), viewport);
      await tester.pumpAndSettle();
      var before = markers(tester);
      Set<Key> visibleLabels() => find
          .byWidgetPredicate(
            (w) =>
                w is Positioned &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'resource-map-landmark-',
                ),
          )
          .evaluate()
          .where((e) => (e.renderObject! as RenderBox).size.height > 44)
          .map((e) => e.widget.key!)
          .toSet();
      var labels = visibleLabels();

      void checkReuse() {
        final after = markers(tester);
        final currentLabels = visibleLabels();
        final shared = before.keys.where(after.containsKey).toList();
        expect(shared.length, greaterThan(20));
        for (final key in shared) {
          // A crowded landmark keeps its pin when the label loses space.
          // Only a change of presentation should replace the cached marker.
          if (labels.contains(key) != currentLabels.contains(key)) {
            expect(after[key]!.child, isNot(same(before[key]!.child)));
            continue;
          }
          expect(after[key]!.child, same(before[key]!.child), reason: '$key');
        }
        before = after;
        labels = currentLabels;
      }

      await tester.tap(keyed('resource-map-home-find-material'));
      await tester.pumpAndSettle();
      expect(keyed('resource-map-material-categories'), findsOneWidget);
      expect(canvas(tester).showAllNetworkConnections, isTrue);
      checkReuse();
      camera.zoomAround(
        zoom: 3.9,
        anchor: viewport.center(Offset.zero),
        viewport: viewport,
      );
      await tester.pump();
      checkReuse();
      // Exceed the retained overscan's rebase threshold in a single frame.
      camera.panBy(const Offset(320, 0), viewport);
      await tester.pump();
      checkReuse();
      await tester.pump(const Duration(milliseconds: 120));
      final settled = markers(tester);
      for (final entry in before.entries) {
        expect(
          settled[entry.key],
          same(entry.value),
          reason: 'A completed rebase already positioned every marker.',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a zoom immediately followed by a pan keeps every visible marker',
    (tester) async {
      await openMap(tester, bundled);
      final camera = canvas(tester).cameraController;
      final center = bundled.workerNodes
          .firstWhere((node) => node.siteName == 'Heidel')
          .location
          .mapPoint;
      camera.setCamera(BdoMapCamera(center: center, zoom: 4.2), viewport);
      await tester.pumpAndSettle();
      final visible = Offset.zero & viewport;
      Map<Key, Rect> onScreen() {
        final result = <Key, Rect>{};
        for (final element in find.byWidgetPredicate((w) {
          final key = w.key;
          if (w is! Positioned || key is! ValueKey<String>) return false;
          return key.value.startsWith('resource-map-orientation-node-') ||
              key.value.startsWith('resource-map-worker-output-');
        }).evaluate()) {
          final box = element.renderObject! as RenderBox;
          final rect = box.localToGlobal(Offset.zero) & box.size;
          if (visible.overlaps(rect)) result[element.widget.key!] = rect;
        }
        return result;
      }

      for (final delta in [Offset.zero, const Offset(170, -80)]) {
        for (final z in [4.6, 5.3, 4.8]) {
          camera.zoomAround(
            zoom: z,
            anchor: viewport.center(Offset.zero),
            viewport: viewport,
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        if (delta != Offset.zero) {
          camera.panBy(delta, viewport);
          await tester.pump(const Duration(milliseconds: 16));
        }
        final during = onScreen();
        expect(during.length, greaterThan(20));
        expect(
          during.keys.any((key) => key.toString().contains('worker-output-')),
          isTrue,
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(onScreen(), during);
      }
      expect(tester.takeException(), isNull);
    },
  );

  BdoResourceMapDataset connections(Map<String, double> xPositions) {
    final scale = source.scaleForZoom(5);
    return BdoResourceMapDataset(
      manifest: bundled.manifest,
      resources: const [],
      workerNodes: [
        for (final entry in xPositions.entries)
          BdoWorkerNode(
            id: entry.key,
            name: entry.key,
            nodeType: 'Connection',
            region: 'Test',
            location: source.worldBounds.center
                .translate(entry.value / scale, 0)
                .worldPoint,
            contributionPoints: 1,
            linkIds: const [],
            outputs: const [],
            isResourceNode: false,
          ),
      ],
      gatheringSpots: const [],
      gatheringPoints: const [],
      gatheringRoutes: const [],
    );
  }

  testWidgets(
    'overlapping targets follow a retained pan and hit the frontmost node',
    (tester) async {
      await openMap(tester, connections({'back': -8, 'front': 9}));
      final camera = canvas(tester).cameraController;
      camera.setCamera(
        BdoMapCamera(center: source.worldBounds.center, zoom: 5),
        viewport,
      );
      await tester.pump();
      final front = keyed('resource-map-orientation-node-front');
      final back = keyed('resource-map-orientation-node-back');
      final first = tester.getRect(front);
      camera.panBy(const Offset(26, 41), viewport);
      await tester.pump();
      final target = tester.getRect(front);
      expect(
        (target.topLeft - first.topLeft - const Offset(26, 41)).distance,
        lessThan(.01),
      );
      // Both markers span the boundary of a hit-test row.
      final point = target.bottomLeft + const Offset(2, -2);
      expect(tester.getRect(back).contains(point), isTrue);
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(canvas(tester).selectedNodeId, 'front');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retained markers update their labels, hit areas and Invest actions',
    (tester) async {
      await openMap(tester, connections({'Ridge': 0}));
      final camera = canvas(tester).cameraController;
      final marker = keyed('resource-map-orientation-node-Ridge');
      final label = find.descendant(of: marker, matching: find.text('Ridge'));
      camera.setCamera(
        BdoMapCamera(center: source.worldBounds.center, zoom: 6),
        viewport,
      );
      await tester.pump();
      expect(label, findsOneWidget);
      camera.setCamera(
        BdoMapCamera(center: source.worldBounds.center, zoom: 5),
        viewport,
      );
      await tester.pump();
      expect(label, findsNothing);
      expect(tester.getSize(marker).height, 40);

      await tester.tap(keyed('resource-map-home-more-tools'));
      await tester.pumpAndSettle();
      final setup = keyed('resource-map-home-setup');
      await tester.ensureVisible(setup);
      await tester.tap(setup);
      await tester.pumpAndSettle();
      await tester.tap(keyed('resource-map-invest-node-mode'));
      await tester.pumpAndSettle();

      Finder action(String verb) => find.descendant(
        of: marker,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == '$verb Ridge as an invested node',
        ),
      );
      expect(tester.getSize(marker).height, 44);
      expect(action('Save'), findsOneWidget);
      await tester.tap(marker);
      await tester.pumpAndSettle();
      expect(action('Remove'), findsOneWidget);
      expect(canvas(tester).activeNodeIds, contains('Ridge'));
      expect(tester.takeException(), isNull);
    },
  );
}
