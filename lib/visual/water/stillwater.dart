part of 'water_scenery.dart';

/// Grid topology is shared across frames. The water samples are densest
/// just below the horizon, where the reflections of the mountains begin.
class _LakeGrid {
  _LakeGrid(this.columns, this.rows) {
    var k = 0;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        final i = y * (columns + 1) + x, below = i + columns + 1;
        indices[k++] = i;
        indices[k++] = below;
        indices[k++] = i + 1;
        indices[k++] = i + 1;
        indices[k++] = below;
        indices[k++] = below + 1;
      }
    }
  }

  final int columns;
  final int rows;
  late final indices = Uint16List(columns * rows * 6);
  late final vertices = Float32List((columns + 1) * (rows + 1) * 2);
  late final uv = Float32List(vertices.length);
}

final _lakeMain = _LakeGrid(44, 72);
final _lakeRail = _LakeGrid(13, 54);
final _shoreMain = _LakeGrid(46, 45);
final _shoreRail = _LakeGrid(14, 53);

extension _Stillwater on _WaterPainter {
  double get _horizon => rail ? 547 : 91;

  void _lake(Canvas c) {
    final h = _horizon;
    final sun = rail ? 104.0 : 749.0;
    final reflection = texture('base');
    final grid = rail ? _lakeRail : _lakeMain;
    var k = 0;
    for (var row = 0; row <= grid.rows; row++) {
      final depth = (row - 1) / (grid.rows - 1);
      final y = row == 0 ? 0.0 : h + (_height - h) * depth * depth;
      final v = y - h;
      final amplitude = strength * _ease(v / 24) * (1.3 + 2.2 * _ease(v / 145));
      final band = math.log(1 + math.max(0.0, v) / 74) * 82;
      for (var col = 0; col <= grid.columns; col++) {
        final x = width * col / grid.columns;
        var dx = 0.0, dy = 0.0;
        if (amplitude > 0 && row < grid.rows && col > 0 && col < grid.columns) {
          final a = math.sin(.033 * x + 1.5 * band + .9 * t);
          final b = math.sin(.071 * x - band - .68 * t + .82 * a);
          dx = amplitude * (.84 * a + .75 * b);
          dy =
              amplitude *
              (.49 * b -
                  .27 * a +
                  .31 * math.sin(.08 * x + 2.9 * band + .79 * t));
        }
        grid.vertices[k] = x;
        grid.uv[k++] = (x + dx) * reflection.width / width;
        grid.vertices[k] = y;
        grid.uv[k++] = (y + dy) * reflection.height / _height;
      }
    }
    _mesh(c, reflection, grid.vertices, grid.uv, indices: grid.indices);

    final light = Paint();
    for (var i = 1; i <= (rail ? 96 : 250); i++) {
      final v = i * .61803399 % 1, d = v * v;
      final phase = (i * i * .11373 % 1) * _tau;
      final u = .5 + .5 * math.cos(phase + (.52 + i * .7235 % 1.15) * t);
      final x =
          sun +
          (2 * (i * .191362 % 1) - 1) * (rail ? 15 + d * 72 : 20 + d * 155) +
          3 * math.cos(.47 * t + phase);
      final y =
          h + 3 + d * (rail ? 147 : 201) + .69 * math.sin(.67 * t + phase);
      final alpha = u * u * u * (1 - (y - h) / 245) * strength;
      if (alpha < .055) continue;
      final radius = (.81 + i * .7837 % 8.2) * (.42 + .59 * u);
      light.color = _fade(0xffe9b7, alpha * .84);
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: radius * 2, height: 1.2),
        light,
      );
      if (radius > 5 && u > .87) {
        light.color = _fade(0xfff6be, alpha * .15);
        c.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: radius * 2.7, height: 3),
          light,
        );
      }
    }
    final rings = rail
        ? const [
            (121.0, 636.0, 34, .5),
            (58.0, 677.0, 46, .18),
            (66.0, 755.0, 38, .68),
          ]
        : const [
            (791.0, 138.0, 57, .49),
            (633.0, 173.0, 71, .34),
            (321.0, 208.0, 83, .57),
            (889.0, 413.0, 101, .97),
            (408.0, 736.0, 127, .51),
            (507.0, 584.0, 94, .84),
            (237.0, 631.0, 87, .21),
          ];
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    for (final (x, y, r, p) in rings) {
      final u = (t * (.14 + .047 * p) + p) % 1.48;
      if (u >= 1) continue;
      stroke.color = _fade(
        0xafdae8,
        _ease(10 * u) * (1 - _ease(u)) * .48 * strength,
      );
      for (var i = 0; i < 2; i++) {
        final radius = r * (.07 + u) - i * 3.5;
        if (radius < 1) continue;
        final ry = radius * (.115 + .28 * (y - h) / (_height - h));
        c.drawArc(
          Rect.fromCenter(
            center: Offset(x, y),
            width: radius * 2,
            height: ry * 2,
          ),
          .3 + 1.6 * i,
          5.32 - 1.28 * i,
          false,
          stroke,
        );
      }
    }
    for (var i = 1; i <= (rail ? 19 : 131); i++) {
      final p = i * .9876;
      final x = width * (i * .62139 % 1) + 7 * math.cos(.23 * t + p);
      final y =
          h +
          50 +
          (_height - h - 50) * (i * i * .13177 % 1) +
          math.cos(.39 * t + p);
      light.color = i.isEven
          ? const Color(0xbaf8cb8c)
          : const Color(0x88b1e6e4);
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: 2.7 + i % 3, height: 1),
        light,
      );
    }
    _wind(c);
  }

  void _wind(Canvas c) {
    final shore = texture('shore');
    final grid = rail ? _shoreRail : _shoreMain;
    var k = 0;
    for (var row = 0; row <= grid.rows; row++) {
      final y = _height * row / grid.rows;
      for (var col = 0; col <= grid.columns; col++) {
        final x = width * col / grid.columns;
        final right = x > width * .5;
        final root = rail
            ? (right ? (y < 635 ? 615 : 800) : (y < 718 ? 697 : 844))
            : (y < 360 ? (right ? 161 : 135) : (right ? 820 : 800));
        final willow = right && y < (rail ? 512 : 109);
        final length = willow ? y - (rail ? 423 : 15) : root - y;
        final sway = length > 0 && length < 300
            ? length *
                  _ease(length / 100) *
                  (.055 * math.sin(.94 * t - .003 * x) +
                      .025 * math.sin(.54 * t + x * .019) +
                      .017 *
                          math.sin(
                            1.54 * t + x * .011 + .13 * math.sin(.51 * t),
                          ))
            : 0.0;
        final edge = _ease(math.min(x, width - x) / 28);
        // Taper the next tuft in below the rocks on the bank above.
        // The stems move most at their tips and stay rooted at the base.
        final taper = rail && !willow
            ? _ease(((right ? 154 : 142) - length) / 33)
            : _ease((300 - length) / 29);
        final dx = sway * edge * taper * (willow ? 1.9 : 1);
        grid.vertices[k] = x + dx;
        grid.uv[k++] = x * shore.width / width;
        grid.vertices[k] = y + dx * (right ? -.18 : .18);
        grid.uv[k++] = y * shore.height / _height;
      }
    }
    _mesh(c, shore, grid.vertices, grid.uv, indices: grid.indices);
  }
}
