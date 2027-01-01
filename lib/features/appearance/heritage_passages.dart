import 'dart:math' as math;
import 'dart:typed_data' show Float32List, Int32List, Uint16List;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../visual/illuminated_ledger/ledger_spec.dart';
import '../../visual/standard/standard_spec.dart';
import '../../visual/water/water_dynamics.dart' show smoothStep;

const _turn = 2 * math.pi;
double _ease(double t, double a, double b) => smoothStep((t - a) / (b - a));

/// The host owns the transition clock, input and previous scene. All art is
/// sampled from the same clock, including after an interruption or a resize.
class HeritagePassages {
  bool _disposed = false;
  Future<void>? _pending;
  ui.Image? _page;
  ui.ImageShader? _vellum;
  ui.Picture? _rose;
  ui.Picture? _needle;
  final _paper = _SheetMesh();

  Future<void> warm() => _pending ??= _prepare();

  static Future<ui.Image> _decode(String name, int width) async {
    final bytes = await rootBundle.load(name);
    final codec = await ui.instantiateImageCodec(
      Uint8List.sublistView(bytes),
      targetWidth: width,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<void> _prepare() async {
    if (_disposed) return;
    try {
      final art = await Future.wait([
        _decode(IlluminatedLedgerSpec.vellumAssetPath, 1536),
        _decode(IlluminatedLedgerSpec.marginaliaAssetPath, 340),
        _decode(IlluminatedLedgerSpec.leatherAssetPath, 720),
      ], cleanUp: (image) => image.dispose());
      try {
        if (_disposed) return;
        final picture = _record((c) => _illuminate(c, art[0], art[1], art[2]));
        try {
          _page = picture.toImageSync(_leafW, _leafH);
          _vellum = ui.ImageShader(
            _page!,
            TileMode.clamp,
            TileMode.clamp,
            Matrix4.identity().storage,
            filterQuality: FilterQuality.low,
          );
        } finally {
          picture.dispose();
        }
      } finally {
        for (final image in art) {
          image.dispose();
        }
      }
    } catch (error) {
      // Untextured paper keeps the physical turn if the asset bundle is late.
      assert(() {
        debugPrint('Ledger page texture unavailable: $error');
        return true;
      }());
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _vellum?.dispose();
    _page?.dispose();
    _rose?.dispose();
    _needle?.dispose();
  }

  Path reveal(String id, Size size, Rect card, double t) {
    if (t <= 0 || size.isEmpty) return Path();
    if (t >= .78) return Path()..addRect(Offset.zero & size);
    if (id == IlluminatedLedgerSpec.backgroundId) {
      return _Turn(size, t).opening();
    }
    final instrument = _Compass(size, card, t);
    return Path()..addOval(
      Rect.fromCircle(center: card.center, radius: instrument.opening),
    );
  }

  void paintPage(Canvas canvas, Size size, double t, ui.Image source) {
    if (_disposed || size.isEmpty || t >= .78) return;
    _paper.turnFront(canvas, _Turn(size, t), source);
  }

  void paint(
    Canvas canvas,
    String id,
    Size size,
    Rect card,
    double t,
    Color accent,
  ) {
    if (_disposed || size.isEmpty || t <= 0 || t >= .78) return;
    if (id == IlluminatedLedgerSpec.backgroundId) {
      _paper.paint(canvas, _Turn(size, t), _vellum);
      return;
    }
    final dial = _Compass(size, card, t);
    if (dial.radius <= 1 || dial.radius > dial.bound) return;
    dial.paint(
      canvas,
      _rose ??= _record(_compassRose),
      _needle ??= _record(_bluedNeedle),
      id == StandardSpec.defaultBackgroundId
          ? StandardSpec.palette.primaryBright
          : accent,
    );
  }
}

ui.Picture _record(void Function(Canvas) draw) {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  return recorder.endRecording();
}

void _shade(ui.Shader shader, void Function(Paint) draw) {
  draw(Paint()..shader = shader);
  shader.dispose();
}

// A single retained illuminated edge. Composite the actual ledger artwork
// once so the binding, paper grain and printed sprigs all follow the bend.
const _leafW = 448, _leafH = 1536;
void _illuminate(Canvas c, ui.Image paper, ui.Image sprigs, ui.Image leather) {
  const size = Rect.fromLTWH(0, 0, 448, 1536);
  final ink = Paint()..filterQuality = FilterQuality.low;
  Rect src(ui.Image image) =>
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
  c.drawColor(const Color(0xfffff1cf), BlendMode.src);
  c.save();
  c.translate(448, 0);
  c.rotate(math.pi / 2);
  c.drawImageRect(
    paper,
    src(paper),
    const Rect.fromLTWH(0, 0, 1536, 448),
    ink..color = const Color(0xbfffffff),
  );
  c.restore();

  // Blind-tooled ruling and warm deckle at the free edge.
  final pen = Paint()..style = PaintingStyle.stroke;
  void rule(double x, double width, Color color) => c.drawLine(
    Offset(x, 0),
    Offset(x, size.height),
    pen
      ..strokeWidth = width
      ..color = color,
  );
  for (var i = 1; i < 30; i++) {
    final y = 51.2 * i;
    c.drawLine(
      Offset(103, y),
      Offset(448, y),
      pen
        ..strokeWidth = 1
        ..color = const Color(0x14472f0c),
    );
    c.drawLine(
      Offset(103, y + 1.6),
      Offset(448, y + 1.6),
      pen..color = const Color(0x6fffffde),
    );
  }
  c.drawImageRect(
    sprigs,
    src(sprigs),
    const Rect.fromLTWH(92, 1004, 315, 472.5),
    ink..color = const Color(0xeaffffff),
  );
  c.save();
  c.translate(0, 1536);
  c.scale(1, -1);
  c.drawImageRect(
    sprigs,
    src(sprigs),
    const Rect.fromLTWH(93, 1170, 222, 333),
    ink..color = const Color(0xbaffffff),
  );
  c.restore();
  const navy = Color(0xff102f44),
      brass = Color(0xffc39240),
      gold = Color(0xfffcd483);
  c.drawRect(const Rect.fromLTWH(18, 0, 47, 1536), Paint()..color = navy);
  c.drawImageRect(
    leather,
    const Rect.fromLTWH(0, 0, 16, 394),
    const Rect.fromLTWH(18, 0, 47, 1536),
    ink..color = const Color(0xaaFFFFFF),
  );
  for (final x in [9.0, 12.0, 17.0, 66.0, 72.0, 88.0, 95.0]) {
    rule(x + 1.5, 2.1, const Color(0xfffffcdb));
    rule(x, 1.9, const Color(0xffae7436));
  }
  for (final x in [21.0, 25.0, 58.0, 62.0]) {
    rule(x, 1.4, gold);
  }
  rule(87, 3, navy);
  rule(101, 1, const Color(0x80986030));
  // A traditional alternating scroll with gilt leaves set into the leather.
  for (int i = 0; i < 24; i++) {
    c.save();
    c.translate(41.5, 64 * i.toDouble());
    c.scale(i.isEven ? 1 : -1, 1);
    final scroll = Path()
      ..moveTo(0, 0)
      ..cubicTo(16, 23, 17, 40, 0, 64)
      ..cubicTo(-14, 46, -17, 27, -4, 25)
      ..cubicTo(3, 24, 3, 34, -3, 34);
    c.drawPath(
      scroll,
      pen
        ..color = gold
        ..strokeWidth = 1.5,
    );
    c.drawPath(
      Path()
        ..moveTo(4, 17)
        ..quadraticBezierTo(10, 30, 3, 45)
        ..quadraticBezierTo(-3, 41, 4, 17),
      Paint()..color = brass,
    );
    c.drawCircle(const Offset(-3, 34), 2.6, Paint()..color = gold);
    c.restore();
  }
  // Tool marks on a sheet are fixed to the page, never fresh frame noise.
  final stipple = math.Random(53);
  final grain = Float32List(28000);
  for (int i = 0; i < grain.length; i += 2) {
    grain[i] = stipple.nextDouble() * 448;
    grain[i + 1] = stipple.nextDouble() * 1536;
  }
  c.drawRawPoints(
    ui.PointMode.points,
    grain,
    Paint()
      ..strokeWidth = 1.1
      ..color = const Color(0x2949310e),
  );
}

class _Turn {
  _Turn(this.size, this.t);
  final Size size;
  final double t;
  late final u = _ease(t, 0, .775);
  late final span = math.min(size.width * .26, size.height * .302);

  // The corner lifts first. The moment travels up the sheet as the page
  // unrolls, then the heel settles before the trailing top edge.
  ({double edge, double width, double lift, double phase}) row(double v) {
    final phase = _ease(t, .177 * (1 - v) * (1 - v), .775 - .057 * v);
    final lift = math.sin(math.pi * phase);
    final bend = (.12 + phase * .25) * math.sin(math.pi * v);
    final x = size.width * (1 - phase) + span * (.01 - .53 * phase);
    return (
      edge: x + span * lift * bend,
      width: span * lift * (.56 + .48 * v + .15 * math.sin(math.pi * v)),
      lift: lift,
      phase: phase,
    );
  }

  Path opening() {
    final path = Path();
    for (var i = 0; i <= _SheetMesh.rows; i++) {
      final v = i / _SheetMesh.rows;
      final r = row(v);
      final x = math.min(size.width + 1, r.edge + .52 * r.width);
      final y = v * (size.height + 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path
      ..lineTo(size.width + 2, size.height + 2)
      ..lineTo(size.width + 2, -2)
      ..close();
  }
}

// A ruled surface bending into a cylinder. Texture coordinates sample equal
// distances on the sheet, while screen-space intervals narrow at its curl.
// The two penumbras and the highlights use the same section at every row.
class _SheetMesh {
  static const rows = 42;
  static const cols = 32;
  static const _shadeXs = [
    -.39,
    -.28,
    -.16,
    -.075,
    -.02,
    0.0,
    1.0,
    1.03,
    1.11,
    1.25,
    1.46,
    1.7,
  ];
  static const _shadeAlphas = [
    0,
    12,
    39,
    86,
    129,
    161,
    188,
    153,
    100,
    47,
    10,
    0,
  ];
  final _shadow = _Grid(rows + 1, _shadeXs.length);
  final _leaf = _Grid(rows + 1, cols + 1, texture: true);
  static const _segments = 12;
  final _front = _Grid(rows + 1, _segments + 1, texture: true);

  // Project the outgoing page into the raised lip. Use one undistorted
  // quad per row for stationary content, and bend only the last section.
  // Overlap under the opaque reverse side to avoid an antialias seam.
  void turnFront(Canvas c, _Turn turn, ui.Image source) {
    final sx = source.width / turn.size.width;
    final sy = source.height / turn.size.height;
    for (var i = 0; i <= rows; i++) {
      final v = i / rows;
      final row = turn.row(v);
      final y = v * (turn.size.height + 4) - 2;
      final start = row.edge - row.width * .94;
      for (var j = 0; j <= _segments; j++) {
        final d = math.max(0, j - 1) / (_segments - 1);
        final x = j == 0
            ? math.min(-1.0, start - 1)
            : start + d * row.width * 1.14;
        final rise = d * d * d * row.width;
        final shade = (255 - 64 * d * d * d).round();
        _front.point(i, j, x, y, 0xff000000 | shade * 0x010101);
        final k = (i * (_segments + 1) + j) * 2;
        _front.tex![k] = (x + rise * .17) * sx;
        _front.tex![k + 1] = (y + rise * (.54 - v) * .14) * sy;
      }
    }
    final surface = ui.ImageShader(
      source,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.low,
    );
    try {
      _front.draw(c, surface);
    } finally {
      surface.dispose();
    }
  }

  static final _arcs = List<double>.generate(cols + 1, (i) {
    final s = i / cols;
    return s <= .56
        ? s * 1.19
        : .6664 + .3336 * math.sin((s - .56) / .44 * math.pi * .5);
  });
  void paint(Canvas c, _Turn turn, ui.ImageShader? shader) {
    final fold = Path(), edge = Path(), rim = Path();
    for (var i = 0; i <= rows; i++) {
      final v = i / rows;
      final r = turn.row(v), y = v * (turn.size.height + 4) - 2;
      void trace(Path p, double dx) {
        if (i == 0) {
          p.moveTo(dx, y);
        } else {
          p.lineTo(dx, y);
        }
      }

      trace(edge, r.edge);
      trace(rim, r.edge + 1.25);
      trace(fold, r.edge + r.width);
      final height = .68 + .32 * r.lift;
      for (int j = 0; j < _shadeXs.length; j++) {
        final d = _shadeXs[j];
        final distance = d <= 0 ? d * height : 1 + (d - 1) * height;
        _shadow.point(
          i,
          j,
          r.edge + r.width * distance,
          y,
          (_shadeAlphas[j] << 24) | 0x1b0c02,
        );
      }
      final light = .45 + .22 * math.cos(r.phase * math.pi + v * .83);
      final sheen = math.sin(v * math.pi - r.phase * 6);
      for (var j = 0; j <= cols; j++) {
        final s = j / cols;
        final arc = _arcs[j];
        final dark = _ease(s, .56, 1.04);
        final diff = (arc - light);
        final shine = math.exp(-diff * diff * 18);
        final level =
            (.825 +
                    .2 * shine -
                    .56 * dark -
                    .135 * math.pow(1 - s, 7) +
                    .035 * sheen)
                .clamp(0, 1);
        final rgb =
            0xff000000 |
            ((level * 255).round() << 16) |
            ((level * (252 - 33 * dark)).round() << 8) |
            (level * (246 - 51 * dark)).round();
        _leaf.point(i, j, r.edge + arc * r.width, y, rgb);
        final k = (i * (cols + 1) + j) * 2;
        _leaf.tex![k] = s * _leafW * (.54 + .46 * r.lift);
        _leaf.tex![k + 1] =
            (v +
                .05 * r.lift * arc * (1 - v) +
                r.lift * (.49 - v) * .093 * (1 - arc)) *
            _leafH;
      }
    }
    _shadow.draw(c);
    _leaf.draw(c, shader);
    final stroke = Paint()..style = PaintingStyle.stroke;
    c.drawPath(
      fold,
      stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xff56361c),
    );
    c.drawPath(
      edge,
      stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xff875527),
    );
    _shade(
      ui.Gradient.linear(
        Offset(0, -turn.size.height * turn.u),
        Offset(0, turn.size.height * (1 - turn.u)),
        const [
          Color(0xffb8792b),
          Color(0xfffff8ce),
          Color(0xffebbd5a),
          Color(0xff9d6628),
          Color(0xffffedaa),
          Color(0xffb8792b),
        ],
        const [0, .28, .32, .61, .8, 1],
        TileMode.repeated,
      ),
      (p) => c.drawPath(
        rim,
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.75,
      ),
    );
  }
}

class _Grid {
  _Grid(int h, this.w, {bool texture = false})
    : coords = Float32List(w * h * 2),
      colors = Int32List(w * h),
      tex = texture ? Float32List(w * h * 2) : null,
      indices = Uint16List((w - 1) * (h - 1) * 6) {
    var cursor = 0;
    for (var i = 0; i < h - 1; i++) {
      for (var j = 0; j < w - 1; j++) {
        final p = i * w + j;
        for (final v in [p, p + 1, p + w, p + w, p + 1, p + w + 1]) {
          indices[cursor++] = v;
        }
      }
    }
  }
  final int w;
  final Float32List coords;
  final Float32List? tex;
  final Int32List colors;
  final Uint16List indices;
  void point(int row, int col, double x, double y, int color) {
    final i = row * w + col;
    coords[i * 2] = x;
    coords[i * 2 + 1] = y;
    colors[i] = color;
  }

  void draw(Canvas c, [ui.ImageShader? shader]) {
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      coords,
      textureCoordinates: tex,
      colors: colors,
      indices: indices,
    );
    c.drawVertices(
      mesh,
      BlendMode.modulate,
      Paint()
        ..color = (tex == null || shader != null)
            ? Colors.white
            : const Color(0xfff8dca6)
        ..shader = shader,
    );
    mesh.dispose();
  }
}

// Reflections stay in world space while the graduated bezel unlocks. Its
// faceted inlays counter-rotate against the blued needle, never against text.
const _ivory = Color(0xffffefb9);
const _bronze = Color(0xff754217);
const _deep = Color(0xff110f0b);
const _sun = Color(0xffe6b960);
const _brass = [
  Color(0xff60350e),
  Color(0xffcd8636),
  Color(0xffffe799),
  Color(0xfffffada),
  Color(0xffbb7426),
  Color(0xfffcd37a),
  Color(0xff633407),
  Color(0xffad762e),
  Color(0xfff7c962),
  Color(0xfffdfbe0),
  Color(0xffcf934b),
  Color(0xff87501d),
  Color(0xffc48b37),
  Color(0xffffde8b),
  Color(0xff60350e),
];
const _reflection = [
  0.0,
  .07,
  .094,
  .1,
  .132,
  .205,
  .29,
  .43,
  .538,
  .57,
  .60,
  .69,
  .79,
  .93,
  1.0,
];

class _Compass {
  _Compass(this.size, this.card, this.t);
  final Size size;
  final Rect card;
  final double t;
  late final center = card.center;
  late final bound =
      Offset(
        math.max(center.dx, size.width - center.dx),
        math.max(center.dy, size.height - center.dy),
      ).distance +
      math.max(64, size.shortestSide * .075);
  late final lift = _ease(t, 0, .208);
  late final unlock = _ease(t, .257, .772);
  late final tilt = .94 * (1 - _ease(t, .024, .26));
  late final hub = math.min(card.shortestSide * .49, size.shortestSide * .185);
  late final radius =
      hub * lift + (bound - hub) * unlock * (.45 + .55 * unlock);
  // Keep the aperture behind the near edge while the case is tilted.
  late final opening = radius * (1 - .63 * tilt);

  void paint(Canvas c, ui.Picture face, ui.Picture needle, Color accent) {
    final r = radius;
    final sweep = .16 - .79 * tilt + .34 * unlock;
    final twist = -.77 * (1 - _ease(t, 0, .263)) + .82 * _ease(t, .25, .72);
    final band =
        math.min(r * .205, 26.0 * lift * (1 + .31 * unlock)) *
        (1 - .65 * _ease(unlock, .43, .99));
    c.save();
    c.translate(center.dx, center.dy);
    if (tilt > 0) {
      final pose = Matrix4.identity()
        ..setEntry(3, 2, -1 / (hub * 5.2))
        ..rotateZ(-.32)
        ..rotateX(tilt)
        ..rotateZ(.32);
      c.transform(pose.storage);
    }
    _halo(c, r, band, accent, sweep);
    // Directional light catches the sidewall below the glass until it seats.
    if (tilt > 0) {
      final depth = Offset(.32, .95) * (band * 1.12 * math.tan(tilt));
      _shade(
        ui.Gradient.sweep(
          Offset.zero,
          const [
            Color(0xff211409),
            Color(0xffb5833e),
            Color(0xff493217),
            Color(0xff97652e),
            Color(0xffead181),
            Color(0xff694723),
            Color(0xff261407),
            Color(0xff211409),
          ],
          const [0, .064, .136, .32, .358, .39, .5, 1],
        ),
        (p) {
          c.drawCircle(depth, r + .49 * band, p);
        },
      );
    }
    // Keep the glass seated under the rim as it opens. The aperture clears
    // before its offscreen opacity layer could grow to the window size.
    final opacity = 1 - _ease(r - hub, 0, math.min(225.0, hub * 1.8));
    if (opacity > 0) {
      c.save();
      c.scale(r / 200);
      if (opacity < 1) {
        c.saveLayer(
          const Rect.fromLTWH(-210, -210, 420, 420),
          Paint()..color = Colors.white.withValues(alpha: opacity),
        );
      }
      c.save();
      c.rotate(twist * .29);
      c.drawPicture(face);
      c.restore();
      c.save();
      // Underdamped magnetic needle, released from rest without keyframe stops.
      final dt = math.max(0.0, t - .034);
      const drag = 12.4, omega = 21.3;
      final angle =
          .25 -
          2.31 *
              math.exp(-drag * dt) *
              (math.cos(omega * dt) + drag / omega * math.sin(omega * dt));
      c.rotate(angle);
      c.drawPicture(needle);
      c.restore();
      _glass(c, .41 - tilt * 1.85 + 2.3 * unlock);
      if (opacity < 1) c.restore();
      c.restore();
    }
    _bezel(c, r, band, sweep, twist);
    c.restore();
  }

  void _halo(Canvas c, double r, double band, Color accent, double light) {
    final reach = r + band * 2;
    final offset = Offset(
      band * (.11 + .45 * tilt),
      band * (.24 + 1.31 * tilt),
    );
    final glow = Color.lerp(const Color(0xffe0b865), accent, .18)!;
    _shade(
      ui.Gradient.radial(
        offset,
        reach,
        [
          const Color(0x00121006),
          const Color(0x88121006),
          const Color(0xe1000000),
          const Color(0x5d0d0902),
          const Color(0x130d0902),
          const Color(0x000d0902),
        ],
        [
          (r - 1.6 * band) / reach,
          (r - .59 * band) / reach,
          r / reach,
          (r + .84 * band) / reach,
          (r + 1.44 * band) / reach,
          1,
        ],
      ),
      (p) => c.drawCircle(
        offset,
        r + band * .2,
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = band * 3.6,
      ),
    );
    for (final a in [3.58 + light, .66 + light]) {
      final from = Offset.fromDirection(a, r);
      _shade(
        ui.Gradient.radial(from, band * 3.1, [
          glow.withValues(alpha: .33),
          glow.withValues(alpha: 0),
        ]),
        (p) => c.drawCircle(from, band * 3.1, p..blendMode = BlendMode.plus),
      );
    }
  }

  void _bezel(Canvas c, double r, double b, double light, double twist) {
    final pen = Paint()..style = PaintingStyle.stroke;
    void ring(double u, double w, Color tint) {
      c.drawCircle(
        Offset.zero,
        r + b * u,
        pen
          ..color = tint
          ..strokeWidth = b * w,
      );
    }

    ring(0, 1.02, _deep);
    c.save();
    c.rotate(light);
    _shade(ui.Gradient.sweep(Offset.zero, _brass, _reflection), (p) {
      p.style = PaintingStyle.stroke;
      void bevel(double u, double width) {
        c.drawCircle(Offset.zero, r + b * u, p..strokeWidth = b * width);
      }

      bevel(.39, .182);
      bevel(-.39, .18);
      bevel(.245, .047);
      bevel(-.244, .034);
      c.rotate(math.pi * .61);
      bevel(.34, .064);
      bevel(-.448, .064);
      bevel(-.286, .021);
    });
    c.restore();
    ring(.436, .019, const Color(0x99ffedb5));
    ring(-.342, .017, const Color(0x78ffedb5));
    c.save();
    c.rotate(twist);
    final long = Path(), middle = Path(), short = Path();
    for (var i = 0; i < 240; i++) {
      final d = Offset.fromDirection(i * _turn / 240);
      final major = i % 15 == 0;
      final minor = i % 5 == 0;
      final path = major
          ? long
          : minor
          ? middle
          : short;
      final from = d * (r + b * .18);
      final to =
          d *
          (r +
              b *
                  (major
                      ? -.18
                      : minor
                      ? -.067
                      : .062));
      path
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
    }
    c.drawPath(
      short,
      pen
        ..strokeWidth = .74
        ..color = const Color(0xbde5bf76),
    );
    c.drawPath(
      middle,
      pen
        ..strokeWidth = 1.28
        ..color = _sun,
    );
    c.drawPath(
      long,
      pen
        ..strokeWidth = 1.95
        ..color = _ivory,
    );
    for (var i = 0; i < 8; i++) {
      c.save();
      c.translate(0, -r);
      c.scale(b / 48);
      final claw = Path()
        ..moveTo(-16, -19)
        ..lineTo(16, -19)
        ..lineTo(12, 5)
        ..lineTo(0, 34)
        ..lineTo(-12, 5)
        ..close();
      c.drawPath(claw, Paint()..color = _bronze);
      c.drawPath(
        Path()
          ..moveTo(-16, -19)
          ..lineTo(0, -19)
          ..lineTo(0, 34)
          ..lineTo(-12, 5)
          ..close(),
        Paint()..color = _sun,
      );
      c.drawPath(
        claw,
        pen
          ..color = _ivory
          ..strokeWidth = 1.25,
      );
      c.drawPath(
        Path()
          ..moveTo(0, -14)
          ..lineTo(8, -2)
          ..lineTo(0, 18)
          ..lineTo(-8, -2)
          ..close(),
        Paint()..color = const Color(0xff124338),
      );
      c.drawPath(
        Path()
          ..moveTo(0, -14)
          ..lineTo(8, -2)
          ..lineTo(0, 1)
          ..lineTo(-8, -2)
          ..close(),
        Paint()..color = const Color(0xff95dbc7),
      );
      c.restore();
      c.rotate(math.pi * .25);
    }
    c.restore();
  }
}

void _glass(Canvas c, double light) {
  c.save();
  c.clipPath(
    Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 197)),
  );
  final dx = light * 145;
  _shade(
    ui.Gradient.linear(
      Offset(dx - 220, -75),
      Offset(dx + 172, 88),
      const [
        Color(0x05ffffee),
        Color(0x25fcfaff),
        Color(0x05ebfdff),
        Color(0x2ffffffc),
        Color(0x06defaff),
        Color(0x00c5e1ff),
        Color(0x0dcaf9fd),
      ],
      const [0, .16, .17, .24, .37, .45, 1],
    ),
    (p) {
      c.drawPath(
        Path()
          ..moveTo(-210, 50)
          ..quadraticBezierTo(12, 115, 192, -86)
          ..lineTo(202, -202)
          ..lineTo(-210, -202)
          ..close(),
        p,
      );
    },
  );
  _shade(
    ui.Gradient.radial(
      Offset.zero,
      197,
      const [Color(0x00192210), Color(0x52000000), Color(0xb0000606)],
      const [.78, .92, 1],
    ),
    (p) => c.drawCircle(Offset.zero, 197, p),
  );
  c.restore();
}

