part of 'water_scenery.dart';

extension _WaterEmblemArt on _WaterPainter {
  void _halo(Canvas c, Offset center, double r, int rgb, double opacity) {
    final gradient = ui.Gradient.radial(
      center,
      r,
      [_fade(rgb, opacity), _fade(rgb, opacity * .4), _fade(rgb, 0)],
      const [0, .45, 1],
    );
    c.drawCircle(center, r, Paint()..shader = gradient);
    gradient.dispose();
  }

  void _emblem(Canvas c) {
    switch (id) {
      case 'stillwater':
        _pool(c);
      case 'blue-below':
        _moonJelly(c);
      case 'koi-rain':
        _halo(c, const Offset(256, 256), 225, 0x0d7b86, .26);
        final plant = Offset(
          247 + 4 * motion.drift(7, t * .14),
          261 + 4 * motion.drift(6, t * .2),
        );
        _plant(c, plant, .69, .69, t * .07, flower: true);
        _fish(
          c,
          'red',
          SwimTrail(motion, 1, _lilyBanks, t, 1.93, .079, 29),
          1.25,
          1,
        );
        _fish(
          c,
          'gold',
          SwimTrail(motion, 2, _lilyBanks, t, 1.93, .57, 25),
          1.1,
          1,
        );
        for (var i = 0; i < 5; i++) {
          final cycle = t / (4.7 + .26 * i) + i * .381;
          final n = cycle.floor();
          final point =
              const Offset(256, 256) +
              Offset.fromDirection(
                _tau * motion.sample(525 + i, n),
                45 + 115 * motion.sample(532 + i, n),
              );
          _ripple(c, point, cycle % 1, 47, .96, .53, i * 1.7);
        }
    }
    final floating = Paint();
    for (var i = 0; i < 42; i++) {
      final u =
          (t * (.049 + .062 * motion.sample(715, i)) + motion.sample(716, i)) %
          1;
      final r = .55 + 1.6 * motion.sample(717, i);
      final pos = Offset(
        84 + 344 * motion.sample(718, i) + math.sin(t * .51 + i) * 11,
        394 - u * 308 + 7 * math.sin(5 * u + i),
      );
      final glow =
          _ease((222 - (pos - const Offset(256, 256)).distance) / 65) *
          math.pow(math.sin(u * math.pi), 2);
      if (glow < .025) continue;
      floating.color = _fade(0x74d9ff, glow * .1);
      c.drawCircle(pos, r * 2.35, floating);
      floating.color = _fade(i % 7 == 0 ? 0xffdfa9 : 0xbbf6ff, glow * .77);
      c.drawCircle(pos, r, floating);
    }
  }

  void _plant(
    Canvas c,
    Offset pos,
    double x,
    double y,
    double angle, {
    bool flower = false,
  }) {
    c.save();
    c.translate(pos.dx, pos.dy);
    c.scale(x, y);
    c.rotate(angle);
    layer(c, 'pad', rect: const Rect.fromLTWH(-116, -110, 232, 220));
    c.restore();
    if (flower) {
      c.save();
      c.translate(pos.dx - 9, pos.dy - 17);
      c.rotate(.05 * math.sin(t * .39));
      layer(
        c,
        'flower',
        rect: Rect.fromLTWH(-98 * x, -89 * x, 196 * x, 190 * x),
      );
      c.restore();
    }
  }

