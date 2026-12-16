import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/visual/water/water_scenery.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final theme in WaterThemes.all) {
    testWidgets('${theme.id} moves in both areas and holds when paused', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1260, 848);
      addTearDown(tester.view.reset);
      final keys = [GlobalKey(), GlobalKey()];

      Widget scene({bool paused = false, bool reduced = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              for (var i = 0; i < 2; i++)
                SizedBox(
                  width: i == 0 ? 214 : 1046,
                  height: 848,
                  child: RepaintBoundary(
                    key: keys[i],
                    child: WaterScenery(
                      spec: theme,
                      rail: i == 0,
                      paused: paused,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

      Future<Uint8List> capture(int index, int frame) async {
        final boundary =
            keys[index].currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final pixels = await tester.runAsync(() async {
          final image = await boundary.toImage();
          final buffer = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          image.dispose();
          final bytes = buffer.buffer.asUint8List();
          const dir = String.fromEnvironment('WATER_FRAMES');
          if (dir.isNotEmpty) {
            await File(
              '$dir/${theme.id}-$index-$frame.png',
            ).writeAsBytes(bytes);
          }
          return bytes;
        });
        return pixels!;
      }

      await tester.pumpWidget(scene());
      final art = find.descendant(
        of: find.byType(WaterScenery),
        matching: find.byType(CustomPaint),
      );
      for (var i = 0; i < 200 && art.evaluate().length < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(art, findsNWidgets(2));
      final initial = [for (var i = 0; i < 2; i++) await capture(i, 0)];
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pumpWidget(scene(paused: true));
      final paused = [for (var i = 0; i < 2; i++) await capture(i, 1)];
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 2; i++) {
        expect(listEquals(initial[i], paused[i]), isFalse);
        expect(listEquals(paused[i], await capture(i, 2)), isTrue);
      }
      await tester.pumpWidget(scene());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(scene(reduced: true));
      expect(art, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }
}