void _compassRose(Canvas c) {
  _shade(
    ui.Gradient.radial(
      const Offset(-36, -50),
      230,
      const [
        Color(0xff215148),
        Color(0xff123330),
        Color(0xff041917),
        Color(0xff030906),
      ],
      const [0, .38, .82, 1],
    ),
    (p) => c.drawCircle(Offset.zero, 200, p),
  );
  final line = Paint()..style = PaintingStyle.stroke;
  // Engine-turned guilloché cut into the vitreous enamel.
  final filigree = Path();
  for (var i = 0; i < 96; i++) {
    final delta = i * _turn / 96;
    final a = Offset.fromDirection(delta, 51),
        b = Offset.fromDirection(delta + .24, 192),
        d = Offset.fromDirection(delta - .9, 74),
        e = Offset.fromDirection(delta + .72, 145);
    filigree
      ..moveTo(a.dx, a.dy)
      ..cubicTo(d.dx, d.dy, e.dx, e.dy, b.dx, b.dy);
  }
  c.drawPath(
    filigree,
    line
      ..strokeWidth = 1
      ..color = const Color(0x4185b29d),
  );
  for (final radius in [51.0, 56.0, 110.0, 155.0, 159.0]) {
    c.drawCircle(
      Offset.zero,
      radius,
      line
        ..color = const Color(0x98c89843)
        ..strokeWidth = 1.1,
    );
  }
  c.save();
  for (var i = 0; i < 16; i++) {
    final long = i % 4 == 0;
    final length = long
        ? 148.0
        : i.isEven
        ? 126.0
        : 90.0;
    final width = long
        ? 23.0
        : i.isEven
        ? 17.0
        : 10.0;
    final rose = Path()
      ..moveTo(-width, -45)
      ..lineTo(0, -length)
      ..lineTo(width, -45)
      ..lineTo(0, -24)
      ..close();
    final top = Offset(-width, -length);
    final base = Offset(width, -26);
    _shade(
      ui.Gradient.linear(
        top,
        base,
        const [
          Color(0xffdfb569),
          Color(0xff533518),
          Color(0xffad712c),
          Color(0xff422814),
        ],
        const [0, .43, .77, 1],
      ),
      (p) => c.drawPath(rose, p),
    );
    _shade(
      ui.Gradient.linear(
        top,
        base,
        [_sun, _ivory, i.isEven ? _sun : const Color(0xffba9764), _bronze],
        const [0, .39, .65, 1],
      ),
      (p) => c.drawPath(
        Path()
          ..moveTo(0, -length)
          ..lineTo(0, -24)
          ..lineTo(-width, -45)
          ..close(),
        p,
      ),
    );
    c.drawPath(
      rose,
      line
        ..color = i.isEven ? _ivory : _sun
        ..strokeWidth = 1.6,
    );
    if (i.isEven) {
      final inner = Path()
        ..moveTo(0, -length + 21)
        ..lineTo(width * .43, -51)
        ..lineTo(0, -43)
        ..lineTo(-width * .43, -51)
        ..close();
      c.drawPath(inner, Paint()..color = const Color(0xff082e26));
      c.drawLine(
        const Offset(0, -45),
        Offset(0, -length + 34),
        line
          ..strokeWidth = .95
          ..color = _sun,
      );
    }
    c.rotate(math.pi / 8);
  }
  c.restore();

  // A pierced fleur-de-lis marks true north, three brass arrowheads the
  // other cardinal directions. These turn with the dial, not the needle.
  final fleur = Path()
    ..moveTo(0, -153)
    ..cubicTo(-1, -162, -19, -166, -10, -174)
    ..quadraticBezierTo(-3, -174, -6, -168)
    ..lineTo(-3, -162)
    ..lineTo(-4, -176)
    ..lineTo(0, -185)
    ..lineTo(4, -176)
    ..lineTo(3, -162)
    ..lineTo(6, -168)
    ..quadraticBezierTo(3, -174, 10, -174)
    ..cubicTo(19, -166, 1, -162, 0, -153);
  c.drawPath(fleur, Paint()..color = _ivory);
  for (int i = 1; i < 4; i++) {
    c.rotate(math.pi / 2);
    c.drawPath(
      Path()
        ..moveTo(-7, -175)
        ..lineTo(0, -164)
        ..lineTo(7, -175)
        ..lineTo(0, -171)
        ..close(),
      Paint()..color = _ivory,
    );
  }
}