  void _pool(Canvas c) {
    final n = (t / WaterDynamics.interval).floor();
    final water = surface;
    if (water != null) {
      final latest = t >= motion.drop(n).hit ? n : n - 1;
      water.setFloat(0, t);
      for (var i = 0; i < 2; i++) {
        final drop = motion.drop(latest - i);
        water
          ..setFloat(1 + 4 * i, drop.center.dx)
          ..setFloat(2 + 4 * i, drop.center.dy)
          ..setFloat(3 + 4 * i, t - drop.hit)
          ..setFloat(4 + 4 * i, drop.radius);
      }
      c.drawRect(
        const Rect.fromLTWH(25, 196, 454, 194),
        Paint()..shader = water,
      );
    } else {
      c.save();
      c.translate(252, 294);
      c.scale(1, .44);
      _halo(c, Offset.zero, 226, 0x1b8cba, .72);
      c.restore();
    }
    for (var i = n - 2; i <= n + 1; i++) {
      final drop = motion.drop(i);
      final dt = t - drop.hit;
      if (dt < -.42 || dt > 3.9) continue;
      _impact(c, drop, dt, i);
    }
    // Each floating leaf pitches only when the passing wave reaches it.
    double heave(double x, double y) {
      var dy = 0.0;
      for (var i = n - 1; i <= n + 1; i++) {
        final drop = motion.drop(i);
        final age = t - drop.hit;
        final d = Offset(
          x - drop.center.dx,
          2.81 * (y - drop.center.dy),
        ).distance;
        final lag = age * (137 - 13 * age) - d;
        if (lag > 0) {
          dy +=
              2.6 *
              math.sin(lag * .16) *
              math.exp(-.024 * lag) *
              _ease((3.9 - age) / 1.4);
        }
      }
      return dy;
    }

    final sway = motion.drift(85, t * .2);
    _plant(
      c,
      Offset(139 + 5 * sway, 321 + heave(139, 321) + 1.2 * math.sin(t)),
      .67,
      .24,
      .3 + sway * .1,
    );
    _plant(
      c,
      Offset(314 + 4 * sway, 344 + heave(314, 344) + 1.6 * math.cos(.85 * t)),
      .58,
      .22,
      4 + sway * .13,
    );
    _plant(
      c,
      Offset(376 + 4 * sway, 305 + heave(376, 305) + 1.6 * math.cos(.97 * t)),
      .77,
      .29,
      2 + sway * .12,
      flower: true,
    );
  }

