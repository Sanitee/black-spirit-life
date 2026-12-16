import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';

import 'water_dynamics.dart';

part 'deep_sea.dart';
part 'water_emblem.dart';
part 'koi_pond.dart';
part 'stillwater.dart';

/// The native, moving edition of each illustrated water backdrop.
/// The sidebar art is anchored at the bottom, the workspace at the top.
class WaterScenery extends StatelessWidget {
  const WaterScenery({
    super.key,
    required this.spec,
    required this.rail,
    this.speed = 1,
    this.strength = 1,
    this.paused = false,
  });

  final ThemeSpec spec;
  final bool rail;
  final double speed;
  final double strength;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final id = spec.id;
    final side = rail ? 'rail' : 'pond';
    final reduced = MediaQuery.disableAnimationsOf(context);
    final poster = Image.asset(
      'assets/water/$id-$side.webp',
      fit: BoxFit.cover,
      alignment: rail ? Alignment.bottomCenter : Alignment.topCenter,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    return IgnorePointer(
      child: ColoredBox(
        color: spec.palette.canvasDeep,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (reduced)
              poster
            else
              _LiveWater(
                key: ValueKey((id, rail)),
                id: id,
                side: side,
                speed: speed,
                strength: strength,
                paused: paused,
                poster: poster,
              ),
            if (rail)
              ColoredBox(
                color: spec.palette.canvasDeep.withAlpha(
                  id == 'blue-below' ? 82 : 15,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Transparent art shared by the update bay and the wider loading screen.
class WaterEmblem extends StatelessWidget {
  const WaterEmblem({super.key, required this.spec, required this.still});
  final ThemeSpec spec;
  final bool still;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.contain,
    child: SizedBox.square(
      dimension: 512,
      child: _LiveWater(
        key: ValueKey('water-stage-${spec.id}'),
        id: spec.id,
        side: 'stage',
        speed: 1,
        strength: 1,
        paused: still || MediaQuery.disableAnimationsOf(context),
        poster: const SizedBox.shrink(),
      ),
    ),
  );
}

class _LiveWater extends StatefulWidget {
  const _LiveWater({
    super.key,
    required this.id,
    required this.side,
    required this.speed,
    required this.strength,
    required this.paused,
    required this.poster,
  });

  final String id;
  final String side;
  final double speed;
  final double strength;
  final bool paused;
  final Widget poster;

  @override
  State<_LiveWater> createState() => _LiveWaterState();
}

class _LiveWaterState extends State<_LiveWater>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _time = ValueNotifier<double>(0);
  final _layers = <String, ImageInfo>{};
  late final _motion = WaterDynamics(
    widget.paused ? 243 : math.Random().nextInt(0x7fffffff),
  );
  late final _stage = widget.side == 'stage';
  final _listeners = <String, (ImageStream, ImageStreamListener)>{};
  late final _ticker = createTicker(_tick);
  late final _rail = widget.side == 'rail';
  late final _art = <String, String>{
    if (_stage && widget.id != 'blue-below') ...{
      'pad': 'water-lily.png',
      'flower': 'lotus.png',
    },
    if (!_stage) 'base': '${widget.id}-base-${widget.side}.webp',
    if (!_stage && widget.id == 'stillwater')
      'shore': 'stillwater-shore-${widget.side}.webp',
    if (widget.id == 'koi-rain') ...{
      'gold': 'koi-gold.png',
      'red': 'koi-red.png',
      'fin': 'koi-fin.png',
      if (!_stage) 'leaves': 'koi-leaves-${widget.side}.webp',
      if (!_stage) 'light': 'koi-light-${widget.side}.webp',
    },
  };
  Duration _last = Duration.zero;
  bool _visible = true;
  bool _enabled = true;
  ui.FragmentShader? _surface;
  Future<void> _loadSurface() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/stillwater.frag',
      );
      if (mounted) setState(() => _surface = program.fragmentShader());
    } on Exception catch (error) {
      // The canvas-only version also works on hosts without runtime effects.
      debugPrint('Stillwater reflection unavailable: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_stage && widget.id == 'stillwater') {
      if (widget.paused) _time.value = .77;
      _loadSurface();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(_LiveWater oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _sync();
  }

  void _sync() {
    final playing = _visible && _enabled && !widget.paused && widget.speed > 0;
    if (!playing) {
      _ticker.stop();
      _last = Duration.zero;
      if (!_stage) {
        _detach();
        return;
      }
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
    if (_listeners.isNotEmpty) return;
    final config = createLocalImageConfiguration(context);
    for (final entry in _art.entries) {
      final stream = AssetImage('assets/water/${entry.value}').resolve(config);
      final listener = ImageStreamListener((info, sync) {
        final ready = _layers.length == _art.length;
        _layers[entry.key]?.dispose();
        _layers[entry.key] = info;
        if (!ready && _layers.length == _art.length && !sync) setState(() {});
      });
      _listeners[entry.key] = (stream, listener);
      stream.addListener(listener);
    }
  }

  void _detach() {
    for (final (stream, listener) in _listeners.values) {
      stream.removeListener(listener);
    }
    _listeners.clear();
  }

  void _tick(Duration elapsed) {
    final delta = (elapsed - _last).inMicroseconds;
    if (delta <= 0) return;
    _last = elapsed;
    _time.value += math.min(100000, delta) * 1e-6 * widget.speed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _surface?.dispose();
    _detach();
    for (final layer in _layers.values) {
      layer.dispose();
    }
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_layers.length != _art.length) return widget.poster;
    return RepaintBoundary(
      child: CustomPaint(
        willChange: true,
        painter: _WaterPainter(
          widget.id,
          _rail,
          widget.strength,
          _time,
          _layers,
          _motion,
          _stage,
          _surface,
        ),
      ),
    );
  }
}

const _height = 848.0;
const _tau = 2 * math.pi;

double _ease(double u) => smoothStep(u);

Color _fade(int rgb, double opacity) =>
    Color(rgb | (opacity.clamp(0.0, 1.0) * 255).round() << 24);

/// Draw the original texture through a triangle mesh. Texture coordinates
/// are in physical image pixels, positions in illustration coordinates.
void _mesh(
  Canvas c,
  ui.Image image,
  Float32List positions,
  Float32List uv, {
  Uint16List? indices,
  double alpha = 1,
}) {
  final vertices = ui.Vertices.raw(
    indices == null ? ui.VertexMode.triangleStrip : ui.VertexMode.triangles,
    positions,
    textureCoordinates: uv,
    indices: indices,
  );
  final shader = ui.ImageShader(
    image,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.low,
  );
  c.drawVertices(
    vertices,
    BlendMode.srcOver,
    Paint()
      ..shader = shader
      ..color = _fade(0xffffff, alpha),
  );
  vertices.dispose();
  shader.dispose();
}

class _WaterPainter extends CustomPainter {
  _WaterPainter(
    this.id,
    this.rail,
    this.strength,
    this.time,
    this.layers,
    this.motion,
    this.stage,
    this.surface,
  ) : super(repaint: time);

  final String id;
  final bool rail;
  final double strength;
  final ValueNotifier<double> time;
  final Map<String, ImageInfo> layers;
  final WaterDynamics motion;
  final bool stage;
  final ui.FragmentShader? surface;
  double get width => rail ? 214 : 1046;
  double get t => time.value;
  ui.Image texture(String name) => layers[name]!.image;

  void layer(Canvas c, String name, {Rect? rect, double alpha = 1}) {
    final image = texture(name);
    c.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect ?? Rect.fromLTWH(0, 0, width, _height),
      Paint()
        ..color = _fade(0xffffff, alpha)
        ..filterQuality = FilterQuality.low,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (stage) {
      canvas.save();
      canvas.scale(size.width / 512, size.height / 512);
      _emblem(canvas);
      canvas.restore();
      return;
    }
    final scale = math.max(size.width / width, size.height / _height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      (size.width - width * scale) / 2,
      rail ? size.height - _height * scale : 0,
    );
    canvas.scale(scale);
    switch (id) {
      case 'stillwater':
        _lake(canvas);
      case 'koi-rain':
        layer(canvas, 'base');
        _pond(canvas);
      case 'blue-below':
        layer(canvas, 'base');
        _sea(canvas);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaterPainter oldDelegate) =>
      surface != oldDelegate.surface ||
      strength != oldDelegate.strength ||
      rail != oldDelegate.rail ||
      id != oldDelegate.id ||
      time != oldDelegate.time;
}
