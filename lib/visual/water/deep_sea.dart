part of 'water_scenery.dart';

const _coral = (0xfff3dc, 0xffb09d, 0xee689a, 0x84205c);
const _lilac = (0xffe6ff, 0xdeaeff, 0xaf8fff, 0x6641ad);
const _aqua = (0xd9faff, 0x92fefa, 0x6097ff, 0x21599e);
const _moon = (0xcbffff, 0x72e9fe, 0x679fff, 0x143479);
typedef _Silk = (int, int, int, int);
typedef _Pose = ({Offset p, double tilt, BellBeat beat});

typedef _Wake = ({
  double dx,
  double dy,
  double opening,
  double arc,
  double taper,
});

extension _DeepSea on _WaterPainter {
  void _sea(Canvas c) {
    // Surface light fans out before it reaches the floor.
    for (var i = 0; i < 8; i++) {
      final x = width * (.12 + .85 * (i * .38291 % 1));
      final h = 260.0 + (137 * i) % 400;
      final r = 11.0 + ((i + 1) * 17) % 29;
      final shift = (x / width - .62) * h + 32 * math.sin(t * .21 + i);
      final shader = ui.Gradient.linear(Offset(x, 0), Offset(x, h), [
        _fade(0x9eeaff, (.069 + .048 * math.sin(i + t * .42)) * strength),
        const Color(0x0026baff),
      ]);
      c.drawPath(
        Path()
          ..moveTo(x - 9, 0)
          ..lineTo(x + r, 0)
          ..lineTo(x + shift + r * 2, h)
          ..lineTo(x + shift, h)
          ..close(),
        Paint()..shader = shader,
      );
      shader.dispose();
    }
    if (!rail) {
      final shoal = Paint()..color = const Color(0xa8011939);
      final fry = Path()
        ..moveTo(-3, 0)
        ..quadraticBezierTo(2, -4, 7, 0)
        ..quadraticBezierTo(2, 4, -3, 0)
        ..lineTo(-7, 3)
        ..lineTo(-6, 0)
        ..lineTo(-7, -3)
        ..close();
      for (var i = 1; i <= 76; i++) {
        final x = (i * .618034 % 1 - .5) * 248;
        final y = (i * i * .16731 % 1 - .5) * 64;
        final size = .26 + i * .279 % 1.06;
        c.save();
        c.translate(
          (494 + x + t * 4.8 * size + 8 * motion.drift(90 + i, t * .13)) %
                  (width + 80) -
              40,
          331 +
              y * (1.4 + math.sin(x * .012)) -
              .32 * x +
              motion.drift(274 + i, t * .21) * 9 +
              motion.drift(212, t * .044) * 30,
        );
        c.rotate(-.21 + .31 * motion.drift(274 + i, t * .21 + .45));
        c.scale(size);
        c.drawPath(fry, shoal);
        c.restore();
      }
    }
    if (rail) {
      _lane(c, 150, 502, 13, 310, 4, 5.6, .34, 31, _aqua);
      _lane(c, 62, 688, 24, 247, 5, 6.3, .65, 163, _lilac);
      _lane(c, 102, 564, 53, 191, 7, 10, 1, 14, null);
    } else {
      // Leave space between the swimmers behind the Planner columns.
      _lane(c, 244, 456, 66, 580, 3, 7.2, .51, 33, _lilac);
      _lane(c, 555, 585, 42, 525, 3, 7.6, .51, 381, null);
      _lane(c, 910, 256, 21, 456, 3, 6.3, .61, 45, _aqua);
      _lane(c, 798, 114, 56, 420, 4, 11.2, 1, 39, _coral);
    }

    final brush = Paint();
    for (var i = 1; i <= (rail ? 96 : 221); i++) {
      final r = .14 + (i * .73971 % 1) * 1.68;
      final p = i * .9876;
      final point = Offset(
        width * (i * .618034 % 1) + 12 * math.sin(p + t * .19),
        (i * i * 31.871 - t * (.86 + 1.78 * r)) % _height,
      );
      final light = (.56 + .32 * math.sin(p + t * .45)) * strength;
      if (r > 1.47) {
        brush.color = _fade(0x52dfff, light * .14);
        c.drawCircle(point, r * 2.7, brush);
      }
      brush.color = _fade(0xbeeeff, light * .84);
      c.drawCircle(point, r * .8, brush);
    }
  }

