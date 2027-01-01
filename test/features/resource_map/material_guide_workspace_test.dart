import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/window/app_title_bar.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_workspace.dart';
import 'package:bdo_fishing_core/bdo_fishing_core.dart';
import 'package:bdo_gathering_companion/domain/models.dart';
import 'package:bdo_gathering_companion/src/widgets/spot_map.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_map_core/src/widgets/map_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  testWidgets(
    'Hosted guides retain the camera and search targets the prewarmed Fish Map',
    (tester) async {
      configureApplicationTestSurface(tester, const Size(1200, 752));
      const channel = MethodChannel('bdo_gathering/native');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final setup = (await tester.runAsync(() async {
        if (Platform.isWindows) await loadNativePreviewFonts();
        final harness = await ApplicationTestHarness.create();
        await harness.disposeControllerOnly();
        await Future.wait<Object>([
          BdoResourceMapLoader.loadBundled(),
          BdoWorkerEconomicsLoader.loadBundled(),
          LodgingDataLoader.loadBundled(),
          Catalog.shared(),
        ]);
        return harness;
      }))!;
      final harness = setup.rebindControllerInCurrentZone();
      final local = MockClient((_) async => http.Response('', 404));
      Future<void> cleanUp() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        local.close();
        var disposed = false;
        final disposal = harness.bundle.controller.dispose().whenComplete(
          () => disposed = true,
        );
        for (var i = 0; i < 20 && !disposed; i++) {
          await tester.pump();
        }
        expect(disposed, isTrue);
        await disposal;
        await tester.runAsync(
          () => harness.temporaryDirectory.delete(recursive: true),
        );
      }

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(finder, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump();
      }

      try {
        await tester.pumpWidget(
          BdoCraftPlannerApp(
            applicationFuture: Future.value(harness.bundle),
            marketGateway: const EmptyMarketGateway(),
            enableOpportunityAutoCheck: false,
            enableBetaUpdates: false,
            repeatFullSetupEveryApplicationVersion: false,
            resourceMapConfiguration: ResourceMapWorkspaceConfiguration(
              cacheDirectory: Directory(
                '${harness.temporaryDirectory.path}/map-cache',
              ),
              tileHttpClient: local,
              showSourceNotice: false,
            ),
          ),
        );
        final resourceTab = find.descendant(
          of: find.byType(AppTitleTabStrip),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.button == true &&
                w.properties.label == 'Resource Map',
          ),
        );
        await waitFor(resourceTab);
        await tester.tap(resourceTab);
        final map = find.byType(BdoResourceMap);
        await waitFor(map);
        final originalState = tester.state(map);
        final controller = tester.widget<BdoResourceMap>(map).controller!;
        controller.focus(
          const BdoResourceMapFocusRequest(
            materialName: 'Wolf Blood',
            source: BdoResourceMapFocusSource.manualGathering,
          ),
        );
        final link = find.byKey(
          const ValueKey('open-material-gathering-guide'),
        );
        await waitFor(link);
        (double, double, double) view() {
          final camera = tester
              .widget<BdoMapCanvas>(find.byType(BdoMapCanvas))
              .cameraController
              .camera;
          return (camera.center.x, camera.center.y, camera.zoom);
        }

        final originalView = view();
        await tester.tap(link);
        final guide = find.byKey(const ValueKey('spot-guide-map'));
        await waitFor(guide);
        final spot = find.byKey(const ValueKey('guide-tool-fluid'));
        await waitFor(spot);
        expect(tester.widget<SpotMap>(guide).selected?.id, 'imp-cave-wolves');
        expect(find.text('Wolf Blood'), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('guide-change-spot')));
        await waitFor(link);
        expect(tester.state(map), same(originalState));
        expect(view(), originalView);
        expect(controller.request?.materialName, 'Wolf Blood');

        Finder keyed(String key) => find.byKey(ValueKey(key));
        Future<void> search(String query, String result) async {
          await tester.tap(keyed('lantern-open'));
          final field = find.descendant(
            of: keyed('lantern-input'),
            matching: find.byType(TextField),
          );
          await waitFor(field);
          await tester.enterText(field, query);
          await tester.pump();
          await waitFor(keyed(result));
          await tester.ensureVisible(keyed(result));
          await tester.pump();
          await tester.tap(keyed(result));
          await tester.pump(const Duration(milliseconds: 450));
        }

        await search('Wolf Hide', 'lantern-action-Gathering guide');
        await waitFor(keyed('guide-tool-tanning'));
        expect(find.text('Wolf Hide'), findsWidgets);

        final prewarmed = tester.state(
          find.byType(FishCompanionView, skipOffstage: false),
        );
        for (final (name, id) in const [
          ('Koi', 820999),
          ('Albacore', 8322),
          ('Koi', 820999),
        ]) {
          await search(name, 'lantern-action-Fish Map');
          final fish = find.byType(FishCompanionView);
          await waitFor(fish);
          expect(tester.state(fish), same(prewarmed));
          // Widget tests do not create WebView2, so the latest request stays
          // pending until a native document can receive it.
          final request = tester.widget<FishCompanionView>(fish).page?.value;
          expect(
            request,
            isA<FishLookup>().having((f) => f.itemId, 'fish', id),
          );
        }
        expect(tester.takeException(), isNull);
      } finally {
        await cleanUp();
      }
    },
    skip: !const bool.fromEnvironment('BSL_ATELIER_TRIAL'),
  );
}
