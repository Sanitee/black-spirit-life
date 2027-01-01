part of 'water_scenery.dart';

// Only the banks of the pond are fixed. Each fish lays a new trail
// through the water with fresh control points each time it passes.
List<Offset> _banks(List<(double, double)> points) => [
  for (final (x, y) in points) Offset(x, y),
];
final _railBanks = _banks([
  (46, 590),
  (42, 532),
  (88, 483),
  (149, 500),
  (175, 562),
  (153, 640),
  (147, 689),
  (104, 726),
  (42, 699),
  (38, 642),
]);
final _pondBanks = _banks([
  (624, 97),
  (660, 46),
  (720, 43),
  (782, 57),
  (842, 48),
  (905, 38),
  (961, 58),
  (986, 106),
  (935, 145),
  (856, 166),
  (778, 159),
  (702, 149),
  (646, 149),
]);
final _deepBanks = _banks([
  (76, 441),
  (208, 248),
  (501, 273),
  (633, 564),
  (337, 760),
  (92, 744),
]);
final _lilyBanks = List.generate(
  12,
  (i) => const Offset(256, 256) + Offset.fromDirection(_tau * i / 12, 146),
);
double _angle(double radians) => (radians + math.pi) % _tau - math.pi;

extension _KoiPond on _WaterPainter {
  void _pond(Canvas c) {
    final banks = rail ? _railBanks : _pondBanks;
    final interval = rail ? 5.8 : 5.0;
    final spread = rail ? 15.0 : 21.0;
    if (!rail) {
      _fish(
        c,
        'red',
        SwimTrail(motion, 3, _deepBanks, t, 17, .19, 65),
        1.08,
        .37,
      );
    }
    _fish(
      c,
      'red',
      SwimTrail(motion, 1, banks, t, interval, rail ? .103 : .23, spread),
      rail ? .91 : 1.03,
      .91,
    );
    _fish(
      c,
      'gold',
      SwimTrail(motion, 2, banks, t, interval, rail ? .6 : .73, spread),
      rail ? .71 : .8,
      .88,
    );
    layer(
      c,
      'light',
      alpha: rail ? .55 : .47,
      rect: Rect.fromLTWH(
        -31 + math.sin(t * .21) * 14,
        -30 + math.cos(t * .26) * 19,
        width + 60,
        _height + 50,
      ),
    );
    final fleck = Paint();
    for (var i = 1; i <= (rail ? 22 : 96); i++) {
      final x = width * (i * .618034 % 1) + math.sin(t * .18 + i) * 5;
      final y =
          (rail ? 432 : 0) +
          (rail ? 414 : 846) * (i * i * .07131 % 1) +
          math.cos(t * .23 + i) * 4;
      final warm = i % 5 == 1;
      fleck.color = warm ? const Color(0xbeffc079) : const Color(0x82aeecf0);
      c.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: warm ? 2.4 : 1.8,
          height: warm ? 5 : 1.8,
        ),
        fleck,
      );
    }
    layer(c, 'leaves');
    _rain(c);
  }

  void _fish(
    Canvas c,
    String skin,
    SwimTrail route,
    double size,
    double alpha,
  ) => PondKoi.paint(
    c,
    skin: texture(skin),
    fin: texture('fin'),
    size: size,
    alpha: alpha,
    head: route.head,
    heading: route.heading,
    power: route.power,
    strokes: route.stroke,
  );
}