  /// A lane wraps offscreen. Each bell follows its own drifting current,
  /// rolling into the turn as it rises, fading into the reef at depth.
  void _lane(
    Canvas c,
    double x,
    double y,
    double radius,
    double spacing,
    int count,
    double pace,
    double opacity,
    int key,
    _Silk? tint,
  ) {
    final coral = tint == _coral;
    for (var j = 0; j < count; j++) {
      final id = key + 819 * j;
      final rate = .32 + .065 * motion.sample(id, 141);
      final start = y + spacing * j;
      final zero = motion.beat(id, 0).travel;
      final sweep = rail ? 33.0 : (coral ? 82.0 : 55.0);
      _Pose pose(double at) {
        final beat = motion.beat(id, at);
        final rise = pace * (beat.travel - zero) / rate;
        final cy = (start - rise + 310) % (spacing * count) - 310;
        final turn =
            (j == 0 ? (rail ? -.49 : .34) : j * 3.84) +
            (cy - y) * (rail ? .014 : .0096);
        final cx =
            x +
            sweep * math.sin(turn) +
            (rail ? 16 : 37) * motion.drift(id + 2, at * .098) +
            (rail ? 5 : 21) * motion.drift(id + 1, at * .192);
        final tilt =
            math.atan(-sweep * (rail ? .014 : .0096) * math.cos(turn)) +
            .18 * motion.drift(id + 4, at * .16);
        return (p: Offset(cx, cy), tilt: tilt, beat: beat);
      }

      final now = pose(t);
      final cy = now.p.dy;
      final size =
          radius *
          (j == 0 ? 1 : .91 + .14 * motion.drift(id, 0)) *
          (1 + .07 * motion.drift(id, t * .091));
      var alpha =
          opacity *
          _ease((871 - cy) / 125) *
          _ease((cy + 4 * size) / (3.9 * size));
      if (rail) alpha *= _ease((cy - 346) / 160);
      if (coral) alpha *= 1 - .62 * _ease((cy - 154) / 410);
      if (alpha < .014 || cy > _height + size * 1.35) continue;
      _jelly(
        c,
        id,
        pose,
        now,
        size,
        alpha,
        coral && j % 3 == 2 ? _lilac : tint ?? _moon,
      );
    }
  }

  void _moonJelly(Canvas c) {
    const id = 243;
    double current(double at) =>
        43 * motion.drift(31, at * .104) + 13 * motion.drift(44, at * .236);

    _Pose pose(double at) {
      final beat = motion.beat(id, at);
      // A slow opposing current keeps the animal in the loading bay. Lean
      // into the next turn and let the power stroke carry it along that axis.
      final lean =
          .30 * math.atan((current(at + 1.45) - current(at - .85)) / 18) +
          .085 * motion.drift(14, at * .199);
      final stroke = 61 * (beat.travel - beat.phase);
      final x = 256 + current(at) + stroke * math.sin(lean);
      final y = 176 + 21 * motion.drift(17, at * .14) - stroke * math.cos(lean);
      return (p: Offset(x, y), tilt: lean, beat: beat);
    }

    _jelly(c, id, pose, pose(t), 94, 1, _moon);
  }

  void _jelly(
    Canvas c,
    int id,
    _Pose Function(double) pose,
    _Pose now,
    double r,
    double alpha,
    _Silk silk,
  ) {
    final bell = JellyBell(
      now.beat.squeeze,
      motion.squeezeAt(id, t - .185),
      .213 + .073 * motion.drift(id + 21, t * .16),
      motion.drift(id + 41, t * .125) * .49 + math.sin(t * .46 + id) * .11,
    );
    final art = _JellyArt(this, c, id, r, alpha, silk, bell);
    c.save();
    c.translate(now.p.dx, now.p.dy);
    c.rotate(now.tilt);
    c.scale(r);
    _halo(c, Offset.zero, 1.77, silk.$3, alpha * .31);
    _halo(c, Offset(0, bell.base + .16), .97, silk.$2, alpha * .14);
    art.paint(now, pose);
    c.restore();
  }
}

