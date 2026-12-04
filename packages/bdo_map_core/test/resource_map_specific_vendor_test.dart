import 'dart:io';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BdoResourceMapDataset dataset;
  late Directory cache;
  late MockClient client;
  setUpAll(() async {
    dataset = await BdoResourceMapLoader.loadBundled();
    cache = await Directory.systemTemp.createTemp('bsl-specific-vendor-');
    client = MockClient((_) async => http.Response('', 404));
  });
  tearDownAll(() async {
    client.close();
    await cache.delete(recursive: true);
  });
  testWidgets(
    'specific seller opens directly, can change and safely rejects unrelated pins',
    (tester) async {
      final controller = BdoResourceMapController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(1200, 752));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: BdoResourceMap(
            dataset: dataset,
            cacheDirectory: cache,
            tileHttpClient: client,
            showSourceNotice: false,
            controller: controller,
          ),
        ),
      );
      void focus(String? id) => controller.focus(
        BdoResourceMapFocusRequest(
          materialName: 'Mystical Parchment',
          source: BdoResourceMapFocusSource.npcVendors,
          vendorId: id,
        ),
      );
      focus('npc:45540:1:location:0');
      await tester.pumpAndSettle();
      expect(find.text('Talishia'), findsWidgets);
      expect(
        find.byKey(const ValueKey('resource-map-atlas-dock')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      focus('npc:40005:1:location:0');
      await tester.pumpAndSettle();
      expect(find.text('Sealus'), findsWidgets);
      expect(tester.takeException(), isNull);
      focus('npc:not-a-seller');
      await tester.pumpAndSettle();
      expect(find.text('npc:not-a-seller'), findsNothing);
      expect(tester.takeException(), isNull);
      focus(null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
