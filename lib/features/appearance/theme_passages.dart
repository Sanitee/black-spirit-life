import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../visual/illuminated_ledger/ledger_spec.dart';
import '../../visual/sakura_night_garden/sakura_spec.dart';
import '../../visual/water/water_scenery.dart';
import '../../visual/water/water_themes.dart';
import 'heritage_passages.dart';
import 'koi_passage.dart';
import 'sakura_passage.dart';

double _ease(double t, double a, double b) {
  final k = ((t - a) / (b - a)).clamp(0.0, 1.0);
  return k * k * (3 - 2 * k);
}

int _waterId(String id) {
  if (id == WaterThemes.koiRain.id) return 0;
  if (id == WaterThemes.stillwater.id) return 1;
  if (id == WaterThemes.blueBelow.id) return 2;
  return -1;
}

/// Scene snapshots and the small moving animal layer belong to one reveal. Never keep a
/// screenshot in the scene cache after the transition is over.
class WaterSurface {
  WaterSurface._(this.mode, ui.FragmentProgram program, ui.Image source)
    : shader = program.fragmentShader() {
    try {
      shader.setImageSampler(0, source, filterQuality: FilterQuality.low);
    } catch (_) {
      shader.dispose();
      rethrow;
    }
  }
  final int mode;
  final ui.FragmentShader shader;
  ui.Image? _target;
  ui.Image? _animal;
  List<({Offset origin, double speed})>? _kicks;
  bool _fallback = false;
  bool get submerged => _animal != null;
  bool get hasOptics => ready && !_fallback;
  void attach(ui.Image target, {List<Rect?> controls = const []}) {
    try {
      _attach(target, controls);
    } catch (_) {
      target.dispose();
      rethrow;
    }
  }

  void _attach(ui.Image target, List<Rect?> controls) {
    // The settings wrap when the new theme has different motion controls.
    // Track both positions to keep refraction off the small type.
    const hidden = Rect.fromLTWH(-2000, -2000, 1, 1);
    void box(int at, int k) {
      final r = k < controls.length ? controls[k] ?? hidden : hidden;
      shader
        ..setFloat(at, r.left)
        ..setFloat(at + 1, r.top)
        ..setFloat(at + 2, r.right)
        ..setFloat(at + 3, r.bottom);
    }

    box(20, 0);
    box(24, 1);
    box(28, 2);
    final rows = controls.skip(1).whereType<Rect>().toList();
    final first = rows.isEmpty ? hidden : rows.first;
    final second = rows.firstWhere(
      (r) => (r.center.dy - first.center.dy).abs() > first.height * .6,
      orElse: () => hidden,
    );
    shader
      ..setFloat(32, first.center.dy)
      ..setFloat(33, first.height / 2)
      ..setFloat(34, second.center.dy)
      ..setFloat(35, second.height / 2);
    shader.setImageSampler(1, target, filterQuality: FilterQuality.low);
    _target?.dispose();
    _target = target;
  }

  void dispose() {
    shader.dispose();
    _animal?.dispose();
    _target?.dispose();
  }

  bool get ready => _target != null;

