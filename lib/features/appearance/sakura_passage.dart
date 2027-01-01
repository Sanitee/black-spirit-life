import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../visual/sakura_night_garden/sakura_motion.dart';
import '../../visual/sakura_night_garden/sakura_spec.dart';

/// A one-shot, seekable gust of the garden's own petals. The workspace owns
/// the clock and the old image, so this never captures input or ticks at rest.
class SakuraPassage {
  Future<void>? _warm;
  bool _disposed = false;
  SakuraPassageArt? _art;

  Future<void> warm() => _warm ??= _load();

  Future<void> _load() async {
    if (_disposed) return;
    try {
      final art = await SakuraPassageArt.load();
      if (_disposed) {
        art.dispose();
      } else {
        _art = art;
      }
    } catch (error) {
      // The reveal still works while the optional illustration is unavailable.
      debugPrint('Sakura transition artwork unavailable: $error');
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _art?.dispose();
    _art = null;
  }

  static double _ease(double u) {
    final x = u.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static Offset _tip(Size size, Rect card) => Offset(
    (card.left + card.width * .61).clamp(0, size.width),
    (card.top + card.height * .34).clamp(0, size.height),
  );

  // Let the upper bough turn into the wind first. A wider, slower gust
  // sweeps down behind it. Sampling the same flow keeps feather and clip
  // aligned when the user has scrolled the cards to a different position.
  static (double, double) _edges(double x, Size size, Offset tip, double t) {
    // Carry the translucent edge beyond the viewport too, otherwise a
    // ghost of the old title bar can stay behind at the top and bottom.
    final margin = (size.height * .10).clamp(42.0, 148.0);
    if (t >= .78) return (-margin, size.height + margin);
    final d = (x - tip.dx) / size.width;
    final travel = (x - tip.dx).abs() / math.max(size.width - tip.dx, tip.dx);
    final age = t - .171 - .249 * travel;
    if (age <= 0) return (tip.dy, tip.dy);
    final lift = .219 + .032 * math.sin(11 * d + .84);
    final drop = .316 + .039 * math.cos(10 * d + 1.2);
    return (
      tip.dy - (tip.dy + margin) * _ease(age / lift),
      tip.dy + (size.height - tip.dy + margin) * _ease(age / drop),
    );
  }

  /// Pixel coordinates shared with the host's feathered reveal.
  static (double, double) edges(double x, Size size, Rect card, double t) {
    if (size.isEmpty) return (0, 0);
    return _edges(x, size, _tip(size, card), t);
  }

  Path reveal(Size size, Rect card, double t) {
    final path = Path();
    if (size.isEmpty || t <= .171) return path;
    if (t >= .78) return path..addRect((Offset.zero & size).inflate(2));
    final tip = _tip(size, card);
    final extent = math.max(tip.dx, size.width - tip.dx) * (t - .171) / .249;
    final left = math.max(-2.0, tip.dx - extent);
    final right = math.min(size.width + 2, tip.dx + extent);
    final count = math.max(2, ((right - left) * 64 / size.width).ceil());
    final step = (right - left) / count;
    final samples = List.generate(
      count + 1,
      (i) => _edges(left + i * step, size, tip, t),
    );
    path.moveTo(left, samples.first.$1);
    for (int i = 1; i <= count; i++) {
      final a = samples[i - 1].$1, b = samples[i].$1;
      final x = left + i * step;
      path.quadraticBezierTo(x - step, a, x - step / 2, (a + b) / 2);
    }
    path.lineTo(right, samples.last.$1);
    path.lineTo(right, samples.last.$2);
    for (int i = count - 1; i >= 0; i--) {
      final a = samples[i + 1].$2, b = samples[i].$2;
      final x = left + i * step;
      path.quadraticBezierTo(x + step, a, x + step / 2, (a + b) / 2);
    }
    return path
      ..lineTo(left, samples.first.$2)
      ..close();
  }

  static void _wash(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double alpha, {
    bool dark = false,
  }) {
    if (alpha <= .001) return;
    final glow = ui.Gradient.radial(
      center,
      radius,
      [
        color.withValues(alpha: alpha),
        color.withValues(alpha: alpha * (dark ? .83 : .44)),
        color.withValues(alpha: 0),
      ],
      const [0, .45, 1],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = glow
        ..blendMode = dark ? BlendMode.srcOver : BlendMode.plus,
    );
    glow.dispose();
  }

  // A soft pool of night falls over the miniature. Preserve the preview
  // under the branch, without a rectangle or a visible clipping boundary.
  static void _garden(
    Canvas canvas,
    SakuraPassageArt art,
    Rect card,
    double t,
  ) {
    final alpha = _ease(t / .106) * _ease((.776 - t) / .296);
    canvas.save();
    canvas.translate(card.left, card.top);
    canvas.scale(card.width / 420, card.height / 263);
    final night = _ease(t / .224) * _ease((.779 - t) / .278);
    // Keep the fading shade above the caption even on a short card.
    canvas.save();
    canvas.translate(183, 125);
    canvas.scale(1, .54);
    _wash(
      canvas,
      Offset.zero,
      257,
      SakuraNightGardenSpec.canvasDeep,
      .97 * night,
      dark: true,
    );
    _wash(
      canvas,
      const Offset(13, 0),
      219,
      SakuraNightGardenSpec.rosewood,
      .39 * night,
    );
    canvas.restore();
    final light = night * (.48 + .52 * _ease((.57 - t) / .32));
    final sky = Offset(229 + 110 * _ease(t / .69), 66 + 22 * math.sin(7 * t));
    _wash(canvas, sky, 140, SakuraNightGardenSpec.dustySakura, .27 * light);
    _wash(canvas, sky, 74, SakuraNightGardenSpec.warmIvory, .17 * light);
    art.branch(canvas, t, alpha);
    for (int i = 0; i < 14; i++) {
      final pos = art.bud(i);
      final delay = .077 + .125 * ((263 - pos.dy) / 263);
      final bud =
          alpha * _ease((t - delay) / .105) * _ease((delay + .33 - t) / .19);
      _wash(canvas, pos, 37, SakuraNightGardenSpec.dustySakura, .142 * bud);
      _wash(canvas, pos, 15, SakuraNightGardenSpec.warmIvory, .135 * bud);
    }
    canvas.restore();
  }

  // Heavier petals lag behind the crest. Their slower fall and smaller
  // sideways movement provide depth after the gust has passed the edge.
  static void _fall(
    Canvas c,
    SakuraPassageArt art,
    Size size,
    Rect card,
    double t,
    double scale,
  ) {
    final origin = _tip(size, card);
    for (int i = 0; i < 28; i++) {
      final depth = (i * .382966 + .16) % 1;
      final phase = i * 2.675;
      final start = size.width * ((i * .75487766 + .11) % 1);
      final arrival = (start - origin.dx).abs() / size.width;
      final u =
          (t - .226 - .21 * arrival - .206 * ((i * .3417) % 1)) /
          (.891 - .164 * depth);
      if (u <= 0 || u >= 1) continue;
      final phaseX = phase + u * 6.37;
      final dx =
          .114 * u + .037 * math.sin(phaseX) + .013 * math.cos(1.7 * phaseX);
      final dy =
          -.037 +
          .083 * math.cos(phase) +
          (.84 + .18 * depth) * u +
          .09 * u * u +
          .028 * math.sin(phaseX * 1.72);
      final pt = Offset(start + size.width * dx, size.height * dy);
      final alpha =
          _ease(u / .134) * _ease((1 - u) / .20) * _ease((1 - t) / .151);
      art.petal(
        c,
        i + 61,
        u * 2.07,
        pt,
        (12 + 21 * depth) * scale,
        alpha * (.42 + .37 * depth),
      );
    }
  }

  // The lens catches a few petals passing very close to the glass. They
  // sweep by in soft focus at different distances from the UI.
  static void _foreground(
    Canvas c,
    SakuraPassageArt art,
    Size size,
    double t,
    double scale,
  ) {
    for (int i = 0; i < 6; i++) {
      final phase = i * 2.39996;
      final release = .298 + .067 * i + .033 * math.sin(phase);
      final u = (t - release) / (.537 + .082 * math.sin(phase));
      if (u <= 0 || u >= 1) continue;
      final left = (i * .618034 + .218) % 1;
      final x = left + .286 * u - .172 + .079 * math.sin(u * 7.59 + phase);
      final y =
          -.094 + .773 * u + .281 * u * u + .093 * math.cos(phase - 6.42 * u);
      final point = Offset(size.width * x, size.height * y);
      final alpha =
          _ease(u / .323) * _ease((1 - u) / .24) * _ease((1 - t) / .16);
      final width =
          scale *
          (75 + 23 * math.cos(phase)) *
          (.68 + .59 * u + .16 * math.sin(u * 7.4 + phase));
      art.petal(
        c,
        i,
        2.48 * u,
        point,
        width,
        alpha * (.25 + .29 * _ease((x - .09) / .16)),
        near: true,
        wind: .77 * u,
      );
    }
    art.flush(c, near: true);
  }

  void paint(Canvas canvas, Size size, Rect card, double t) {
    final art = _art;
    if (art == null || size.isEmpty || card.isEmpty || t <= 0 || t >= 1) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (t < .78) _garden(canvas, art, card, t);
    if (t > .12) {
      final scale = math
          .min(size.width / 1580, size.height / 980)
          .clamp(.76, 1.7);
      _fall(canvas, art, size, card, t, scale);
      art.drift(canvas, size, card, t, scale);
      art.flush(canvas);
      _foreground(canvas, art, size, t, scale);
    }
    canvas.restore();
  }
}
