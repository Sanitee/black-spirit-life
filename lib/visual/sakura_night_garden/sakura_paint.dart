part of 'sakura_motion.dart';

class _Sprite {
  _Sprite(List data, {this.width = 0, this.height = 0})
    : u = _n(data[0]),
      v = _n(data[1]),
      w = _n(data[2]),
      h = _n(data[3]),
      left = _n(data[4]) - width / 2,
      top = _n(data[5]) - height / 2;
  final double u, v, w, h, left, top, width, height;
}

/// Shared scratch space for one batched draw per layer. Seven strips give
/// a turning petal a curved silhouette even when seen almost edge-on.
class _Mesh {
  static const _bands = 7;
  static const _capacity = 1024;
  final _xy = Float32List(_capacity * 2), _uv = Float32List(_capacity * 2);
  final _rgba = Int32List(_capacity), _indices = Uint16List(_capacity * 3);
  final _paint = Paint();
  final _matrix = Matrix4.identity();
  int _vertices = 0, _count = 0;

  void sprite(
    _Sprite sprite,
    Matrix4 matrix, {
    double arc = 0,
    double opacity = 1,
  }) {
    final m = matrix.storage;
    final strips = arc == 0 ? 1 : _bands;
    final color = (opacity.clamp(0, 1) * 255).round() << 24 | 0xffffff;
    for (var i = 0; i <= strips; i++) {
      final dh = sprite.h * i / strips;
      final y = sprite.top + dh,
          z = arc == 0 ? 0.0 : 4 * y * y * arc / sprite.height;
      if (i > 0) {
        final base = _vertices - 2;
        _indices[_count++] = base;
        _indices[_count++] = base + 1;
        _indices[_count++] = base + 2;
        _indices[_count++] = base + 2;
        _indices[_count++] = base + 1;
        _indices[_count++] = base + 3;
      }
      for (var j = 0; j < 2; j++) {
        final dw = j * sprite.w, x = sprite.left + dw;
        final n = _vertices * 2;
        _xy[n] = m[0] * x + m[4] * y + m[8] * z + m[12];
        _xy[n + 1] = m[1] * x + m[5] * y + m[9] * z + m[13];
        _uv[n] = sprite.u + dw;
        _uv[n + 1] = sprite.v + dh;
        _rgba[_vertices++] = color;
      }
    }
  }

  void petal(
    List<_Sprite> petals,
    _Petal p,
    double t,
    double x,
    double y,
    double width,
    double alpha,
  ) {
    if (alpha < .002) return;
    final sprite = petals[p.texture];
    final f = p.flutter(t);
    final bank = sin(f) + .25 * sin(2.17 * f + .61);
    final turn =
        sin(.61 * t + p.phi) * .37 + p.spin * t * .68 + .77 * sin(f - .54);
    final roll =
        p.phase + t * p.flips * .62 + 1.18 * bank + .32 * sin(2.1 * f - .7);
    final scale = width / sprite.width;
    _matrix
      ..setIdentity()
      ..setTranslationRaw(x, y, 0)
      ..rotateZ(turn)
      ..rotateY(.58 * cos(f - .81) + .23 * sin(t * 1.84 + p.phi))
      ..rotateX(roll);
    final facing = _matrix.storage[10].abs();
    _matrix.scaleByDouble(scale, scale, scale, 1);
    this.sprite(
      sprite,
      _matrix,
      arc: .128 + .032 * sin(t * 3.17 + p.phi) + .014 * cos(t * 6.82 + p.phase),
      opacity: alpha * (.84 + .16 * facing) * (p.depth > .75 ? .93 : 1),
    );
  }

  void draw(Canvas canvas, ui.ImageShader shader) {
    if (_count == 0) return;
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_xy, 0, _vertices * 2),
      textureCoordinates: Float32List.sublistView(_uv, 0, _vertices * 2),
      colors: Int32List.sublistView(_rgba, 0, _vertices),
      indices: Uint16List.sublistView(_indices, 0, _count),
    );
    _vertices = _count = 0;
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      _paint..shader = shader,
    );
    vertices.dispose();
  }
}

class _SakuraPainter extends CustomPainter {
  _SakuraPainter(this.g, this.layer) : super(repaint: g);
  final _Garden g;
  final SakuraLayer layer;