  // Record just the animal, never the window. The same normal field now
  // refracts the animal, its shadow and the artwork seen through the fins.
  void _underGlass(Rect bounds, Size size, void Function(Canvas) paint) {
    final clipped = bounds.intersect((Offset.zero & size).inflate(20));
    if (clipped.isEmpty) return;
    final crop = Rect.fromLTRB(
      clipped.left.floorToDouble(),
      clipped.top.floorToDouble(),
      clipped.right.ceilToDouble(),
      clipped.bottom.ceilToDouble(),
    );
    final ratio = math.min(
      1.5,
      math.min(
        _target!.width / size.width,
        math.sqrt(440000 / (crop.width * crop.height)),
      ),
    );
    final width = (crop.width * ratio).ceil(),
        height = (crop.height * ratio).ceil();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)
      ..scale(width / crop.width, height / crop.height)
      ..translate(-crop.left, -crop.top);
    paint(canvas);
    final picture = rec.endRecording();
    try {
      final image = picture.toImageSync(width, height);
      _animal = image;
      shader
        ..setFloat(36, crop.left)
        ..setFloat(37, crop.top)
        ..setFloat(38, crop.width)
        ..setFloat(39, crop.height)
        ..setImageSampler(2, image, filterQuality: FilterQuality.low);
    } finally {
      picture.dispose();
    }
  }

  bool paint(Canvas canvas, Size size, Rect card, double t, ThemePassages art) {
    if (_fallback) return false;
    final contact = card.center + Offset(0, mode == 1 ? card.height * .17 : 0);
    final unit = (size.shortestSide / 920).clamp(.65, 1.65);
    final koi = art._koi;
    final pose = mode == 0 ? koi.pose(size, card, t) : null;
    final details = mode == 0 ? koi.details(size, card, t) : null;
    // Keep each impulse in pond coordinates, even as the fish turns.
    final waves = _kicks ??= mode == 0
        ? [
            for (final phase in const [.205, .35, .495, .64, .785])
              (
                origin: koi.pose(size, card, phase).tail,
                speed: koi.details(size, card, phase).kick,
              ),
          ]
        : const [];
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, t)
      ..setFloat(3, mode.toDouble())
      ..setFloat(4, contact.dx)
      ..setFloat(5, contact.dy)
      ..setFloat(6, unit)
      ..setFloat(7, pose?.length ?? 1)
      ..setFloat(48, details?.kick ?? 0)
      ..setFloat(49, details?.depth ?? 0)
      ..setFloat(50, (card.width / 282).clamp(.9, 1.8))
      ..setFloat(51, 0);
    void point(int at, Offset p) {
      shader
        ..setFloat(at, p.dx)
        ..setFloat(at + 1, p.dy);
    }

    point(8, pose?.head ?? Offset.zero);
    point(10, details?.shoulder ?? Offset.zero);
    point(12, pose?.tail ?? Offset.zero);
    point(40, pose?.mid ?? Offset.zero);
    point(42, details?.peduncle ?? Offset.zero);
    for (var k = 0; k < 5; k++) {
      point(
        k < 3 ? 14 + k * 2 : 44 + (k - 3) * 2,
        waves.isEmpty ? Offset.zero : waves[k].origin,
      );
      shader.setFloat(52 + k, waves.isEmpty ? 0 : waves[k].speed);
    }
    _animal?.dispose();
    _animal = null;
    point(36, Offset.zero);
    point(38, Offset.zero);
    try {
      if (t > 0 && t < 1) {
        if (pose != null) {
          final hull = Rect.fromPoints(pose.head, pose.tail)
              .expandToInclude(
                Rect.fromPoints(details!.shoulder, details.peduncle),
              )
              .inflate(.42 * pose.length + 8);
          _underGlass(hull, size, (c) => koi.paint(c, size, card, t));
        } else if (mode == 2) {
          final jelly = art._bell(size, card, t);
          if (jelly.alpha > 0) {
            final r = jelly.radius;
            _underGlass(
              Rect.fromLTRB(
                jelly.p.dx - r * 2.7,
                jelly.p.dy - r * 4.4,
                jelly.p.dx + r * 2.6,
                jelly.p.dy + r * 4.5,
              ),
              size,
              (c) => art._water.jelly(c, jelly.p, r, t, jelly.alpha),
            );
          }
        }
      }
      if (!submerged) shader.setImageSampler(2, _target!);
      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
      return true;
    } catch (error) {
      _animal?.dispose();
      _animal = null;
      _fallback = true;
      debugPrint('Using painted passage: $error');
      return false;
    }
  }
}

class ThemePassages {
  final _koi = KoiPassage();
  final _sakura = SakuraPassage();
  final _water = WaterPassageArt();
  final _heritage = HeritagePassages();
  ui.FragmentProgram? _program;

  Future<void> warm() async {
    await Future.wait([
      _koi.warm(),
      _sakura.warm(),
      _heritage.warm(),
      _loadSurface(),
    ]);
  }

