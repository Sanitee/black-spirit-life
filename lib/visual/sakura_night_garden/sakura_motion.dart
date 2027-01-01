import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../domain/state/sakura_motion_settings.dart';

part 'sakura_garden.dart';
part 'sakura_paint.dart';

/// One clock for the visible planner. Only the decorative layers repaint.
class SakuraMotionHost extends StatefulWidget {
  const SakuraMotionHost({
    super.key,
    required this.active,
    required this.settings,
    required this.child,
  });
  final bool active;
  final ValueListenable<SakuraMotionSettings> settings;
  final Widget child;
  @override
  State<SakuraMotionHost> createState() => _SakuraMotionHostState();
}

class _SakuraMotionHostState extends State<SakuraMotionHost>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _lifecycle;
  _Garden? _garden;
  Duration? _last;
  bool _loading = false, _visible = false, _enabled = false;
  bool _hidden =
      SchedulerBinding.instance.lifecycleState == AppLifecycleState.hidden;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_changed);
    _lifecycle = AppLifecycleListener(
      onHide: () => _hide(true),
      onShow: () => _hide(false),
    );
  }

  void _hide(bool hidden) {
    _hidden = hidden;
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(SakuraMotionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settings != oldWidget.settings) {
      oldWidget.settings.removeListener(_changed);
      widget.settings.addListener(_changed);
    }
    _sync();
  }

  void _changed() {
    final before = _enabled;
    _sync();
    if (_enabled && widget.settings.value.paused) {
      _garden?.refreshStill(widget.settings.value);
    }
    if (before != _enabled) setState(() {});
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final garden = await _Garden.load(widget.settings);
      if (!mounted) {
        garden.dispose();
        return;
      }
      setState(() => _garden = garden);
      _sync();
    } catch (error) {
      // Keep the original still illustration if the optional art cannot load.
      debugPrint('Sakura motion unavailable: $error');
    } finally {
      _loading = false;
    }
  }

  void _sync() {
    final settings = widget.settings.value;
    _enabled = widget.active && _visible && settings.animated;
    if (_enabled && !_hidden && _garden == null && !_loading) _load();
    final running = _enabled && !_hidden && !settings.paused && _garden != null;
    if (running && !_ticker.isActive) {
      _last = null;
      _ticker.start();
    } else if (!running && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - (_last ?? elapsed)).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt > 0) _garden!.advance(min(dt, .06), widget.settings.value);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_changed);
    _lifecycle.dispose();
    _ticker.dispose();
    _garden?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _MotionScope(garden: _enabled ? _garden : null, child: widget.child);
}

class _MotionScope extends InheritedWidget {
  const _MotionScope({required this.garden, required super.child});
  final _Garden? garden;
  @override
  bool updateShouldNotify(_MotionScope oldWidget) => oldWidget.garden != garden;
}

enum SakuraLayer { branch, petals, queue, need }

class SakuraDecoration extends StatelessWidget {
  const SakuraDecoration(
    this.layer, {
    super.key,
    this.child = const SizedBox.expand(),
  });
  final SakuraLayer layer;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final garden = context
        .dependOnInheritedWidgetOfExactType<_MotionScope>()
        ?.garden;
    if (garden == null ||
        !TickerMode.valuesOf(context).enabled ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final painting = IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: ValueKey('sakura-motion-${layer.name}'),
          painter: _SakuraPainter(garden, layer),
          isComplex: true,
          willChange: true,
          child: const SizedBox.expand(),
        ),
      ),
    );
    if (layer == SakuraLayer.queue || layer == SakuraLayer.need) {
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          Positioned(top: -37, bottom: -8, left: 0, right: 0, child: painting),
        ],
      );
    }
    return painting;
  }
}

/// A time-addressable pose of the existing garden for short theme changes.
/// Its rig is independent of the continuous, user-controlled garden clock.
class SakuraPassageArt {
  SakuraPassageArt._(this._image, Map data)
    : _buds = [for (final List row in data['buds']) row.cast<int>()],
      _branch = _Joint.rig(data['branch']),
      _petals = [
        for (final List row in data['petals'])
          _Sprite(row[2], width: _n(row[0]), height: _n(row[1])),
      ] {
    final random = Random(107);
    _cast = List.generate(
      48,
      (i) => _Petal(random, i % _petals.length, 1, 1, Offset.zero, 0),
    );
  }

