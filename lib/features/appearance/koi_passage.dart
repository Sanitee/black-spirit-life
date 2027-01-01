import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../visual/water/water_scenery.dart';

const _tau = 2 * math.pi;

double _ease(double value) {
  final t = value.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// One upward swim. The scene owns the clock, capture and pointer handling.
/// Both sides of the wake follow the same track as the pond's articulated koi.
class KoiPassage {
  Future<void>? _pending;
  ui.Image? _skin, _fin;
  bool _disposed = false;

  Future<void> warm() => _pending ??= _load();

  static Future<ui.Image> _decode(String name) async {
    final bytes = await rootBundle.load('assets/water/koi-$name.png');
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(bytes));
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        return await _relief(image, fin: name == 'fin');
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<void> _load() async {
    if (_disposed) return;
    try {
      final images = await Future.wait([
        _decode('red'),
        _decode('fin'),
      ], cleanUp: (image) => image.dispose());
      if (_disposed) {
        for (final image in images) {
          image.dispose();
        }
        return;
      }
      _skin = images.first;
      _fin = images.last;
    } catch (error) {
      // The wake alone still reveals the new theme if artwork is unavailable.
      assert(() {
        debugPrint('Koi passage artwork unavailable: $error');
        return true;
      }());
    }
  }

  void dispose() {
    _disposed = true;
    _skin?.dispose();
    _fin?.dispose();
    _skin = _fin = null;
  }

  _Swim? _frame;
  _Swim _at(Size size, Rect card, double t) {
    final frame = _frame;
    if (frame != null &&
        frame.t == t &&
        frame.size == size &&
        frame.card == card) {
      return frame;
    }
    return _frame = _Swim(size, card, t);
  }

  /// World-space positions of the nose, body and forked tail. The optical
  /// pass and the painted animal sample the same pose, even after a seek.
  ({Offset head, Offset mid, Offset tail, double length}) pose(
    Size size,
    Rect card,
    double t,
  ) {
    if (size.isEmpty) {
      return (
        head: Offset.zero,
        mid: Offset.zero,
        tail: Offset.zero,
        length: 0.0,
      );
    }
    final swim = _at(size, card, t);
    return (
      head: swim.spine[3],
      mid: swim.spine[29],
      tail: swim.spine[56],
      length: swim.length * (53 / 60),
    );
  }

  /// Kick is signed (positive towards the fish's right). Depth increases
  /// below the surface. Both values use the same normalized clock as pose.
  ({Offset shoulder, Offset peduncle, double kick, double depth}) details(
    Size size,
    Rect card,
    double t,
  ) {
    if (size.isEmpty) {
      return (
        shoulder: Offset.zero,
        peduncle: Offset.zero,
        kick: 0.0,
        depth: 0.0,
      );
    }
    final swim = _at(size, card, t);
    return (
      shoulder: swim.spine[21],
      peduncle: swim.spine[45],
      kick: swim.kick,
      depth: swim.depth,
    );
  }

  Path reveal(Size size, Rect card, double t) {
    if (t <= 0 || size.isEmpty) return Path();
    if (t >= .78) return Path()..addRect(Offset.zero & size);
    return _at(size, card, t).front()..close();
  }

  void paint(Canvas canvas, Size size, Rect card, double t) {
    if (_disposed || t <= 0 || t >= 1 || size.isEmpty) return;
    final skin = _skin, fin = _fin;
    if (skin == null || fin == null) return;
    final swim = _at(size, card, t);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    swim.draw(canvas, skin, fin);
    canvas.restore();
  }
}

class _Swim {
  _Swim(this.size, this.card, this.t);

  final Size size;
  final Rect card;
  final double t;
  late final length = math.min(490.0, size.shortestSide * .362);
  late final unit = length / 300;
  late final h = size.height;
  late final w = size.width;
  late final side = card.center.dx < w / 2 ? -1.0 : 1.0;
  late final offset = (card.center.dx - w / 2).clamp(
    -length * 1.15,
    length * 1.15,
  );
  // Timed half-strokes. Alternate thrust and coast: the tail flexes
  // first, then the fish gains speed and holds it through the recovery.
  late final beat = (t - .205) * _tau / .29;
  double _pulse(double center, double width) {
    final d = (t - center) / width;
    return math.exp(-d * d);
  }

  late final power =
      .20 +
      .67 * _pulse(.18, .108) +
      .47 * _pulse(.34, .083) +
      .76 * _pulse(.483, .082) +
      .13 * _pulse(.632, .10) +
      .76 * _pulse(.785, .087);
  late final kick = math.cos(beat) * power;
  late final depth =
      .68 -
      .53 * _pulse(.375, .245) +
      .16 * _pulse(.62, .094) -
      .22 * _pulse(.79, .132);
  late final travel =
      t +
      .029 * (_ease((t - .155) / .16) - t) +
      .022 * (_ease((t - .3) / .155) - t) +
      .033 * (_ease((t - .444) / .152) - t) +
      .033 * (_ease((t - .724) / .163) - t) +
      .024 * math.sin(_tau * t);
  late final y = h + .15 * length - (h + 1.31 * length) * travel;
  late final head = Offset(_x(y), y);
  late final spill = _ease((t - .42) / .36);
  late final bow = y - .116 * length - _ease((t - .56) / .22) * h * .65;

  double _x(double at) {
    final v = at / h;
    return w / 2 +
        offset * (v - .17) -
        side * length * .31 * math.sin(_tau * v - .5);
  }

  double _slope(double at) =>
      (offset - side * length * .31 * _tau * math.cos(_tau * at / h - .5)) / h;

  // Distances on the spine are arc lengths. A midpoint sample compensates
  // for the turn without constructing or walking a PathMetric for each fin.
  late final _dy = 1 / math.sqrt(1 + math.pow(_slope(y), 2));
  double heading(double back) {
    final slope = _slope(y + back * .5 * _dy);
    final at = y + back / math.sqrt(1 + slope * slope);
    return math.atan2(-1, -_slope(at));
  }

  late final bank = ((heading(-.09 * length) - heading(.20 * length)) * 1.78)
      .clamp(-1.0, 1.0);
  late final scale = length / 180;
  late final spine = _trace();

  // An almost rigid skull leads the turn. The shoulders counter the
  // tail impulse. A travelling wave grows towards the peduncle, then
  // the flexible caudal lobes trail it. Keep each link at constant length.
  List<Offset> _trace() {
    final axis = heading(0);
    final right = Offset.fromDirection(axis + math.pi / 2);
    final recoil = .011 * length * power * math.sin(beat - .78);
    final nose = head + right * recoil;
    final skull = axis + .078 * power * math.cos(beat - .78) + bank * .056;
    var p = nose + Offset.fromDirection(skull, 20 * scale);
    final points = <Offset>[p];
    for (var j = 0; j < 60; j++) {
      final u = (j - 2.5) / 53;
      final along =
          skull +
          (heading(scale * (3 * j - 18.5)) - skull) * _ease((u - .086) / .24);
      final returnStroke = _ease((u - .18) / .5);
      final sweep = _ease((u - .16) / .78);
      final flex = _ease((u - .76) / .26);
      final phase = beat - (u - .765) * 5.55 - flex * .42;
      final thrust = (.12 + .72 * power) * (1 - .24 * bank.abs());
      final stroke = (sweep + flex * .20) * thrust * math.sin(phase);
      final turn = bank * (.25 * returnStroke - .48 * flex);
      p -= Offset.fromDirection(along - stroke - turn, 3 * scale);
      points.add(p);
    }
    return points;
  }

  double _wing(double at, double d, double sign) {
    final wave =
        length *
        _ease(d / length) *
        (.024 * math.sin(14 * at / h + sign * .9) +
            .009 * math.sin(28 * at / h - sign * 2.8));
    final radius =
        .398 * math.sqrt(d * length) +
        d * .24 +
        wave +
        spill * w * 1.38 * _ease(d / (.59 * h));
    return _x(at) + sign * radius;
  }

  // The opening is a single simple contour. The rounded bow stays just
  // ahead of the nose. Older water spreads sideways, overtaking the top
  // corners before the koi's tail leaves the scene.
  Path front() {
    final path = Path();
    if (bow >= h) return path;
    const count = 40;
    final depth = h + 16 - bow;
    double previousX = 0, previousY = 0;
    for (final sign in const [-1.0, 1.0]) {
      for (var i = 0; i <= count; i++) {
        final u = sign < 0 ? 1 - i / count : i / count;
        final d = depth * u * u;
        final at = bow + d;
        final x = _wing(at, d, sign);
        if (sign < 0 && i == 0) {
          path.moveTo(x, at);
        } else if (sign > 0 && i == 0) {
          continue;
        } else {
          path.quadraticBezierTo(
            previousX,
            previousY,
            (x + previousX) / 2,
            (at + previousY) / 2,
          );
        }
        previousX = x;
        previousY = at;
      }
    }
    path.lineTo(previousX, previousY);
    return path;
  }

  void draw(Canvas c, ui.Image skin, ui.Image fin) {
    final near = _ease(t / .083) * _ease((1 - t) / .14);
    var bounds = Rect.fromPoints(spine.first, spine.last);
    for (final point in spine) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    bounds = bounds.inflate(69 * scale).intersect(Offset.zero & size);
    if (bounds.isEmpty) return;
    _shadow(c, depth, near);
    // Keep the entire fish on a single, tightly bounded plane so the water
    // tint crosses opaque scales and translucent fins without doubling.
    final glaze = Paint()
      ..color = Colors.white.withValues(alpha: (.997 - .054 * depth) * near)
      ..colorFilter = ColorFilter.matrix([
        1.16 - .25 * depth,
        0,
        0,
        0,
        2,
        .013,
        .985 - .11 * depth,
        .03,
        0,
        4 + 7 * depth,
        .018,
        .052,
        .91,
        0,
        10 + 9 * depth,
        0,
        0,
        0,
        1,
        0,
      ]);
    c.saveLayer(bounds, glaze);
    PondKoi.paint(
      c,
      skin: skin,
      fin: fin,
      size: scale,
      castShadow: false,
      centerline: spine,
      bank: bank,
      head: head,
      heading: heading,
      power: power,
      strokes: beat,
    );
    _dorsal(c);
    _refractedLight(c);
    c.restore();
  }

  void _shadow(Canvas c, double depth, double alpha) {
    // Offset, soft silhouette on the bed below. The thin tail casts a much
    // lighter shadow than the body and the shadow follows the actual turn.
    final body = Path();
    for (final sign in const [-1, 1]) {
      for (int k = 3; k <= 56; k++) {
        final j = sign < 0 ? k : 59 - k;
        final forward = spine[j - 1] - spine[j + 1];
        final normal = Offset(-forward.dy, forward.dx) / forward.distance;
        final point =
            spine[j] + normal * (sign * _width(j * 6.0) * scale * .51);
        if (k == 3 && sign < 0) {
          body.moveTo(point.dx, point.dy);
        } else {
          body.lineTo(point.dx, point.dy);
        }
      }
    }
    final falloff = ui.Gradient.linear(
      spine[4],
      spine[56],
      [
        const Color(0xff00132a).withValues(alpha: .28 * alpha),
        const Color(0xff00142d).withValues(alpha: .35 * alpha),
        const Color(0xff14324d).withValues(alpha: .055 * alpha),
      ],
      const [0, .38, 1],
    );
    c.drawPath(
      body.shift(Offset(10 + 6 * depth, 17 + 6 * depth) * unit),
      Paint()
        ..shader = falloff
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          unit * (7 + 5 * depth),
        ),
    );
    falloff.dispose();
  }

  // A low translucent dorsal ridge lies back against the scales in
  // the power stroke. Its leading ray lifts as the fish banks.
  void _dorsal(Canvas c) {
    final lean = bank * 4.7 + math.sin(beat - .6) * 1.8;
    final lift = (1 - .63 * power) * (1.4 + .68 * lean.abs());
    final membrane = Path(), rays = Path(), rim = Path();
    for (int i = 20; i <= 36; i++) {
      final d = spine[i - 1] - spine[i + 1];
      final forward = d / d.distance;
      final right = Offset(-forward.dy, forward.dx);
      final a = (i - 20) / 16;
      final reach = _ease(a / .14) * (1 - _ease(a));
      final root = spine[i] + right * (.28 * lean * reach * scale);
      final edge =
          root +
          (right * (lift + .63 * lean) - forward * (9 + 4 * power)) *
              (reach * scale);
      if (i == 20) {
        membrane.moveTo(edge.dx, edge.dy);
        rim.moveTo(edge.dx, edge.dy);
      } else {
        membrane.lineTo(edge.dx, edge.dy);
        rim.lineTo(edge.dx, edge.dy);
      }
      rays.moveTo(root.dx, root.dy);
      rays.lineTo(edge.dx, edge.dy);
    }
    for (int i = 36; i >= 20; i--) {
      membrane.lineTo(spine[i].dx, spine[i].dy);
    }
    final brush = Paint()..blendMode = BlendMode.srcATop;
    c.drawPath(membrane, brush..color = const Color(0x24465f69));
    brush
      ..style = PaintingStyle.stroke
      ..strokeWidth = .5 * scale;
    c.drawPath(rays, brush..color = const Color(0x57ffefc7));
    c.drawPath(rim, brush..color = const Color(0x6ffffce3));
  }

  void _refractedLight(Canvas c) {
    // The full surface refracts the scene. The small reflections here
    // are attached to the curved back and shift when the koi banks.
    final wash = Paint()..blendMode = BlendMode.srcATop;
    final edge = Path();
    for (int i = 6; i < 39; i++) {
      final d = spine[i - 1] - spine[i + 1];
      final side = Offset(-d.dy, d.dx) / d.distance;
      final n = (-.33 + .24 * bank + .16 * math.sin(beat * .41 - i * .16));
      final p = spine[i] + side * (_width(i * 6.0) * scale * n * .5);
      if (i == 6) {
        edge.moveTo(p.dx, p.dy);
      } else {
        edge.lineTo(p.dx, p.dy);
      }
    }
    final specular = ui.Gradient.linear(
      spine[6],
      spine[38],
      [
        const Color(0x002c6a86),
        const Color(0x95fff0c9),
        const Color(0x18b6eaff),
        const Color(0x58fbfff6),
        const Color(0x00ffffff),
      ],
      const [0, .14, .39, .61, 1],
    );
    c.drawPath(
      edge,
      wash
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.4 * scale
        ..color = Colors.white.withValues(alpha: 1 - .51 * depth)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.1 * scale)
        ..shader = specular,
    );
    specular.dispose();
    wash
      ..shader = null
      ..maskFilter = null
      ..style = PaintingStyle.fill;
    for (int j = 13; j < 38; j++) {
      final d = spine[j - 1] - spine[j + 1];
      final forward = d / d.distance;
      final side = Offset(-forward.dy, forward.dx);
      final offset = math.sin(t * 7.9 - j * .19) * .18 - .19 + .24 * bank;
      final at = spine[j] + side * (_width(j * 6.0) * scale * offset * .5);
      final angle = math.cos(j * .52 + beat * .55 + .32 * math.sin(j * .83));
      final highlight = math.pow(math.max(0, angle), 4).toDouble();
      if (highlight < .06) continue;
      final span = scale * (.85 + highlight * .96);
      final a = at - forward * span;
      final b = at + forward * span;
      final left = at - side * span * .88;
      final right = at + side * span * .34;
      c.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..quadraticBezierTo(left.dx, left.dy, b.dx, b.dy)
          ..quadraticBezierTo(right.dx, right.dy, a.dx, a.dy)
          ..close(),
        wash
          ..color = const Color(0xfffffadb).withValues(alpha: highlight * .33),
      );
    }
  }
}