/// One translucent animal, painted from the far edge of the bell forward.
/// All paths use bell radii so even the small sidebar animals keep their shape.
class _JellyArt {
  _JellyArt(
    this.scene,
    this.c,
    this.id,
    this.r,
    this.alpha,
    _Silk silk,
    this.bell,
  ) : milk = silk.$1,
      base = silk.$2,
      blue = silk.$3,
      shadow = silk.$4;

  final _WaterPainter scene;
  final Canvas c;
  final int id, milk, base, blue, shadow;
  final double r, alpha;
  final JellyBell bell;
  final brush = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  double get t => scene.t;
  bool get distant => r < 29;
  Color tint(int rgb, double opacity) => _fade(rgb, opacity * alpha);

  void stroke(Path path, int rgb, double opacity, double width) {
    brush
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = tint(rgb, opacity);
    c.drawPath(path, brush);
  }

  void wash(Path path, ui.Gradient shader) {
    brush
      ..style = PaintingStyle.fill
      ..color = const Color(0xffffffff)
      ..shader = shader;
    c.drawPath(path, brush);
    brush.shader = null;
    shader.dispose();
  }

  Path rim({required bool far}) {
    final steps = distant ? 30 : 96;
    final start = far ? math.pi : 0.0;
    return Path()..addPolygon(
      List.generate(
        steps + 1,
        (i) => bell.surface(1, start + math.pi * i / steps),
        growable: false,
      ),
      false,
    );
  }

  void paint(_Pose now, _Pose Function(double) pose) {
    final front = rim(far: false);
    final back = rim(far: true);
    final cavity = Path.from(front)
      ..extendWithPath(back, Offset.zero)
      ..close();
    wash(
      cavity,
      ui.Gradient.radial(
        Offset(0, bell.base),
        bell.opening,
        [tint(shadow, .64), tint(blue, .4), tint(base, .33)],
        const [0, .74, 1],
      ),
    );
    stroke(back, base, .48, .013);
    final wake = trail(now, pose);
    threads(wake, far: true);
    arms(wake);
    threads(wake, far: false);
    dome(front);
  }

  // Sample once per depth for the whole animal. The tips remember where
  // the bell was, including the direction of its previous pulse.
  List<_Wake> trail(_Pose now, _Pose Function(double) pose) {
    final count = distant
        ? 16
        : r > 80
        ? 88
        : 56;
    final cs = math.cos(now.tilt);
    final sn = math.sin(now.tilt);
    return List.generate(count + 1, (i) {
      final f = i / count;
      final at = t - 2.45 * f;
      final old = i == 0 ? now : pose(at);
      final d = (old.p - now.p) / r;
      final side = d.dx * cs + d.dy * sn;
      final flow = scene.motion.drift(id + 38, at * .187);
      final past = JellyBell(
        old.beat.squeeze,
        scene.motion.squeezeAt(id, at - .185),
        bell.pitch,
        bell.roll,
      );
      return (
        dx: .58 * side + f * (.39 * flow + .78 * (now.tilt - old.tilt)),
        dy:
            .84 * (past.base - bell.base) +
            .09 * f * scene.motion.drift(id + 42, at * .24),
        // All strands and arms share the same samples along the wake.
        opening: past.opening,
        arc: .087 * math.sin(f * math.pi),
        taper: (1 - f) * (1.0 + .28 * math.sin(6.7 * f)) * _ease(f * 9 + .2),
      );
    }, growable: false);
  }