  final ui.Image _image;
  final List<List<int>> _buds;
  final List<_Joint> _branch;
  final List<_Sprite> _petals;
  final _Mesh _mesh = _Mesh();
  final Matrix4 _project = Matrix4.identity();
  final Matrix4 _joint = Matrix4.identity();
  late final List<_Petal> _cast;
  late final ui.ImageShader _shader = _texture(_image);
  ui.Image? _softImage;
  ui.ImageShader? _soft;
  final _near = <_Sprite>[];

  static ui.ImageShader _texture(ui.Image image) => ui.ImageShader(
    image,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.low,
  );

  static Future<SakuraPassageArt> load() async {
    const path = 'assets/sakura/botanicals/sakura-motion';
    final data = jsonDecode(await rootBundle.loadString('$path.json')) as Map;
    final bytes = await rootBundle.load('$path.png');
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(bytes));
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final art = SakuraPassageArt._(image, data);
        art._release();
        try {
          await art._prepareForeground();
        } catch (error) {
          // The sharp sprites remain usable if an offscreen decode fails.
          art._softImage?.dispose();
          art._softImage = null;
          art._near.clear();
          debugPrint('Sakura close-up unavailable: $error');
        }
        return art;
      } catch (_) {
        image.dispose();
        rethrow;
      }
    } finally {
      codec.dispose();
    }
  }

  // Defocus just two large petals once. The soft margin travels and bends
  // with the mesh. No per-frame blur or screen-size offscreen surface.
  Future<void> _prepareForeground() async {
    final recording = ui.PictureRecorder();
    final canvas = Canvas(recording);
    final brush = Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: 2.45,
        sigmaY: 2.45,
        tileMode: TileMode.decal,
      );
    for (final i in [7, 5]) {
      final s = _petals[i % _petals.length];
      final left = _near.length * 96;
      final center = Offset(48.0 + left, 48);
      final scale = 56 / s.width;
      canvas.drawImageRect(
        _image,
        Rect.fromLTWH(s.u, s.v, s.w, s.h),
        Rect.fromLTWH(
          center.dx + s.left * scale,
          center.dy + s.top * scale,
          s.w * scale,
          s.h * scale,
        ),
        brush,
      );
      _near.add(
        _Sprite([left + 8, 8, 80, 80, -12, -12], width: 56, height: 56),
      );
    }
    final picture = recording.endRecording();
    try {
      _softImage = await picture.toImage(192, 96);
      _soft = _texture(_softImage!);
    } finally {
      picture.dispose();
    }
  }

  // A damped flex travels from the supporting stem to each flower. The
  // painter and the petal release simulation use the same pose function.
  static double _gust(double t) {
    final x = t - .172;
    return x <= 0 ? 0 : sin(x * 19.4) * exp(-6.5 * x) * _smooth(x / .058);
  }

  static double _budScale(_Joint joint, double t) {
    if (joint.role != 2) return 1;
    final height = ((1143 - joint.y) / 1050).clamp(0, 1);
    final open = _smooth((t - .108 * height - .012) / .151);
    final released = _smooth((t - .264 - .04 * height) / .154);
    return .57 + .43 * open - .085 * released;
  }

  double _poseTime = 0;

  void _pose(double t) {
    _poseTime = t;
    final open = _smooth(t / .294);
    final wind = _gust(t);
    final scale = .066 + .331 * open + .014 * wind;
    _project
      ..setIdentity()
      ..setTranslationRaw(7, 243 + 14 * open, 0)
      ..rotateZ(.366 * open + .097 * wind)
      ..scaleByDouble(scale, scale, scale, 1)
      ..translateByDouble(-14, -1143, 0, 1);
    for (final joint in _branch) {
      final height = ((1143 - joint.y) / 1050).clamp(0, 1);
      final lag = t - .066 * height - .011 * joint.role;
      final bend = _gust(lag);
      final cross = _gust(lag - .043);
      final detail =
          sin(lag * joint.rate * 33 + joint.phase) *
          open *
          exp(-4.3 * max(0.0, t - .307));
      final roll = joint.angle * (1.71 * bend + .29 * detail);
      joint.pose(
        joint.angle * (.79 * cross + .25 * detail),
        joint.angle * (1.09 * bend - .39 * detail),
        roll - (1 - _budScale(joint, t)) * .225,
      );
    }
  }

  void branch(Canvas canvas, double t, double alpha) {
    _pose(t);
    if (alpha < .001) return;
    for (final joint in _branch) {
      final extent = _budScale(joint, t);
      _joint
        ..setFrom(_project)
        ..multiply(joint.matrix)
        ..scaleByDouble(extent, extent, extent, 1);
      _mesh.sprite(joint.sprite, _joint, opacity: alpha);
    }
    _mesh.draw(canvas, _shader);
  }

  // At each release take the moving blossom's position and velocity. After
  // release no projected motion of the branch can tug a petal back to it.
  final _flights = <_Flight>[];
  void _release() {
    final random = Random(5827);
    const interval = .011;
    var previous = <Offset>[];
    for (int tick = 0; tick <= 24; tick++) {
      final t = .152 + interval * tick;
      _pose(t);
      final now = List.generate(_buds.length, bud);
      if (tick > 0) {
        final count = (2.0 + 4.0 * sin(pi * tick / 24)).round();
        for (int i = 0; i < count; i++) {
          final k = random.nextInt(now.length);
          final index = _flights.length;
          final p = _cast[index % _cast.length];
          final current = now[k];
          _flights.add(
            _Flight(
              index,
              p,
              random,
              t,
              k,
              current,
              (current - previous[k]) / (2.05 * interval),
            ),
          );
        }
      }
      previous = now;
    }
    _flights.sort((a, b) => a.depth.compareTo(b.depth));
  }

  void drift(Canvas canvas, Size size, Rect card, double t, double scale) {
    for (final p in _flights) {
      final age = t - p.born;
      if (age <= -.024 || t >= p.end) continue;
      final attached = age < 0;
      final index = max(0.0, age * _Flight.rate);
      final sample = index.floor();
      final mix = index - sample;
      final base = sample * _Flight.stride;
      double at(int n) {
        final a = p.track[base + n];
        return a + (p.track[base + n + _Flight.stride] - a) * mix;
      }

      final start = attached ? bud(p.bud) : p.anchor;
      final pos = Offset(
        card.left + card.width * start.dx / 420 + size.width * at(0),
        card.top + card.height * start.dy / 263 + size.height * at(1),
      );
      final span = _smooth(age / .184);
      final width = scale * p.width * (.41 + .59 * span) * at(2);
      final opacity =
          _smooth((age + .024) / .039) * _smooth((p.end - t) / .148);
      final light = .55 + .41 * p.depth;
      if (pos.dx < -width ||
          pos.dx > size.width + width ||
          pos.dy < -width ||
          pos.dy > size.height + width) {
        continue;
      }
      petal(canvas, p.id, at(3), pos, width, opacity * light, wind: at(4));
    }
  }

  Offset bud(int i) {
    final row = _buds[i % _buds.length];
    final joint = _branch[row[0]];
    final extent = _budScale(joint, _poseTime);
    final point = MatrixUtils.transformPoint(
      joint.matrix,
      Offset((row[1] - joint.x) * extent, (row[2] - joint.y) * extent),
    );
    return MatrixUtils.transformPoint(_project, point);
  }

  // A soft key light lifts only the faces turned to the sky. The source
  // petals already contain painted veins and pale edges, keep that contrast.
  static const _sun = ColorFilter.matrix([
    1.23,
    0,
    0,
    0,
    5,
    0,
    1.35,
    0,
    0,
    7,
    0,
    0,
    1.45,
    0,
    9,
    0,
    0,
    0,
    1,
    0,
  ]);

  void petal(
    Canvas canvas,
    int i,
    double time,
    Offset at,
    double width,
    double alpha, {
    double wind = 0,
    bool near = false,
  }) {
    if (alpha < .005) return;
    if (_mesh._vertices + 2 * (_Mesh._bands + 1) > _Mesh._capacity) {
      flush(canvas, near: near);
    }
    final p = _cast[i % _cast.length];
    final s = near && _soft != null
        ? _near[i % _near.length]
        : _petals[p.texture];
    final f = p.flutter(time);
    final turn = p.phi + wind + p.spin * time * .58 + .73 * sin(f - .54);
    final roll = _roll(p, time, f);
    _joint
      ..setIdentity()
      ..setTranslationRaw(at.dx, at.dy, 0)
      ..rotateZ(turn)
      ..rotateY(_yaw(f))
      ..rotateX(roll);
    final facing = _joint.storage[10].abs();
    final top = _joint.storage[5];
    final scale = width / s.width;
    _joint.scaleByDouble(scale, scale, scale, 1);
    final begin = _mesh._vertices;
    _mesh.sprite(
      s,
      _joint,
      arc: .123 + .031 * sin(3.17 * time + p.phi),
      opacity: alpha * (.79 + .21 * facing),
    );
    final exposure = .74 + .14 * cos(roll - .47);
    for (int j = 0; j <= _Mesh._bands; j++) {
      final u = 1 - 2 * j / _Mesh._bands;
      final edge = (.19 * top * u + .11 * u * u);
      final brightness = (exposure + edge).clamp(.53, 1.0);
      final r = (255 * (.52 + .48 * brightness)).round();
      final g = (255 * brightness).round();
      final b = (255 * (.13 + .87 * brightness)).round();
      final row = begin + j * 2;
      final color = (_mesh._rgba[row] & 0xff000000) | (r << 16) | (g << 8) | b;
      _mesh._rgba[row] = _mesh._rgba[row + 1] = color;
    }
  }

  void flush(Canvas canvas, {bool near = false}) {
    _mesh._paint.colorFilter = _sun;
    _mesh.draw(canvas, near && _soft != null ? _soft! : _shader);
    _mesh._paint.colorFilter = null;
  }

  void dispose() {
    _soft?.dispose();
    _softImage?.dispose();
    _shader.dispose();
    _image.dispose();
  }
}

