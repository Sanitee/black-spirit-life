import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/features/appearance/theme_passages.dart';
import 'package:bdo_craft_planner_flutter/visual/illuminated_ledger/ledger_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/standard/standard_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const window = ui.Size(360, 216);
  const card = ui.Rect.fromLTWH(55, 55, 135, 85);
  const start = ui.Color(0xff872400);
  const end = ui.Color(0xff125897);
  Future<ui.Image> draw(void Function(ui.Canvas) paint) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    paint(canvas);
    expect(canvas.getSaveCount(), 1);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(window.width.toInt(), window.height.toInt());
    } finally {
      picture.dispose();
    }
  }

  Future<ui.Image> solid(ui.Color c) =>
      draw((canvas) => canvas.drawColor(c, ui.BlendMode.src));
  test(
    'water refracts during a passage and clears the entire canvas at the end',
    () async {
      final art = ThemePassages();
      addTearDown(art.dispose);
      await art.warm();
      final frame = await solid(start);
      addTearDown(frame.dispose);
      expect(art.surface(StandardSpec.defaultBackgroundId, frame), isNull);
      expect(art.surface(IlluminatedLedgerSpec.backgroundId, frame), isNull);
      for (final theme in [
        WaterThemes.koiRain,
        WaterThemes.stillwater,
        WaterThemes.blueBelow,
      ]) {
        final id = theme.id;
        final surface = art.surface(id, frame)!;
        addTearDown(surface.dispose);
        expect(surface.ready, isFalse);
        Future<int> changedPixels(double t) async {
          final image = await draw((canvas) {
            canvas.drawColor(end, ui.BlendMode.src);
            art.compose(canvas, id, window, card, t, frame, surface);
            art.paint(canvas, id, window, card, t, start, optics: surface);
          });
          try {
            final pixels = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int changed = 0;
            for (int i = 0; i < pixels.lengthInBytes; i += 4) {
              if (pixels.getUint32(i) != 0x125897ff) changed++;
            }
            return changed;
          } finally {
            image.dispose();
          }
        }

        // A missed incoming snapshot uses the painter without a shader.
        expect(await changedPixels(.23), greaterThan(100), reason: id);
        expect(await changedPixels(1), 0, reason: id);
        surface.attach(
          await solid(end),
          controls: const [
            ui.Rect.fromLTWH(12, 9, 180, 28),
            null,
            card,
            ui.Rect.fromLTWH(55, 164, 101, 21),
          ],
        );
        expect(surface.ready, isTrue);
        final frames = await changedPixels(.37);
        expect(frames, greaterThan(100), reason: id);
        expect(surface.hasOptics, isTrue, reason: id);
        expect(surface.submerged, theme != WaterThemes.stillwater, reason: id);
        await changedPixels(.64);
        expect(
          await changedPixels(.37),
          frames,
          reason: 'Seek back to the same water surface for $id',
        );
        expect(await changedPixels(1), 0, reason: id);
        expect(surface.submerged, isFalse, reason: id);
      }
    },
  );
}