void _bluedNeedle(Canvas c) {
  final blade = Path()
    ..moveTo(-8, 0)
    ..lineTo(-11, -89)
    ..lineTo(0, -177)
    ..lineTo(11, -89)
    ..lineTo(8, 0)
    ..lineTo(8, 93)
    ..cubicTo(31, 134, 9, 129, 0, 158)
    ..cubicTo(-9, 129, -31, 134, -8, 93)
    ..close();
  c.drawPath(
    blade.shift(const Offset(4, 6)),
    Paint()
      ..color = const Color(0xb6000000)
      ..maskFilter = const ui.MaskFilter.blur(BlurStyle.normal, 4.2),
  );
  _shade(
    ui.Gradient.linear(
      const Offset(-14, -72),
      const Offset(14, -72),
      const [
        Color(0xff155064),
        Color(0xff41999f),
        Color(0xff0f5467),
        Color(0xff08222c),
        Color(0xff113c46),
        Color(0xff277a8b),
      ],
      const [0, .16, .49, .5, .75, 1],
    ),
    (p) => c.drawPath(blade, p),
  );
  final outline = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..color = _ivory;
  c.drawPath(blade, outline);
  c.drawPath(
    Path()
      ..moveTo(-6, -94)
      ..lineTo(0, -160)
      ..lineTo(6, -94)
      ..lineTo(0, -105)
      ..close(),
    Paint()..color = _ivory,
  );
  c.drawPath(
    Path()
      ..moveTo(0, 105)
      ..quadraticBezierTo(19, 123, 0, 141)
      ..quadraticBezierTo(-19, 123, 0, 105)
      ..close(),
    outline
      ..color = _sun
      ..strokeWidth = 2.6,
  );
  c.drawCircle(Offset.zero, 27, Paint()..color = _deep);
  _shade(
    ui.Gradient.sweep(Offset.zero, _brass, _reflection),
    (p) => c.drawCircle(Offset.zero, 24, p),
  );
  c.drawCircle(
    Offset.zero,
    18,
    outline
      ..color = _bronze
      ..strokeWidth = 2,
  );
  _shade(
    ui.Gradient.radial(
      const Offset(-5, -5),
      18,
      const [
        Color(0xffd0fff9),
        Color(0xff27b9a2),
        Color(0xff007460),
        Color(0xff001814),
      ],
      const [0, .16, .44, 1],
    ),
    (p) => c.drawCircle(Offset.zero, 14, p),
  );
}