  void threads(List<_Wake> wake, {required bool far}) {
    final strands = distant ? 5 : 14;
    final shader = ui.Gradient.linear(
      Offset(0, bell.base),
      const Offset(0, 3.03),
      [tint(milk, far ? .43 : .76), tint(base, far ? .37 : .69), tint(blue, 0)],
      const [0, .39, 1],
    );
    brush
      ..style = PaintingStyle.stroke
      ..color = const Color(0xffffffff)
      ..shader = shader;
    // Send each complete strand to the renderer in one call. addPolygon
    // copies the points, so the next strand can reuse the same buffer.
    final points = List<Offset>.filled(wake.length, Offset.zero);
    for (var i = 0; i < strands; i++) {
      final k = far ? i : i + strands;
      final seed = scene.motion.sample(id, k + 212);
      final a = (far ? -1 : 1) * (i + .23 + .51 * seed) * math.pi / strands;
      final root = bell.surface(1, a);
      final radial = math.cos(a);
      final length = 1.05 + 1.45 * scene.motion.sample(id, k + 321);
      final wave = t * (.88 + seed * .31) + k * 2.4;
      points[0] = root;
      for (var j = 1; j < wake.length; j++) {
        final f = j / (wake.length - 1);
        final bend =
            math.sin(wave - 6.7 * f) + .36 * math.sin(12 * f + wave * 1.41);
        final x =
            radial * wake[j].opening * (1 - .24 * f) +
            wake[j].dx +
            f * ((seed - .5) * .49 + .19 * bend) +
            wake[j].arc * radial;
        points[j] = Offset(x, root.dy + length * f + wake[j].dy);
      }
      brush.strokeWidth = math.max(.35 / r, .0036 + .0036 * seed);
      c.drawPath(Path()..addPolygon(points, false), brush);
    }
    brush.shader = null;
    shader.dispose();
  }

  // The four oral arms have volume. Their frills twist at different
  // pitches around a quiet central fold and taper away with depth.
  void arms(List<_Wake> wake) {
    final n = wake.length - 1;
    for (final k in const [0, 3, 1, 2]) {
      final seed = scene.motion.sample(id, k + 53);
      final offset = (k - 1.5) * .124;
      final length = 1.57 + .62 * seed + .18 * math.sin(k * 3.9);
      final start = bell.base - .18 + .09 * math.cos(k * 2.8);
      final phase =
          t * (.77 + seed * .31) +
          k * 2.2 +
          scene.motion.drift(id + 74 + k, t * .23) * .65;
      final left = List<Offset>.filled(n + 1, Offset.zero);
      final right = List<Offset>.filled(n + 1, Offset.zero);
      final seam = List<Offset>.filled(n + 1, Offset.zero);
      for (var j = 0; j <= n; j++) {
        final f = j / n;
        final twist = phase - (12 + seed * 5) * f;
        final turn = twist * 2.35 + .9 * math.sin(phase - 9 * f);
        final taper = wake[j].taper;
        final cosTwist = math.cos(twist);
        final cosTurn = math.cos(turn);
        final sinTurn = math.sin(turn);
        final drift = .12 * math.sin(phase - f * 6.4) + .061 * cosTwist;
        final x =
            offset * (1 + .68 * f) +
            wake[j].dx * .81 +
            f * drift +
            .042 * math.sin(twist) +
            .014 * cosTurn;
        final y = start + length * f + wake[j].dy * .77;
        final span = (.096 + .028 * cosTwist) * taper;
        final fold = .46 * span * sinTurn;
        final fringe = .21 * span * math.sin(87 * f + 2.1 * cosTwist - phase);
        left[j] = Offset(x - span + fold + fringe, y + .016 * taper * sinTurn);
        right[j] = Offset(
          x + span + fold - .73 * fringe,
          y - .025 * taper * cosTurn,
        );
        seam[j] = Offset(x + span * math.sin(twist * 1.44), y);
      }
      final inner = Path()..addPolygon(seam, false);
      final face = Path()..addPolygon([...left, ...right.reversed], true);
      final origin = Offset(0, start);
      final tip = Offset(0, start + length);
      wash(
        face,
        ui.Gradient.linear(
          origin,
          tip,
          [
            tint(shadow, .6),
            tint(blue, .46),
            tint(base, .23),
            tint(blue, .015),
          ],
          const [0, .28, .71, 1],
        ),
      );
      if (!distant) {
        final pleat = Path()..addPolygon([...seam, ...right.reversed], true);
        wash(
          pleat,
          ui.Gradient.linear(
            origin,
            tip,
            [tint(base, .3), tint(milk, .38), tint(base, 0)],
            const [0, .38, 1],
          ),
        );
        stroke(Path()..addPolygon(left, false), base, .46, .009);
        final lace = Path();
        for (var j = 0; j < n; j++) {
          final p = Offset.lerp(
            left[j],
            seam[j],
            .36 + .26 * math.cos(53 * j / n + phase),
          )!;
          if (j == 0) {
            lace.moveTo(p.dx, p.dy);
          } else {
            lace.lineTo(p.dx, p.dy);
          }
        }
        stroke(lace, milk, .4, .005);
        stroke(Path()..addPolygon(right, false), milk, .45, .006);
      }
      stroke(inner, milk, .52, distant ? .022 : .008);
    }
  }

