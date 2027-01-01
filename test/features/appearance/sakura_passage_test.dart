import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/features/appearance/sakura_passage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const card = ui.Rect.fromLTWH(260, 212, 420, 263);
  const window = ui.Size(1580, 980);
  const large = ui.Size(3840, 2160);
  ui.Picture frame(SakuraPassage scene, ui.Size size, double t) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    scene.paint(canvas, size, card, t);
    expect(canvas.getSaveCount(), 1);
    return recorder.endRecording();
  }

  test('the Sakura reveal reaches the edges and stays there at all sizes', () {
    final scene = SakuraPassage();
    addTearDown(scene.dispose);
    for (final size in [const ui.Size(1160, 820), window, large]) {
      expect(scene.reveal(size, card, 0).getBounds().isEmpty, isTrue);
      final samples = [
        for (int i = 1; i < 20; i++)
          for (int j = 1; j < 12; j++)
            ui.Offset(size.width * i / 20, size.height * j / 12),
      ];
      for (int i = 0; i <= 20; i++) {
        final x = size.width * i / 20;
        var (top, bottom) = SakuraPassage.edges(x, size, card, 0);
        expect(top, bottom);
        for (int time = 1; time <= 78; time++) {
          final next = SakuraPassage.edges(x, size, card, time / 100);
          expect(next.$1, lessThanOrEqualTo(top));
          expect(next.$2, greaterThanOrEqualTo(bottom));
          (top, bottom) = next;
        }
        expect(top, lessThan(0));
        expect(bottom, greaterThan(size.height));
      }
      final visible = <ui.Offset>{};
      for (int tick = 0; tick <= 39; tick++) {
        final path = scene.reveal(size, card, tick * .02);
        for (final point in samples) {
          if (path.contains(point)) {
            visible.add(point);
          } else if (visible.contains(point)) {
            fail('Point $point hidden again at tick $tick in $size');
          }
        }
      }
      expect(visible, hasLength(samples.length));
      final end = scene.reveal(size, card, .78);
      for (final point in [
        ui.Offset.zero,
        size.topRight(ui.Offset.zero),
        size.bottomLeft(ui.Offset.zero),
        size.bottomRight(ui.Offset.zero),
      ]) {
        expect(end.contains(point), isTrue);
      }
    }
  });

  test('the painted branch grows over the preview and replays exactly', () async {
    final scene = SakuraPassage();
    addTearDown(scene.dispose);
    await scene.warm();
    Future<Uint8List> pixels(double t) async {
      final picture = frame(scene, const ui.Size(1160, 820), t);
      final image = await picture.toImage(1160, 820);
      final data = await image.toByteData();
      image.dispose();
      picture.dispose();
      return Uint8List.sublistView(data!);
    }

    final start = await pixels(.111);
    // The corner of the original preview remains visible during the first flex.
    expect(start[(233 * 1160 + 271) * 4 + 3], lessThan(80));
    final first = await pixels(.43);
    await pixels(.913);
    await pixels(.167);
    expect(listEquals(first, await pixels(.43)), isTrue);
  });

  test(
    'airborne petals can be sampled after a seek or a missed frame',
    () async {
      final scene = SakuraPassage();
      addTearDown(scene.dispose);
      await scene.warm();
      // Seek straight into the part after the branch has faded. Every release
      // must use its recorded bud position, even without the preceding poses.
      Future<Uint8List> airborne() async {
        final picture = frame(scene, window, .807);
        final image = await picture.toImage(1580, 980);
        final data = await image.toByteData();
        image.dispose();
        picture.dispose();
        return Uint8List.sublistView(data!);
      }

      final skipped = await airborne();
      expect(skipped.any((v) => v > 0), isTrue);
      for (int tick = 0; tick < 100; tick++) {
        frame(scene, window, tick / 100).dispose();
      }
      expect(listEquals(skipped, await airborne()), isTrue);
    },
  );

  test('Sakura batches mesh draws, warms once and releases safely', () async {
    final scene = SakuraPassage();
    addTearDown(scene.dispose);
    final empty = frame(scene, window, 0);
    final blank = empty.approximateBytesUsed;
    empty.dispose();
    final first = scene.warm();
    expect(scene.warm(), same(first));
    await first;
    for (final time in [
      0.0,
      .07,
      .17,
      .265,
      .39,
      .45,
      .52,
      .62,
      .75,
      .80,
      1.0,
    ]) {
      final picture = frame(scene, large, time);
      if (time == 0 || time == 1) {
        expect(picture.approximateBytesUsed, blank);
      } else {
        expect(picture.approximateBytesUsed, greaterThan(blank));
      }
      if (time == .45) {
        final image = await picture.toImage(3840, 2160);
        final data = await image.toByteData();
        expect(data!.getUint8((360 * 3840 + 440) * 4 + 3), greaterThan(200));
        image.dispose();
      }
      picture.dispose();
    }
    scene.dispose();
    final after = frame(scene, window, .42);
    expect(after.approximateBytesUsed, blank);
    after.dispose();
    final cancelled = SakuraPassage();
    final loading = cancelled.warm();
    cancelled.dispose();
    await loading;
    final ended = frame(cancelled, window, .48);
    expect(ended.approximateBytesUsed, blank);
    ended.dispose();
  });
}
