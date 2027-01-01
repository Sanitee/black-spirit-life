import 'dart:math' as math;
import 'dart:ui' show ClipOp, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../app/state/planner_application_controller.dart';
import '../../visual/components/studio_finish.dart';
import '../../visual/visual.dart';
import '../shared/mode_item_icon.dart';

/// Local to the queue so zoom, clipping, focus and tab visibility stay intact.
/// Only explicit successful completions and restores start a flight.
class QueueFlight extends StatefulWidget {
  const QueueFlight({
    super.key,
    required this.controller,
    required this.identity,
    required this.child,
  });

  final ModeFeatureController controller;
  final Object identity;
  final Widget child;

  static _QueueFlightState? _of(BuildContext context) =>
      studioTrial && context.mounted
      ? context.findAncestorStateOfType<_QueueFlightState>()
      : null;

  static Widget anchor(
    BuildContext context,
    String name,
    Widget icon, {
    bool preview = false,
  }) {
    final owner = _of(context);
    if (owner == null) return icon;
    return KeyedSubtree(
      key: owner._anchors.putIfAbsent((
        name.toLowerCase(),
        preview,
      ), GlobalKey.new),
      child: icon,
    );
  }

  static void done(BuildContext context, String name) =>
      _of(context)?.play(name, false);
  static void undo(BuildContext context, String name) =>
      _of(context)?.play(name, true);
  static void cancel(BuildContext context) => _of(context)?.clear();

  @override
  State<QueueFlight> createState() => _QueueFlightState();
}