/// A short fixed-step trajectory in viewport fractions. The normal of the
/// same curved mesh used in the draw determines drag and lateral flutter.
/// Bake once on warm-up, interpolate on demand even when the clock seeks.
class _Flight {
  _Flight(
    this.id,
    _Petal p,
    Random random,
    this.born,
    this.bud,
    this.anchor,
    Offset initial,
  ) : depth = random.nextDouble(),
      end = .818 + .182 * random.nextDouble() {
    width = 10 + depth * depth * 23 + random.nextDouble() * 4;
    // The branch shelters its lower blossoms. Its tips catch the full
    // breeze, while the last few releases fall in its wake.
    final reverse = anchor.dx + random.nextDouble() * 97 < 197;
    final exposure =
        (.48 + .52 * _smooth((anchor.dx - 68) / 210)) *
        (1 - .41 * _smooth((born - .26) / .16));
    final force = (.63 + .60 * random.nextDouble()) * exposure;
    final cross = reverse ? -.75 : 1.0;
    final lift = (.53 + .50 * random.nextDouble()) * exposure;
    final gravity = 3.17 + 2.46 * random.nextDouble();
    final phase = p.phi;
    final rotation = 1.28 + random.nextDouble() * 1.14;
    const dt = 2.05 / rate;
    double x = 0, y = 0, z = .0;
    double vx = initial.dx / 1580 * .71, vy = initial.dy / 980 * .71;
    double heading = 0, spin = 0;
    final length = ((end - born) * rate).ceil() + 2;
    track = Float32List(length * stride);
    for (int k = 0; k < length; k++) {
      final at = k * stride;
      track[at] = x;
      track[at + 1] = y;
      track[at + 2] = 1 + z * .44;
      track[at + 3] = spin;
      track[at + 4] = heading;
      final age = k * dt;
      final local = age + 1.16 * (born - .248);
      final f = p.flutter(spin);
      final normal = cos(_roll(p, spin, f)).abs() * cos(_yaw(f));
      final pulse =
          _smooth((local + .092) / .195) * _smooth((.814 - local) / .579);
      final front = local - .25 * cross * x - .076 * y;
      final curl = sin(7.81 * front - .44);
      final wake = sin(4.44 * age + phase) + .31 * cos(9.71 * age + p.phase);
      final gust = force * pulse * cross;
      final airX = gust * (1.04 + .54 * curl) + .061 + .077 * wake;
      final airY =
          -lift *
              (reverse ? .66 : 1) *
              pulse *
              (.53 + .66 * cos(front * 9.85)) +
          .17 * cos(8.7 * age + p.phase) +
          .18 * _smooth((local - .21) / .295);
      final drag = 5.1 + 6.6 * normal;
      final slip = .144 * sin(f) * (.57 + .86 * normal);
      vx += (airX + slip - vx) * drag * dt;
      vy += (gravity + (airY - vy) * drag) * dt;
      x += vx * dt;
      y += vy * dt;
      z += ((depth - .21) * 1.12 + .56 * wake - z) * dt * 1.73;
      heading += (.69 * vx - .28 * vy + .33 * wake - heading) * dt * 6.2;
      spin += rotation * (.72 + .62 * pulse + .26 * vy.abs()) * dt;
    }
  }
  static const int rate = 124, stride = 5;
  final int id, bud;
  final double depth, born, end;
  final Offset anchor;
  late final double width;
  late final Float32List track;
}

double _roll(_Petal p, double time, double f) {
  final bank = sin(f) + .17 * sin(2.17 * f + .61);
  return p.phase + p.flips * time * .59 + 1.03 * bank;
}

double _yaw(double f) => .48 * cos(f - .81);