  @override
  bool shouldRepaint(_SakuraPainter oldDelegate) =>
      g != oldDelegate.g || layer != oldDelegate.layer;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    switch (layer) {
      case SakuraLayer.branch:
        _branch(canvas, size);
      case SakuraLayer.petals:
        _rain(size);
      case SakuraLayer.queue:
      case SakuraLayer.need:
        _divider(canvas, size, g.sprigs[layer == SakuraLayer.queue ? 0 : 1]);
    }
    g.mesh.draw(canvas, g.shader);
    canvas.restore();
  }

  void _branch(Canvas canvas, Size size) {
    final scale = min(size.width / 792, size.height / 1160).clamp(.18, .25);
    canvas.translate(
      (size.width - 792 * scale) / 2,
      size.height - 1160 * scale,
    );
    canvas.scale(scale);
    for (final j in g.branch) {
      g.mesh.sprite(j.sprite, j.matrix);
    }
    for (final p in g.loose) {
      final a = p.age;
      if (a <= 0) continue;
      final alpha =
          _smooth((p.x + 50) / 89) *
          _smooth((812 - p.x) / 74) *
          _smooth((1183 - p.y) / 125) *
          _smooth((p.y + 181) / 101) *
          (p.aloft ? 1 : _smooth(a / .4));
      final width =
          p.width *
          (1 + p.z * .00047) *
          (p.aloft ? 1 : .72 + .28 * _smooth(a / .53));
      g.mesh.petal(g.petals, p, a, p.x, p.y, width, alpha);
    }
  }

  // No card positions or column boundaries enter the trajectories.
  void _rain(Size size) {
    for (var i = 0; i < g.rain.length; i++) {
      final count = _smooth(g.density * g.rain.length - i);
      if (count < .002) break;
      final p = g.rain[i], t = p.age, u = t / p.life;
      final f = p.omega * t + p.phi;
      final sway =
          sin(.71 * f + .47 * sin(.61 * t + p.phase)) +
          .32 * sin(1.48 * f + p.phase);
      final windTime = g.season - (p.start.dx + 260) * .0016 - 2 * u;
      final wind =
          (29 * sin(.39 * windTime) + 8 * _air(windTime)) *
          (.64 + .5 * p.depth);
      final x =
          p.start.dx * size.width / 1306 + p.slide * u + sway * p.sway + wind;
      final y =
          -56 +
          (size.height + 112) * (.9 * u + .1 * u * u) +
          8.4 * sin(f * 1.08) +
          5.7 * cos(.68 * f + p.phase);
      final alpha =
          count *
          _smooth((size.height - y) / 54) *
          _smooth(y / 42) *
          (.51 + .36 * p.depth);
      final width = p.width * g.scale * (1 + .07 * sin(f * .53));
      g.mesh.petal(g.petals, p, t * .79, x, y, width, alpha);
    }
  }

  void _divider(Canvas canvas, Size size, _Sprig head) {
    final anchor = max(0.0, size.width - 78);
    canvas.translate(anchor, 46);
    for (final p in head.events) {
      final age = g.season - p.age, u = age / p.life;
      final phase = p.phase + age * p.omega;
      final slip =
          (sin(phase) - sin(p.phase)) * 7.5 +
          sin(2.1 * phase) * 2.1 * _smooth(u * 5);
      final wind =
          (_air(g.season - 1.6 - .72 * head.index) * 6 +
              sin(8 * u + p.phi) * 6) *
          sin(pi * u);
      final x =
          p.start.dx + p.slide * (.7 * u + .3 * _smooth(u)) + slip + .7 * wind;
      final y =
          p.start.dy +
          (21 - p.start.dy) * (.67 * u + .33 * u * u) +
          ((p.aloft ? 0 : -16) + 4 * sin(phase + .18)) * sin(pi * u);
      final opacity =
          .91 *
          _smooth(g.density / .36) *
          _smooth(u / .15) *
          _smooth((1 - u) / .24) *
          _smooth((size.width - anchor - x) / 14) *
          _smooth((17 - y) / 13) *
          _smooth((y + 46) / 12) *
          _smooth((x + anchor) / 14);
      g.mesh.petal(g.petals, p, age, x, y, p.width * g.scale, opacity);
    }
    g.mesh.draw(canvas, g.shader);
    canvas.scale(.25);
    final s = g.season - .22 - .72 * head.index;
    final up = .7 * (3.45 * _air(s) + 1.85 * sin(s * 1.14 + .52));
    final length = max(0.0, anchor * 4 - 12);
    final line = Path()
      ..moveTo(-length, 10)
      ..cubicTo(
        -length * .81,
        14 + .35 * up,
        -length * .41,
        -1 + up,
        -length * .21,
        -1 + up,
      )
      ..cubicTo(
        -length * .12,
        -1 + up,
        -length * .046,
        head.rootY - 1.6,
        8,
        head.rootY,
      );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..color = const Color(0xff794439),
    );
    canvas.translate(-12, head.rootY - 54);
    for (final j in head.bones) {
      g.mesh.sprite(j.sprite, j.matrix);
    }
  }
}