  // A falling drop and its inverted reflection meet on the same frame.
  // Once it enters the pool the surface, not the incoming bead, rebounds.
  void _impact(
    Canvas c,
    Impact drop,
    double dt,
    int index, {
    double rippleOpacity = 1,
    bool optical = false,
  }) {
    final p = drop.center, r = drop.radius;
    final brush = Paint();
    if (dt < 0) {
      final point = drop.falling(dt);
      final alpha = _ease((dt + .42) / .10);
      final h = p.dy - point.dy;
      brush.color = _fade(0x061d40, .63 * math.exp(-h / 36));
      c.drawOval(
        Rect.fromCenter(center: p, width: 2.9 * r, height: .79 * r),
        brush,
      );
      if (h < 85) {
        c.save();
        c.translate(point.dx, p.dy + .55 * h);
        c.scale(1, -.55);
        _sphere(c, Offset.zero, r, .46 * _ease((85 - h) / 75));
        c.restore();
      }
      final shape = 1 + .026 * math.sin(33 * dt + index) * _ease(-dt / .15);
      c.save();
      c.translate(point.dx, point.dy);
      c.scale(shape, 1 / shape);
      _sphere(c, Offset.zero, r, alpha);
      c.restore();
      return;
    }
    final angle = motion.sample(69, index) * _tau;
    for (var j = 0; j < (surface == null ? 4 : 1); j++) {
      final u = (dt - .108 * j) / 3.48;
      if (u > 0 && u < 1) {
        _ripple(
          c,
          p,
          u,
          182 - j * 9,
          .355,
          rippleOpacity * (1 - .187 * j) * r / (surface == null ? 12 : 26),
          angle + j,
        );
      }
    }
    if (dt > .98) return;
    if (!optical && dt < .13) {
      final k = dt / .13;
      brush.color = _fade(0x031737, .86 * math.sin(math.pi * k));
      c.drawOval(
        Rect.fromCenter(
          center: p,
          width: 2 * r * (1 + 1.45 * k),
          height: r * (1.3 - k),
        ),
        brush,
      );
      if (dt < .034) {
        c.save();
        c.clipRect(Rect.fromLTWH(p.dx - r * 2, p.dy - 3 * r, 4 * r, 3.2 * r));
        _sphere(c, drop.falling(dt), r, 1);
        c.restore();
      }
    }
    if (!optical && dt < .245) {
      final u = dt / .245;
      final base = r * (.76 + 2.92 * math.sqrt(u)),
          height = r * 1.13 * 4 * u * (1 - u);
      for (final flank in [-1, 1]) {
        Offset edge(double a, double z) {
          final radial = base + height * .31 * z;
          return p +
              Offset(
                math.cos(a) * radial,
                flank * math.sin(a) * radial * .35 -
                    z *
                        height *
                        (1 +
                            .18 * math.sin(a * 15 + angle) +
                            .09 * math.cos(27 * a - angle)),
              );
        }

        final crest = Path(), sheet = Path();
        for (var i = 0; i <= 52; i++) {
          final q = edge(i * math.pi / 52, 1);
          if (i == 0) {
            sheet.moveTo(q.dx, q.dy);
            crest.moveTo(q.dx, q.dy);
          } else {
            sheet.lineTo(q.dx, q.dy);
            crest.lineTo(q.dx, q.dy);
          }
        }
        for (var i = 52; i >= 0; i--) {
          final q = edge(i * math.pi / 52, 0);
          sheet.lineTo(q.dx, q.dy);
        }
        final intensity = _ease(u * 7) * (1 - _ease((u - .45) / .55));
        brush
          ..style = PaintingStyle.fill
          ..color = _fade(0x65b4db, .48 * intensity);
        c.drawPath(sheet, brush);
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = _fade(0xd0ffff, .93 * intensity);
        c.drawPath(crest, brush);
      }
    }
    // A slender jet emerges as the cavity closes. Its tip pinches off
    // into a much smaller secondary drop before the column drains back.
    const launch = .094;
    final lift = 289 + r * 5, a = dt - launch;
    final pinch = Impact.flight(lift) * .285;
    if (!optical && a >= 0 && a < Impact.flight(lift)) {
      final z = Impact.height(lift, a);
      final drain = _ease((a - pinch) / .147);
      final h = z * (1 - drain),
          w = r * (1.08 - .49 * _ease(a / pinch) + .36 * drain);
      if (h > .2) {
        c.save();
        c.translate(p.dx, p.dy);
        c.skew(-.008 * drop.wind * drain, 0);
        final plume = Path()
          ..moveTo(-2.2 * r, 0)
          ..cubicTo(-.88 * r, -.082 * h, -.64 * w, -.36 * h, -.50 * w, -h)
          ..quadraticBezierTo(0, -h - w * .86, .5 * w, -h)
          ..cubicTo(.73 * w, -.32 * h, .87 * r, -.089 * h, 2.2 * r, 0)
          ..quadraticBezierTo(0, math.min(6.0, h * .22), -2.2 * r, 0);
        final sheen = ui.Gradient.linear(
          Offset(-w, 0),
          Offset(w, 0),
          const [
            Color(0x3165b6ec),
            Color(0xe3c7f7ff),
            Color(0xc51e79aa),
            Color(0xda082953),
            Color(0xb394eafa),
          ],
          const [0, .28, .45, .75, 1],
        );
        c.drawPath(plume, Paint()..shader = sheen);
        sheen.dispose();
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = _fade(0xcaeeff, .73 * _ease(h / 14));
        c.drawPath(plume, brush);
        c.restore();
      }
      _sphere(
        c,
        p + Offset(drop.wind * math.max(0.0, a - pinch), -z),
        r * (.71 - .26 * _ease(a / pinch)),
        _ease(a / .058),
      );
    }
    for (var j = 0; j < 10; j++) {
      final main = j == 0;
      final up = main ? lift : 112 + 149 * motion.sample(index + 94, j);
      final flight = Impact.flight(up);
      final age = main ? a : dt - .046;
      if (age <= 0) continue;
      final dir = angle + j * 2.401;
      final drift = main
          ? Offset(drop.wind * (1 - pinch / flight), 0)
          : Offset(math.cos(dir), .35 * math.sin(dir)) *
                (98 + 149 * motion.sample(index + 74, j));
      if (age < flight) {
        if (!main) {
          final q =
              p +
              Offset(math.cos(dir) * 2 * r, math.sin(dir) * .7 * r) +
              drift * age -
              Offset(0, Impact.height(up, age));
          _sphere(
            c,
            q,
            .96 + 1.67 * motion.sample(index + 105, j),
            .91 * _ease(age / .033),
          );
        }
      } else {
        final u = (age - flight) / (main ? .35 : .23);
        final origin = main
            ? p
            : p + Offset(math.cos(dir) * 2 * r, math.sin(dir) * .7 * r);
        if (u < 1) {
          _ripple(
            c,
            origin + drift * flight,
            u,
            main ? 31 : 12,
            .35,
            main ? .84 : .43,
            dir,
          );
        }
      }
    }
  }