  Future<void> _loadSurface() async {
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/passage.frag');
    } catch (error) {
      debugPrint('Using painted theme transitions: $error');
    }
  }

  WaterSurface? surface(String id, ui.Image source) {
    final mode = _waterId(id);
    final program = _program;
    if (program == null || mode < 0) return null;
    try {
      return WaterSurface._(mode, program, source);
    } catch (error) {
      debugPrint('Using painted water transition: $error');
      return null;
    }
  }

  void dispose() {
    _koi.dispose();
    _sakura.dispose();
    _water.dispose();
    _heritage.dispose();
  }

  bool keepsControlsLive(String id) =>
      _waterId(id) >= 0 || id == SakuraNightGardenSpec.backgroundId;

  void compose(
    Canvas canvas,
    String id,
    Size size,
    Rect card,
    double t,
    ui.Image frame,
    WaterSurface? optics,
  ) {
    if (optics != null &&
        optics.hasOptics &&
        optics.paint(canvas, size, card, t, this)) {
      return;
    }
    if (t >= .78) return;
    if (id == IlluminatedLedgerSpec.backgroundId) {
      _heritage.paintPage(canvas, size, t, frame);
      return;
    }
    if (id == SakuraNightGardenSpec.backgroundId) {
      _petalVeil(canvas, frame, size, card, t);
      return;
    }
    final bounds = Offset.zero & size;
    final opening = switch (_waterId(id)) {
      0 => _koi.reveal(size, card, t),
      1 => _ripple(size, card, t),
      2 => _tide(size, t),
      _ => _heritage.reveal(id, size, card, t),
    };
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(bounds)
        ..addPath(opening, Offset.zero),
    );
    canvas.drawImageRect(
      frame,
      Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
      bounds,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  // The two translucent margins follow the branch's breeze. A single
  // textured strip replaces a full-window blur and its offscreen buffer.
  void _petalVeil(
    Canvas canvas,
    ui.Image frame,
    Size size,
    Rect card,
    double t,
  ) {
    const spans = 104, bands = 7, count = (spans + 1) * bands;
    final xy = Float32List(count * 2),
        uv = Float32List(count * 2),
        colors = Int32List(count);
    final sx = frame.width / size.width, sy = frame.height / size.height;
    final fade = 1 - _ease(t, .715, .78);
    final feather = (size.height * .08).clamp(34.0, 118.0);
    for (int i = 0; i <= spans; i++) {
      final x = size.width * i / spans;
      final (top, bottom) = SakuraPassage.edges(x, size, card, t);
      final middle = (top + bottom) * .5;
      final half = math.max(0.0, middle - top);
      final ramp = math.min(half, feather);
      final depth = 1 - _ease(half, 0, feather);
      void vertex(int row, double y, double alpha) {
        final k = i * bands + row;
        y = y.clamp(0.0, size.height);
        xy[k * 2] = x;
        xy[k * 2 + 1] = y;
        uv[k * 2] = x * sx;
        uv[k * 2 + 1] = y * sy;
        colors[k] = ((255 * alpha * fade).round() << 24) | 0xffffff;
      }

      vertex(0, 0, 1);
      vertex(1, top - ramp, 1);
      vertex(2, top + ramp, depth);
      vertex(3, middle, depth);
      vertex(4, bottom - ramp, depth);
      vertex(5, bottom + ramp, 1);
      vertex(6, size.height, 1);
    }
    final mesh = ui.Vertices.raw(
      VertexMode.triangles,
      xy,
      textureCoordinates: uv,
      colors: colors,
      indices: _curtain,
    );
    final image = ui.ImageShader(
      frame,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.low,
    );
    canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = image);
    image.dispose();
    mesh.dispose();
  }

  static final _curtain = Uint16List.fromList([
    for (var x = 0; x < 104; x++)
      for (var i = 7 * x; i < 7 * x + 6; i++) ...[
        i,
        i + 7,
        i + 1,
        i + 1,
        i + 7,
        i + 8,
      ],
  ]);

  Path _ripple(Size s, Rect card, double t) {
    final at = card.center + Offset(0, card.height * .17);
    final r = s.longestSide * 2.3 * _ease(t, .205, .78);
    return Path()
      ..addOval(Rect.fromCenter(center: at, width: 2 * r, height: 1.2 * r));
  }

  Path _tide(Size s, double t) {
    final y = s.height * (1.12 - 1.24 * _ease(t, .02, .78));
    return Path()
      ..moveTo(0, y)
      ..cubicTo(s.width * .4, y - 45, s.width * .6, y + 44, s.width, y)
      ..lineTo(s.width, s.height + 1)
      ..lineTo(0, s.height + 1)
      ..close();
  }

  void paint(
    Canvas canvas,
    String id,
    Size size,
    Rect card,
    double t,
    Color accent, {
    WaterSurface? optics,
  }) {
    if (t <= 0 || t >= 1) return;
    if (id == SakuraNightGardenSpec.backgroundId) {
      return _sakura.paint(canvas, size, card, t);
    }
    switch (_waterId(id)) {
      case 0:
        if (optics?.submerged != true) _koi.paint(canvas, size, card, t);
        return;
      case 1:
        final at = card.center + Offset(0, card.height * .17);
        return _water.impact(
          canvas,
          at,
          (card.width / 282).clamp(.9, 1.8),
          t,
          optical: optics?.hasOptics == true,
        );
      case 2:
        return _ocean(canvas, size, card, t, optics?.submerged == true);
      default:
        return _heritage.paint(canvas, id, size, card, t, accent);
    }
  }

  ({Offset p, double radius, double alpha}) _bell(Size s, Rect card, double t) {
    final scale = (s.shortestSide / 920).clamp(.68, 1.7);
    // Drift *with* the water between contractions. The bell renderer
    // provides the rest of the vertical thrust and delayed arm motion.
    final r = scale * (113 + 20 * _ease(t, .09, .75));
    final p = Offset(
      card.center.dx + scale * (32 * math.sin(4.35 * t) - 12 * t),
      s.height * (1.025 - .47 * _ease(t, .05, .97)),
    );
    return (
      p: p,
      radius: r,
      alpha: _ease(t, .12, .38) * (1 - _ease(t, .685, .978)),
    );
  }

  void _ocean(Canvas c, Size s, Rect card, double t, bool submerged) {
    final force = _ease(t, .055, .32) * (1 - _ease(t, .705, .985));
    if (force <= 0) return;
    final scale = (s.shortestSide / 920).clamp(.68, 1.7);
    final bell = _bell(s, card, t);
    final p = bell.p;
    // The bell leads the sweep. The smaller bubbles rise slightly faster
    // and spiral away from the animal rather than floating over the menus.
    final brush = Paint();
    for (var i = 0; i < 84; i++) {
      final rand = (i * .618034) % 1;
      final age = (t - .046 - .0072 * (i % 47)) / (.84 - .38 * rand);
      if (age <= 0 || age >= 1) continue;
      final cluster = i % 9;
      final x =
          p.dx +
          s.width *
              (.54 * math.sin(37.63 * cluster) +
                  .042 * math.sin(73.7 * i) +
                  .009 * math.sin((9 + rand * 8) * age + i));
      final center = Offset(
        x,
        s.height * (1.035 - age * (.64 + .31 * rand)) + (i % 3) * scale * 9,
      );
      if (center.dx < -12 ||
          center.dx > s.width + 12 ||
          center.dy > s.height + 12) {
        continue;
      }
      final k = _ease(t, .028, .787);
      final waterline = 1.14 - 1.38 * k;
      final a =
          force *
          _ease(age, 0, .24) *
          (1 - _ease(age, .65, 1)) *
          _ease(center.dy / s.height - waterline, .065, .185);
      if (a <= .01) continue;
      final rad = (.66 + 4.4 * rand * rand * rand) * scale * (1 + .22 * age);
      final oval = Rect.fromCenter(
        center: center,
        width: rad * 2.15,
        height: rad * 1.94,
      );
      brush
        ..style = PaintingStyle.fill
        ..color = const Color(0xff62cdff).withValues(alpha: .085 * a);
      c.drawOval(oval, brush);
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = .74 * scale
        ..color = const Color(0xffb3f6ff).withValues(alpha: .30 * a);
      c.drawOval(oval, brush);
      brush
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.3 * scale
        ..color = const Color(0xffedffff).withValues(alpha: .88 * a);
      c.drawArc(oval.deflate(rad * .23), 3.49, .97, false, brush);
    }
    if (!submerged) _water.jelly(c, p, bell.radius, t, bell.alpha);
  }
}
