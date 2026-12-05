import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_spirit_scene.dart';
import 'package:bdo_craft_planner_flutter/features/fishing/fish_map_workspace.dart';
import 'package:bdo_fishing_core/bdo_fishing_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the saved choice is restored when the application reopens', () async {
    final harness = await ApplicationTestHarness.create(
      saveStateFactory: (repository) => repository.save,
    );
    addTearDown(harness.dispose);
    final app = harness.bundle.controller;
    final repository = harness.bundle.stateRepository;
    for (final selection in [
      MarketLoadingSpirit.smoke,
      MarketLoadingSpirit.blossom,
    ]) {
      app.updateDocument(
        (document) => document.copyWith(marketLoadingSpirit: selection),
        immediate: true,
      );
      await app.flush();
      final reopened = await repository.load(harness.bundle.catalog);
      expect(reopened.state.marketLoadingSpirit, selection);
    }
  });

  for (final (name, width, height, count, ms) in [
    ('market-courier', 864, 480, 540, 20),
    ('market-smoke', 720, 400, 560, 25),
  ]) {
    test('$name plays its full loop and provides a still', () async {
      final codec = await ui.instantiateImageCodec(
        await File('assets/scenes/$name.webp').readAsBytes(),
      );
      addTearDown(codec.dispose);
      expect(codec.repetitionCount, -1);
      expect(codec.frameCount, count);
      Uint8List? first;
      for (var index = 0; index <= count; index++) {
        final frame = await codec.getNextFrame();
        try {
          expect(frame.duration.inMilliseconds, ms);
          if (index == 0 || index == count ~/ 2 || index == count) {
            final bytes = (await frame.image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!.buffer.asUint8List();
            if (index == 0) {
              first = bytes;
              expect(frame.image.width, width);
              expect(frame.image.height, height);
            } else {
              expect(listEquals(bytes, first), index == count);
            }
          }
        } finally {
          frame.image.dispose();
        }
      }
      final rest = await ui.instantiateImageCodec(
        await File('assets/scenes/$name-rest.webp').readAsBytes(),
      );
      addTearDown(rest.dispose);
      expect(rest.frameCount, 1);
      final frame = await rest.getNextFrame();
      expect(frame.image.width, width);
      expect(frame.image.height, height);
      frame.image.dispose();
    });
  }

  testWidgets('Fishing uses the current spirit on entry and while closing', (
    tester,
  ) async {
    final selection = ValueNotifier(MarketLoadingSpirit.blossom);
    final runtime = FishCompanionRuntimeHost.withStarter(
      (_) => throw StateError('Unexpected service launch'),
    );
    addTearDown(selection.dispose);
    addTearDown(runtime.shutdown);
    await tester.pumpWidget(
      MaterialApp(
        home: LoadingSpiritScope(
          selection: selection,
          child: FishMapWorkspace(runtimeHost: runtime),
        ),
      ),
    );
    expect(find.byKey(const Key('fish-companion-starting')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('assets/scenes/market-courier.webp')),
      findsOneWidget,
    );
    await runtime.freezeAndFlushForApplicationExit();
    await tester.pump();
    expect(find.byKey(const Key('fish-companion-closing')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('assets/scenes/market-courier.webp')),
      findsOneWidget,
    );
    selection.value = MarketLoadingSpirit.smoke;
    await tester.pump();
    expect(
      find.byKey(const ValueKey('assets/scenes/market-smoke.webp')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the scene fits small windows and follows reduced motion', (
    tester,
  ) async {
    Future<void> show(MarketLoadingSpirit spirit, bool still) =>
        tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Center(
              child: SizedBox(
                width: 320,
                child: FittedBox(child: MarketSpiritScene(spirit: spirit)),
              ),
            ),
          ),
        );
    Future<ui.Image> currentFrame() async {
      final raw = find.descendant(
        of: find.byType(MarketSpiritScene),
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        ),
      );
      for (var i = 0; i < 250 && raw.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      return tester.widget<RawImage>(raw).image!.clone();
    }

    for (final (spirit, still, file) in [
      (MarketLoadingSpirit.blossom, false, 'market-courier.webp'),
      (MarketLoadingSpirit.smoke, false, 'market-smoke.webp'),
      (MarketLoadingSpirit.smoke, true, 'market-smoke-rest.webp'),
      (MarketLoadingSpirit.blossom, true, 'market-courier-rest.webp'),
      (MarketLoadingSpirit.blossom, false, 'market-courier.webp'),
    ]) {
      await show(spirit, still);
      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, 'assets/scenes/$file');
      expect(image.excludeFromSemantics, isTrue);
      final stage = find.byKey(const ValueKey('market-spirit-stage'));
      final width = (tester.getTopRight(stage) - tester.getTopLeft(stage)).dx;
      expect(width, closeTo(320, .1));

      final first = await currentFrame();
      try {
        bool advanced = false;
        for (var i = 0; i < 10 && !advanced; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          final following = await currentFrame();
          advanced = !first.isCloneOf(following);
          following.dispose();
        }
        expect(advanced, !still);
      } finally {
        first.dispose();
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