  void _sphere(Canvas c, Offset p, double r, double opacity) {
    if (opacity <= 0) return;
    final rect = Rect.fromCircle(center: p, radius: r);
    final refraction = ui.Gradient.radial(
      p - Offset(.18 * r, .24 * r),
      r * 1.32,
      [
        _fade(0x122644, .79 * opacity),
        _fade(0x265d8b, .9 * opacity),
        _fade(0x66cbef, .89 * opacity),
        _fade(0xf0ffff, .98 * opacity),
        _fade(0x427b99, opacity),
      ],
      const [0, .43, .70, .87, 1],
    );
    final paint = Paint()..shader = refraction;
    c.drawCircle(p, r, paint);
    refraction.dispose();
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.65, r * .095)
      ..color = _fade(0xc2eeff, .93 * opacity);
    c.drawArc(rect, -3.35, 3.7, false, paint);
    paint
      ..style = PaintingStyle.fill
      ..color = _fade(0xffffff, .98 * opacity);
    c.drawOval(
      Rect.fromCenter(
        center: p - Offset(r * .32, r * .5),
        width: r * .52,
        height: r * .28,
      ),
      paint,
    );
    c.drawCircle(p + Offset(.29 * r, -.62 * r), r * .087, paint);
  }

  void _ripple(
    Canvas c,
    Offset p,
    double u,
    double radius,
    double aspect,
    double alpha,
    double phase,
  ) {
    final r = radius * u * (1.61 - .61 * u);
    final weight = alpha * _ease(17 * u) * math.pow(1 - u, 1.67);
    if (weight < .006 || r < .4) return;
    final rect = Rect.fromCenter(
      center: p,
      width: r * 2,
      height: r * 2 * aspect,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..color = _fade(0x041933, .63 * weight);
    c.drawOval(rect.shift(const Offset(0, 1.8)), paint);
    paint
      ..color = _fade(0x7dd5ff, .59 * weight)
      ..strokeWidth = 1.35;
    c.drawOval(rect, paint);
    for (var j = 0; j < (radius < 40 ? 5 : 21); j++) {
      final a = phase + j * 2.4 + .11 * u;
      paint
        ..strokeWidth = .85 + 1.35 * (.5 + .5 * math.cos(27 * u + j))
        ..color = _fade(
          0xd5fafc,
          weight * (.5 + .49 * math.sin(3 * a + u * 19)),
        );
      c.drawArc(
        rect.inflate(.96 * math.sin(j + u * 16)),
        a,
        .12 + .17 * math.sin(a) * math.sin(a),
        false,
        paint,
      );
    }
  }
}

/// Samples the existing water animations at the caller's frame. A passage
/// owns no ticker and never decodes a background for the foreground effect.
class WaterPassageArt {
  final _time = ValueNotifier<double>(0);
  late final _artist = _WaterPainter(
    'blue-below',
    false,
    1,
    _time,
    const {},
    const WaterDynamics(381),
    true,
    null,
  );

  void dispose() => _time.dispose();

  void impact(
    Canvas canvas,
    Offset center,
    double scale,
    double t, {
    bool optical = false,
  }) {
    final dt = 2.05 * (t - .205);
    if (optical && dt < 0) return;
    _time.value = dt;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    _artist._impact(
      canvas,
      const Impact(0, Offset.zero, 14, 14),
      dt,
      3,
      optical: optical,
      rippleOpacity: (optical ? .18 : 1) * smoothStep((1 - t) / .30),
    );
    canvas.restore();
  }

  /// Lift the bell on each power stroke. Earlier poses are sampled by the
  /// filament renderer so they turn into the current behind the bell.
  void jelly(
    Canvas canvas,
    Offset source,
    double radius,
    double t,
    double alpha,
  ) {
    const id = 243;
    final motion = _artist.motion;
    final time = _time.value = 3.8 * t + 5.2;
    final origin = motion.beat(id, 5.2).travel;
    _Pose pose(double at) {
      final beat = motion.beat(id, at);
      final distance = beat.travel - origin;
      final phase = (at - 5.2) * 1.27;
      final lean = .16 * math.cos(phase) - .22;
      final offset = Offset(
        .19 * math.sin(phase) - .29 * distance,
        -1.32 * distance,
      );
      return (p: source + offset * radius, tilt: lean, beat: beat);
    }

    _artist._jelly(canvas, id, pose, pose(time), radius, alpha, _moon);
  }
}