/// One rig for the pond, loading emblem and the full-screen theme passage.
/// The heading is in radians at a distance behind the head in canvas units.
abstract final class PondKoi {
  static void paint(
    Canvas c, {
    required ui.Image skin,
    required ui.Image fin,
    required double size,
    double alpha = 1,
    bool castShadow = true,
    List<Offset>? centerline,
    double bank = 0,
    required Offset head,
    required double Function(double) heading,
    required double power,
    required double strokes,
  }) {
    final axis = heading(0);
    final turn = _angle(heading(-11 * size) - heading(22 * size));
    final bend = (turn.abs() * 1.6).clamp(0, 1);
    var spine = head + Offset.fromDirection(axis, 20 * size);

    // One textured strip per fish. Preserve a rigid skull while sending
    // a traveling wave towards the tail, easing it back in tight turns.
    const spacing = 3;
    const sections = 60;
    final columns = centerline == null ? 2 : _columns;
    final positions = Float32List((sections + 1) * columns * 2);
    final uv = Float32List(positions.length);
    late final (Offset, double) front;
    late final (Offset, double) rear;
    for (var j = 0; j <= sections; j++) {
      final double angle;
      if (centerline == null) {
        final u = j * spacing - 20;
        final trace = heading(size * math.max(0, u + spacing / 2));
        final along = axis + _angle(trace - axis) * _ease(u / 19);
        final wave = strokes - .033 * u - .000033 * u * u;
        final stroke =
            (.081 + .234 * power) * (1 - .24 * bend) * math.sin(wave) +
            .025 * math.sin(2 * wave + .8);
        angle = along + _ease((u - 12) / 121) * stroke;
      } else {
        // The close view provides the path used by its light and wake.
        // Smooth the normals across each joint of the body.
        assert(centerline.length == sections + 1);
        spine = centerline[j];
        angle =
            (centerline[math.max(0, j - 1)] -
                    centerline[math.min(sections, j + 1)])
                .direction;
      }
      final direction = Offset.fromDirection(angle, size);
      var normal = Offset(-direction.dy, direction.dx);
      if (centerline != null) {
        // The tail fan turns edge-on and flexes back with each stroke.
        final fold = _ease((j - 42) / 14);
        final edge = (.5 + .5 * math.cos(2 * strokes - 1.1)) * power;
        normal *= 1 - .08 * bank.abs() - .22 * fold * edge;
      }
      if (castShadow && j == 19) {
        final center = spine + const Offset(3, 9);
        final radius = size * 56;
        final shadow = ui.Gradient.radial(center, radius, const [
          Color(0x99001026),
          Color(0x00001026),
        ]);
        c.drawCircle(center, radius, Paint()..shader = shadow);
        shadow.dispose();
      }
      if (j == 21) front = (spine, angle);
      if (j == 35) rear = (spine, angle);
      for (var k = 0; k < columns; k++) {
        final x = k / (columns - 1);
        final width = x * 46 - 23;
        final index = (j * columns + k) * 2;
        positions[index] = spine.dx + normal.dx * width;
        positions[index + 1] = spine.dy + normal.dy * width;
        uv[index] = 66 + x * 92;
        uv[index + 1] = j * spacing * 2.0;
      }
      spine -= direction * spacing.toDouble();
    }
    // Let the skin cover the fin roots before water fades the whole fish.
    // The shadow stays on the pond. Opaque loading art needs no extra layer.
    if (alpha < 1) {
      // Include both fin pairs at full extension, even on a tight turn.
      final fins = Rect.fromCircle(
        center: front.$1,
        radius: 70 * size,
      ).expandToInclude(Rect.fromCircle(center: rear.$1, radius: 40 * size));
      var left = fins.left, top = fins.top;
      var right = fins.right, bottom = fins.bottom;
      for (var i = 0; i < positions.length; i += 2) {
        left = math.min(left, positions[i]);
        top = math.min(top, positions[i + 1]);
        right = math.max(right, positions[i]);
        bottom = math.max(bottom, positions[i + 1]);
      }
      c.saveLayer(
        Rect.fromLTRB(left, top, right, bottom),
        Paint()..color = _fade(0xffffff, alpha),
      );
    }
    if (centerline == null) {
      _fins(c, fin, front.$1, front.$2, size, false, power, strokes, turn);
      _fins(c, fin, rear.$1, rear.$2, size, true, power, strokes, turn);
    } else {
      _steer(c, fin, front, size, false, power, strokes, bank);
      _steer(c, fin, rear, size, true, power, strokes, bank);
    }
    _mesh(c, skin, positions, uv, indices: centerline == null ? null : _faces);
    if (alpha < 1) c.restore();
  }

  // Extra columns in the close view keep the two lobes of the caudal
  // fin from kinking along the diagonal of a single wide triangle.
  static const _columns = 7;
  static final _faces = Uint16List.fromList([
    for (int j = 0; j < 60; j++)
      for (int i = j * _columns; i < (j + 1) * _columns - 1; i++) ...[
        i,
        i + 1,
        i + _columns,
        i + 1,
        i + _columns + 1,
        i + _columns,
      ],
  ]);

  // Flexible fin rays. A turn opens the braking fin on the inside and
  // draws the opposite one back, with a delayed, lighter pelvic pair.
  static void _steer(
    Canvas c,
    ui.Image fin,
    (Offset, double) root,
    double size,
    bool rear,
    double power,
    double phase,
    double bank,
  ) {
    const count = 10;
    final points = Float32List((count + 1) * 4);
    final uv = Float32List(points.length);
    for (final flank in const [-1.0, 1.0]) {
      final steer = bank * flank * (rear ? .4 : 1);
      final beat = phase * .62 - (rear ? 1.4 : 0) + flank * .42;
      final open = .11 - .40 * power + .35 * steer + .16 * math.sin(beat);
      final span = rear ? .52 : 1.0;
      final flare = (.81 + .16 * math.sin(beat + .35) + .17 * steer).clamp(
        .53,
        1.15,
      );
      final curl = 7.5 * math.sin(beat - 2.2) - 7 * power;
      for (int j = 0; j <= count; j++) {
        final a = j / count;
        // Shear trailing rays after rotation rather than rotating each
        // ray through the next one when the foil closes.
        final sweep = curl * a * a;
        for (int k = 0; k < 2; k++) {
          final i = j * 4 + k * 2;
          final x = (42 * a - 7) * flare, y = 45 * k - 13.0;
          points[i] = span * x;
          points[i + 1] = span * (y - sweep);
          uv[i] = a * 84;
          uv[i + 1] = k * 90.0;
        }
      }
      c.save();
      c.translate(root.$1.dx, root.$1.dy);
      c.rotate(root.$2 + math.pi / 2);
      c.scale(size * flank, size);
      c.translate(rear ? 6 : 11, 0);
      c.rotate(-open);
      _mesh(c, fin, points, uv, alpha: .76 + .13 * steer);
      c.restore();
    }
  }