/// Relief baked once into the existing koi artwork. The pigment, eyes,
/// barbels and fin rays still come from the original transparent textures.
Future<ui.Image> _relief(ui.Image source, {required bool fin}) async {
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  final bounds = Rect.fromLTWH(
    0,
    0,
    source.width.toDouble(),
    source.height.toDouble(),
  );
  c.drawImage(source, Offset.zero, Paint()..filterQuality = FilterQuality.high);
  if (!fin) {
    // Feather the transitions between the red and ivory markings without
    // broadening the silhouette or softening the pupil and the barbels.
    c.save();
    c.clipPath(
      Path()
        ..addRect(const Rect.fromLTRB(74, 49, 150, 276))
        ..addRect(const Rect.fromLTRB(94, 24, 129, 50)),
    );
    c.drawImage(
      source,
      Offset.zero,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..imageFilter = ui.ImageFilter.blur(sigmaX: .87, sigmaY: .87),
    );
    c.restore();
  }
  final paint = Paint()..blendMode = BlendMode.srcATop;

  void wash(ui.Gradient shader) {
    c.drawRect(bounds, paint..shader = shader);
    paint.shader = null;
    shader.dispose();
  }

  if (fin) {
    // Cool foreshortening at the attachment, warm transmitted light at the tip.
    wash(
      ui.Gradient.linear(
        const Offset(9, 11),
        const Offset(68, 78),
        const [
          Color(0xe0011934),
          Color(0x9d153e55),
          Color(0x34a56a45),
          Color(0x18e1e9d8),
          Color(0x8639798d),
        ],
        const [0, .28, .48, .74, 1],
      ),
    );
    wash(
      ui.Gradient.linear(
        const Offset(0, 50),
        const Offset(64, 7),
        const [Color(0x8c1f666d), Color(0x13133851), Color(0x42ffdbac)],
        const [0, .5, 1],
      ),
    );
  } else {
    _scales(c);
    // Normals turn more quickly near the nose and the narrowing caudal
    // peduncle. Use the silhouette measured from the real skin at each row.
    const cols = 23;
    const rows = 60;
    final xy = Float32List(cols * (rows + 1) * 2);
    final rgba = Int32List(cols * (rows + 1));
    final faces = Uint16List(rows * (cols - 1) * 6);
    int ix = 0;
    for (int j = 0; j <= rows; j++) {
      final v = 6.0 * j, radius = _width(v);
      final center = 112 - 1.6 * _ease((v - 240) / 60);
      final crest = _ease((v - 19) / 27);
      final caudal = _ease((v - 247) / 48);
      final pupil = math.exp(-math.pow((v - 42) / 5, 2));
      for (int k = 0; k < cols; k++) {
        final pos = j * cols + k;
        final n = (k - 11) / 10;
        final z = math.sqrt(math.max(0, 1 - n * n));
        xy[2 * pos] = center + n * radius;
        xy[2 * pos + 1] = v;
        final shade = (1 - z * .93 + n * .19 + .32 * (1 - crest)).clamp(
          0.0,
          1.0,
        );
        final light = math.exp(-math.pow((n + .28) / .24, 2));
        final rim = _ease((n.abs() - .78) / .22);
        final weight = 1 - .6 * caudal - .65 * pupil;
        final dark = Color.lerp(
          const Color(0xff00162d),
          const Color(0xff296b81),
          rim * .85,
        )!;
        final base = dark.withValues(alpha: shade * .86 * weight);
        final edge = const Color(
          0xffb3f0f3,
        ).withValues(alpha: rim * .22 * weight);
        final glint = const Color(
          0xffffead3,
        ).withValues(alpha: light * (.10 + .12 * (1 - crest)) * weight);
        rgba[pos] = Color.alphaBlend(
          glint,
          Color.alphaBlend(edge, base),
        ).toARGB32();
        if (j < rows && k < cols - 1) {
          faces[ix++] = pos;
          faces[ix++] = pos + 1;
          faces[ix++] = pos + cols;
          faces[ix++] = pos + 1;
          faces[ix++] = pos + cols + 1;
          faces[ix++] = pos + cols;
        }
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      xy,
      colors: rgba,
      indices: faces,
    );
    c.drawVertices(mesh, BlendMode.dst, paint);
    mesh.dispose();
    wash(
      ui.Gradient.linear(
        const Offset(0, 17),
        const Offset(0, 350),
        const [
          Color(0x30330d1e),
          Color(0x0041220e),
          Color(0x0691efff),
          Color(0x002f6280),
          Color(0x28264962),
          Color(0x6a358498),
        ],
        const [0, .12, .37, .70, .85, 1],
      ),
    );
  }
  if (!fin) {
    // Let the water show through the thin fork, outside the peduncle.
    final transparency = ui.Gradient.linear(
      const Offset(0, 269),
      const Offset(0, 345),
      const [Color(0xffffffff), Color(0xbaffffff)],
    );
    c.drawRect(
      bounds,
      Paint()
        ..shader = transparency
        ..blendMode = BlendMode.dstIn,
    );
    transparency.dispose();
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(source.width, source.height);
  } finally {
    picture.dispose();
  }
}

double _width(double y) {
  const silhouette = <double>[
    9,
    9,
    10,
    16,
    22,
    26,
    29,
    31,
    33,
    34,
    35,
    35,
    35,
    35,
    35,
    35,
    34,
    33,
    32,
    30,
    28,
    26,
    24,
    22,
    20,
    18,
    16,
    14,
    13,
    11,
    10,
    9,
    8,
    9,
    11,
    14,
    16,
    19,
    22,
    25,
    29,
    33,
    36,
    40,
    43,
    44,
  ];
  final value = y / 8;
  final a = value.floor();
  return silhouette[a] +
      (silhouette[math.min(a + 1, silhouette.length - 1)] - silhouette[a]) *
          (value - a);
}

void _scales(Canvas c) {
  // Offset, tapered rows catch just a sliver of light on the leading edge.
  final pen = Paint()
    ..blendMode = BlendMode.srcATop
    ..style = PaintingStyle.stroke;
  for (var j = 0; j < 28; j++) {
    final y = 70 + j * 6.2;
    final r = _width(y);
    final fade = _ease((y - 68) / 37) * _ease((238 - y) / 44);
    for (var k = -5; k < 5; k++) {
      final n = (k + .5 * (j % 2)) * .18;
      final x = 112 + n * r;
      final span = r * .185 * (1 - .45 * n.abs());
      final h = y - 4 * n.abs() + .46 * math.sin(1.7 * k + j * .9);
      final a = fade * (.65 + .29 * math.sin(k * 2.6 + j * 4.311));
      final scale = Path()
        ..moveTo(x - span, h)
        ..quadraticBezierTo(x, h + 6.6, x + span, h);
      c.drawPath(
        scale,
        pen
          ..color = const Color(0xff173a4a).withValues(alpha: .21 * a)
          ..strokeWidth = .66,
      );
      c.drawPath(
        scale.shift(const Offset(0, -.8)),
        pen
          ..color = const Color(0xfffff8dd).withValues(alpha: .59 * a)
          ..strokeWidth = .69,
      );
    }
  }
}