  void dome(Path front) {
    final w = bell.width;
    final y = bell.base;
    final apex = Offset(0, bell.top);
    final shell = Path()..moveTo(apex.dx, apex.dy);
    for (var i = 1; i <= 24; i++) {
      final p = bell.surface(i / 24, 0);
      shell.lineTo(p.dx, p.dy);
    }
    shell.extendWithPath(front, Offset.zero);
    for (var i = 24; i >= 0; i--) {
      final p = bell.surface(i / 24, math.pi);
      shell.lineTo(p.dx, p.dy);
    }
    shell.close();
    wash(
      shell,
      ui.Gradient.radial(
        Offset(0, y - .09),
        w,
        [tint(shadow, .29), tint(blue, .40), tint(base, .55), tint(milk, .8)],
        const [0, .65, .92, 1],
      ),
    );
    c.save();
    c.clipPath(shell);
    scene._halo(
      c,
      Offset(-.33 * w, bell.top + .045),
      .64 * w,
      milk,
      .94 * alpha,
    );
    scene._halo(c, Offset(.54 * w, y - .06), .5 * w, blue, .5 * alpha);
    scene._halo(c, Offset(0, y - .06), .42 * w, base, .54 * alpha);
    if (!distant) {
      // Off-axis reflected surface light picked up along the curved cap.
      c.save();
      c.translate((-.34 - .23 * math.sin(bell.roll)) * w, bell.top + .128);
      c.rotate(-.27);
      c.scale(1, .30);
      scene._halo(c, Offset.zero, .4 * w, milk, .84 * alpha);
      c.restore();
      canals();
      c.save();
      c.translate(.31 * w, y + .10);
      c.scale(1, .32);
      scene._halo(c, Offset.zero, .55 * w, base, .33 * alpha);
      c.restore();
    }
    c.restore();
    stroke(front, base, .14, .096);
    stroke(front, base, .34, .040);
    stroke(front, milk, .79, distant ? .028 : .012);
    stroke(shell, milk, .77, distant ? .023 : .009);
  }

  void canals() {
    final trunk = Path();
    final branch = Path();
    final flecks = Path();
    for (var i = 0; i < 16; i++) {
      final seed = scene.motion.sample(id, 411 + i);
      final a = (i + .4) * math.pi / 16;
      final angle = a + .032 * math.sin(3 * a + bell.roll);
      final fork = 8 + (seed * 6).floor();
      for (var j = 3; j <= 22; j++) {
        final f = j / 22;
        final phi =
            angle +
            .027 * math.sin(f * 9 + a * 11) +
            .012 * math.cos(f * 18 + i) +
            .10 * (1 - f) * bell.roll;
        final p = bell.surface(f, phi);
        if (j == 3) {
          trunk.moveTo(p.dx, p.dy);
        } else {
          trunk.lineTo(p.dx, p.dy);
        }
        if (j == fork) branch.moveTo(p.dx, p.dy);
        if (j > fork) {
          final q = bell.surface(f, phi + .10 * _ease((j - fork) / 7));
          branch.lineTo(q.dx, q.dy);
        }
        if (j > 9 && (i + j) % 4 == 0) {
          flecks.addOval(
            Rect.fromCircle(center: p, radius: .003 + .006 * seed),
          );
        }
      }
    }
    stroke(trunk, milk, .37, .006);
    stroke(branch, base, .38, .005);
    for (var j = 0; j < 104; j++) {
      final seed = scene.motion.sample(id, 512 + j);
      final p = bell.surface(.86 + .132 * seed, (j + .3) * math.pi / 104);
      flecks.addOval(Rect.fromCircle(center: p, radius: .003 + .009 * seed));
    }
    brush
      ..style = PaintingStyle.fill
      ..color = tint(milk, .68);
    c.drawPath(flecks, brush);
  }
}