class _QueueFlightState extends State<QueueFlight>
    with SingleTickerProviderStateMixin {
  final _anchors = <(String, bool), GlobalKey>{};
  AnimationController? _ticker;
  AnimationController get _clock => _ticker ??=
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 510),
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) clear();
      });
  int _revision = 0;
  bool _enabled = false;
  (Size, double, TextScaler)? _metrics;
  _FlightPath? _path;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final metrics = (
      MediaQuery.sizeOf(context),
      MediaQuery.devicePixelRatioOf(context),
      MediaQuery.textScalerOf(context),
    );
    _enabled = motionAllowed(context) && TickerMode.valuesOf(context).enabled;
    if (!_enabled || _metrics != metrics) clear();
    _metrics = metrics;
  }

  @override
  void didUpdateWidget(QueueFlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity) {
      clear();
      _anchors.clear();
    }
  }

  void clear() {
    _revision++;
    if (_path == null) return;
    _clock.stop();
    setState(() => _path = null);
  }

  Rect? _bounds(String name, bool preview) {
    final host = context.findRenderObject();
    final icon = _anchors[(name.toLowerCase(), preview)]?.currentContext
        ?.findRenderObject();
    if (host is! RenderBox ||
        !host.attached ||
        !host.hasSize ||
        icon is! RenderBox ||
        !icon.attached ||
        !icon.hasSize) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      icon.getTransformTo(host),
      Offset.zero & icon.size,
    );
    if (!rect.isFinite ||
        rect.isEmpty ||
        !(Offset.zero & host.size).contains(rect.center)) {
      return null;
    }
    // ListView may retain children above or below the window for caching.
    if (!preview) {
      final viewport = RenderAbstractViewport.maybeOf(icon);
      if (viewport != null &&
          !viewport.paintBounds.contains(
            icon.localToGlobal(
              icon.size.center(Offset.zero),
              ancestor: viewport,
            ),
          )) {
        return null;
      }
    }
    return rect;
  }

  void play(String name, bool undo) {
    clear();
    if (!_enabled) return;
    final appearance = widget.controller.state.value.appearance;
    if (!appearance.tabFade || appearance.tabTransition == 'off') return;
    final start = _bounds(name, undo);
    if (start == null) return;
    final revision = _revision;
    // The successful transaction already requested layout. Resolve the real
    // target afterwards, including a wrapped header or a restored row.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_enabled || revision != _revision) return;
      final end = _bounds(name, !undo);
      if (end == null) return; // Only the first three icons fit in Completed.
      final palette = context.visualTheme.palette;
      setState(
        () => _path = _FlightPath(
          _clock,
          name,
          start,
          end,
          undo,
          palette.primaryBright,
          Color.lerp(palette.success, palette.text, .24)!,
        ),
      );
      _clock
        ..duration = Duration(
          milliseconds: switch (appearance.tabTransitionSpeed) {
            'fast' => 340,
            'slow' => 640,
            _ => 510,
          },
        )
        ..forward(from: 0);
    });
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollStartNotification>(
        onNotification: (_) {
          clear();
          return false;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (_path case final path?)
              IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    key: const ValueKey('planner-item-flight'),
                    child: CustomPaint(
                      foregroundPainter: path,
                      child: AnimatedBuilder(
                        animation: _clock,
                        child: ModeItemIcon(
                          controller: widget.controller,
                          name: path.name,
                          size: 56,
                          searchAcrossModes: true,
                        ),
                        builder: (_, icon) => path.landed
                            ? const SizedBox.shrink()
                            : Align(
                                alignment: Alignment.topLeft,
                                child: Transform.translate(
                                  offset:
                                      path.position(path.progress) -
                                      const Offset(28, 28),
                                  child: Transform.scale(
                                    scale: path.diameter / 56,
                                    child: icon,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

class _FlightPath extends CustomPainter {
  _FlightPath(
    this.clock,
    this.name,
    this.start,
    this.end,
    this.undo,
    this.from,
    this.to,
  ) : super(repaint: clock);

  final Animation<double> clock;
  final String name;
  final Rect start, end;
  final bool undo;
  final Color from, to;

  bool get landed => clock.value >= .82;
  double get progress =>
      Curves.easeInOutSine.transform((clock.value / .82).clamp(0, 1));
  double get flare => math.sin(math.pi * clock.value);
  double get diameter =>
      lerpDouble(start.width, end.width, progress)! - 5 * flare;

  Offset position(double v) {
    final head = undo ? end.center : start.center;
    final tail = undo ? start.center : end.center;
    final k = undo ? 1 - v : v;
    final u = 1 - k;
    final mid1 = head + Offset((tail.dx - head.dx) * .035, -48);
    final mid2 = tail + Offset((head.dx - tail.dx) * .28, 49);
    return head * (u * u * u) +
        mid1 * (3 * k * u * u) +
        mid2 * (3 * k * k * u) +
        tail * (k * k * k);
  }

  @override
  bool shouldRepaint(_FlightPath oldDelegate) => oldDelegate != this;

  @override
  void paint(Canvas canvas, Size size) {
    final e = progress;
    final point = position(e);
    final tint = Color.lerp(from, to, undo ? 1 - e : e)!;
    final pen = Paint()..strokeCap = StrokeCap.round;
    final rect = Rect.fromCenter(
      center: point,
      width: diameter,
      height: diameter,
    );
    canvas.clipRect(Offset.zero & size);
    if (!landed) {
      canvas.save();
      canvas.clipRect(rect.deflate(1), clipOp: ClipOp.difference);
    }
    final strength = flare;
    for (int i = 1; i <= 38; i++) {
      final seg = e - i * .013;
      if (seg + .013 <= 0) break;
      final w = (1 - i / 39) * strength;
      final a = position(math.max(0, seg));
      final b = position(seg + .013);
      for (final (width, alpha) in const [(9.0, .09), (2.0, .77)]) {
        canvas.drawLine(
          a,
          b,
          pen
            ..color = tint.withValues(alpha: w * alpha)
            ..strokeWidth = width * w,
        );
      }
      if (i % 8 == 0) {
        drawStudioSpark(
          canvas,
          a + Offset(0, math.sin(i * 1.23) * 8 * strength),
          2 + 4 * w,
          tint,
          w,
        );
      }
    }
    drawStudioSpark(canvas, point, 1, tint, strength, glow: diameter * 1.08);
    pen.style = PaintingStyle.stroke;
    if (!landed) {
      canvas.restore();
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(diameter * .115)),
        pen
          ..color = tint.withValues(alpha: strength)
          ..strokeWidth = 1.5,
      );
      drawStudioSpark(canvas, rect.topRight, 8 * strength, tint, strength);
    } else {
      final k = (clock.value - .82) / .18;
      canvas.drawCircle(
        end.center,
        end.width * .60 + k * 13,
        pen
          ..color = tint.withValues(alpha: .67 * (1 - k))
          ..strokeWidth = 1.25,
      );
    }
  }
}