  static void _fins(
    Canvas c,
    ui.Image fin,
    Offset joint,
    double angle,
    double size,
    bool rear,
    double power,
    double strokes,
    double turn,
  ) {
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (final flank in const [1.0, -1.0]) {
      final beat = math.sin(strokes * .81 + .29 * flank - (rear ? 1.6 : 0));
      final open =
          flank * turn * .34 + beat * (.116 + .069 * (1 - power)) - .1 * power;
      final span = rear ? .58 : 1.0;
      c.save();
      c.translate(joint.dx, joint.dy);
      c.rotate(angle + math.pi / 2);
      c.scale(size * flank, size);
      c.translate(rear ? 5 : 10, 0);
      c.rotate(-open);
      c.scale(span * (.93 + .37 * open), span);
      c.drawImageRect(
        fin,
        const Rect.fromLTWH(0, 0, 84, 90),
        const Rect.fromLTWH(-7, -13, 42, 45),
        paint,
      );
      c.restore();
    }
  }
}

extension _KoiRain on _WaterPainter {
  void _rain(Canvas c) {
    final from = rail ? 386.0 : 0.0;
    final h = _height - from;
    final brush = Paint()..style = PaintingStyle.stroke;
    final clock = t * .87;
    for (var i = 0; i < (rail ? 48 : 224); i++) {
      final rate = .32 + .36 * (i * .718371 % 1);
      final z = .47 + 1.18 * (i * .127491 % 1);
      final now = clock * rate + i * i * .1378 % 1;
      final turn = now.floor(), u = now % 1;
      Offset impact(int n) => Offset(
        width * motion.sample(1000 + i, n),
        from + h * motion.sample(2000 + i, n),
      );
      final point = impact(turn);
      final k = math.pow((point.dy - from) / h, .66).toDouble();
      final stretch = (rail ? .51 : .16) + k * .13;
      final r = (.23 + 1.54 * k) * z * (2 + u * (14 - 4 * u));
      final bright = .4356 * (1 - u) * math.min(1, u * 7) * strength * z;
      final ellipse = Rect.fromCenter(
        center: point,
        width: 2 * r,
        height: 2 * r * stretch,
      );
      brush
        ..color = _fade(0x99e3ee, bright)
        ..strokeWidth = .48 + k * .53;
      c.drawOval(ellipse, brush);
      if (r > 6.67) {
        brush.color = _fade(0x84d5e0, bright * .59);
        c.drawArc(
          Rect.fromCenter(
            center: point,
            width: 1.2 * r,
            height: 1.2 * r * stretch,
          ),
          2.55,
          3.88,
          false,
          brush,
        );
      }
      final splash = u / (.152 * rate);
      if (splash < 1) {
        brush.color = _fade(0xc9f8ef, (1 - splash) * .54 * strength);
        c.drawArc(
          Rect.fromCenter(
            center: point,
            width: (2 + 3 * splash) * z,
            height: 1.2 + k,
          ),
          .06,
          2.9,
          false,
          brush,
        );
        if (z > 1.17) {
          c.drawCircle(
            point - Offset(splash, (2 + k) * 4 * splash * (1 - splash)),
            .42,
            brush,
          );
        }
      }
      final dt = (1 - u) / rate;
      if (dt > .28 || z < .87) continue;
      final distance = dt * (348 + 130 * z - 121 * dt);
      final drift = .086 + .025 * math.sin(i + clock * .48);
      final tip = impact(turn + 1) + Offset(drift * distance, -distance);
      brush
        ..strokeWidth = .35 + .21 * z
        ..color = _fade(
          0xbdeaff,
          strength * _ease((.28 - dt) / .13) * (.08 + .13 * z),
        );
      c.drawLine(tip, tip + Offset(drift, -1) * (7.6 + z * 2.7), brush);
    }
  }
}
