import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/update/beta_update_indicator.dart';
import '../../visual/components/studio_finish.dart';

/// The welcome scene orbits freely. Once a plan is selected the ring
/// moves only on progress changes. The smoke keeps its own paint layer.
class AssistantSpirit extends StatefulWidget {
  const AssistantSpirit({
    super.key,
    required this.size,
    required this.gold,
    required this.green,
    required this.light,
    this.steps = 0,
    this.completed = 0,
  }) : assert(steps >= 0 && completed >= 0 && completed <= steps);

  final double size;
  final Color gold, green, light;
  final int steps, completed;

  @override
  State<AssistantSpirit> createState() => _AssistantSpiritState();
}

class _AssistantSpiritState extends State<AssistantSpirit>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController.unbounded(
    vsync: this,
    value: widget.completed.toDouble(),
  );
  bool _moving = false;

  void _sync() {
    _clock.value = widget.completed.toDouble();
    if (_moving && widget.steps == 0) {
      _clock.repeat(min: 0, max: 1, period: const Duration(seconds: 16));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final live = TickerMode.valuesOf(context).enabled && motionAllowed(context);
    if (_moving == live) return;
    _moving = live;
    _sync();
  }

  @override
  void didUpdateWidget(AssistantSpirit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.steps != oldWidget.steps) {
      _sync();
    } else if (widget.completed != oldWidget.completed) {
      if (_moving) {
        // animateTo starts where the previous sweep actually reached, even
        // when Undo or another Done interrupts it.
        _clock.animateTo(
          widget.completed.toDouble(),
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
        );
      } else {
        _sync();
      }
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rest = Image.asset(
      BetaUpdateIndicator.still,
      excludeFromSemantics: true,
    );
    final smoke = RepaintBoundary(
      child: _moving
          ? Image.asset(
              BetaUpdateIndicator.loop,
              frameBuilder: (_, child, frame, _) =>
                  frame == null ? rest : child,
              gaplessPlayback: true,
            )
          : rest,
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(
            painter: widget.steps == 0
                ? _Stardial(_clock, widget.gold, widget.green, widget.light)
                : AssistantStepPainter(
                    _clock,
                    widget.steps,
                    widget.gold,
                    widget.green,
                    widget.light,
                  ),
            child: Padding(
              padding: EdgeInsets.all(widget.size * .066),
              child: widget.steps == 0
                  ? smoke
                  : AnimatedBuilder(
                      animation: _clock,
                      child: smoke,
                      builder: (_, child) => Transform.scale(
                        scale:
                            1 + .105 * math.sin(math.pi * (_clock.value % 1)),
                        child: child,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Stardial extends CustomPainter {
  _Stardial(this.orbit, this.gold, this.green, this.light)
    : super(repaint: orbit);
  final Animation<double> orbit;
  final Color gold, green, light;
  static const turn = math.pi * 2;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final r = size.shortestSide * .42;
    final center = size.center(Offset.zero);
    canvas.translate(center.dx, center.dy);
    final t = turn * orbit.value;
    final paint = Paint();
    final circle = Rect.fromCircle(center: Offset.zero, radius: r);
    paint.shader = RadialGradient(
      colors: [
        light.withAlpha(116),
        green.withAlpha(56 + (math.sin(t * 3) * 11).round()),
        light.withAlpha(0),
      ],
      stops: const [0, .54, 1],
    ).createShader(circle.inflate(r * .16));
    canvas.drawCircle(Offset.zero, r * 1.16, paint);
    paint.shader = null;
    paint.style = PaintingStyle.stroke;
    paint.color = light.withAlpha(98);
    canvas.drawCircle(Offset.zero, r * .91, paint);
    paint.color = gold.withAlpha(154);
    canvas.drawCircle(Offset.zero, r, paint);
    paint.color = gold.withAlpha(95);
    for (int i = 0; i < 60; i++) {
      final a = turn * i / 60;
      canvas.drawLine(
        Offset.fromDirection(a, r * 1.027),
        Offset.fromDirection(a, r * (i % 5 == 0 ? 1.09 : 1.047)),
        paint,
      );
    }
    for (int i = 0; i < 4; i++) {
      paint.color = gold.withAlpha(191);
      canvas.drawArc(
        circle.deflate(r * .043),
        i * turn / 4 + t,
        .45,
        false,
        paint,
      );
    }
    paint.style = PaintingStyle.fill;
    for (int i = 0; i < 4; i++) {
      _star(
        canvas,
        paint,
        Offset.fromDirection(i * turn / 4, r),
        r * .095,
        gold,
      );
    }
    for (int i = 0; i < 14; i++) {
      final a = i * 2.39 + t * (i.isEven ? 1 : -1);
      final pos = Offset.fromDirection(
        a,
        r * (.83 + .29 * math.sin(i * 17 + t * 2)),
      );
      _star(
        canvas,
        paint,
        pos,
        r * (.028 + .019 * math.sin(t * 5 + i)),
        i % 3 == 0 ? green : light,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Stardial old) =>
      old.orbit != orbit ||
      old.gold != gold ||
      old.green != green ||
      old.light != light;
}

/// The value is completed steps. On interruption, start the next tween at
/// the current displayed value. Use the same theme values as _Stardial.
class AssistantStepPainter extends CustomPainter {
  AssistantStepPainter(
    this.completed,
    this.count,
    this.gold,
    this.green,
    this.light,
  ) : assert(count > 0),
      super(repaint: completed);
  final Animation<double> completed;
  final int count;
  final Color gold, green, light;
  static const tau = math.pi * 2;
  int slots(double r) => tau * r / count < 10 ? 1 : count;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    final r = size.shortestSide * .42;
    c.translate(size.width / 2, size.height / 2);
    final center = Rect.fromCircle(center: Offset.zero, radius: r);
    final n = slots(r),
        raw = completed.value.clamp(0.0, count.toDouble()),
        v = raw * n / count;
    final a = tau / n, gap = n == 1 ? 0.0 : math.min(a * .36, 12.0 / r);
    final angle = v * a - math.pi / 2;
    final flare = math.sin((raw - raw.floor()) * math.pi);
    final p = Paint()..isAntiAlias = true;
    final current = raw >= count ? green : gold;
    p.shader = RadialGradient(
      colors: [light.withAlpha(106), green.withAlpha(57), current.withAlpha(0)],
      stops: const [0, .67, 1],
    ).createShader(center.inflate(r * .16));
    c.drawCircle(Offset.zero, r * 1.16, p);
    p
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..color = gold.withAlpha(115);
    c.drawCircle(Offset.zero, r * .87, p);
    c.drawCircle(Offset.zero, r * 1.095, p);
    p.strokeCap = StrokeCap.round;
    final w = math.min(4.0, r * .063);
    for (int i = 0; i < n; i++) {
      final start = i * a - math.pi / 2 + gap / 2;
      final length = a - gap;
      final u = (v - i).clamp(0.0, 1.0);
      final next = i == v.floor();
      if (next && n > 1) {
        p
          ..strokeWidth = r * .16
          ..color = gold.withAlpha(49);
        c.drawArc(center, start, length, false, p);
        p
          ..strokeWidth = 1.1
          ..color = gold;
        c.drawArc(center.deflate(r * .088), start, length, false, p);
      }
      p
        ..strokeWidth = next ? w : 1.55
        ..color = next ? gold : light.withAlpha(86);
      c.drawArc(center, start, length, false, p);
      if (u > 0) {
        p
          ..color = green.withAlpha(56)
          ..strokeWidth = w * 1.9;
        c.drawArc(center, start, length * u, false, p);
        p
          ..color = green
          ..strokeWidth = w;
        c.drawArc(center, start, length * u, false, p);
      }
    }
    p.style = PaintingStyle.fill;
    if (n <= 12 && n > 1) {
      for (int i = 0; i < n; i++) {
        _star(
          c,
          p,
          Offset.fromDirection(a * i - math.pi / 2, r),
          r * .064,
          i <= v ? green : gold,
        );
      }
    }
    final lead = Offset.fromDirection(angle, r);
    final glow = Rect.fromCircle(
      center: lead,
      radius: r * (.21 + .065 * flare),
    );
    p.shader = RadialGradient(
      colors: [current.withAlpha(209), current.withAlpha(0)],
    ).createShader(glow);
    c.drawOval(glow, p);
    p.shader = null;
    _star(c, p, lead, r * (.116 + .06 * flare), const Color(0xfffff9e9));
    if (flare > .01) {
      for (int j = 0; j < 7; j++) {
        final d = Offset.fromDirection(
          angle - .1 * j,
          r * (.78 + .07 * (j % 3)),
        );
        _star(c, p, d, r * .045 * flare, j.isEven ? gold : green);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(AssistantStepPainter old) =>
      old.count != count ||
      old.completed != completed ||
      old.gold != gold ||
      old.green != green ||
      old.light != light;
}

void _star(Canvas c, Paint p, Offset offset, double side, Color color) {
  p.color = color;
  c.save();
  c.translate(offset.dx, offset.dy);
  c.scale(side);
  c.drawPath(
    Path()
      ..moveTo(0, -1)
      ..quadraticBezierTo(.1, -.12, .7, 0)
      ..quadraticBezierTo(.1, .12, 0, 1)
      ..quadraticBezierTo(-.1, .12, -.7, 0)
      ..quadraticBezierTo(-.1, -.12, 0, -1)
      ..close(),
    p,
  );
  c.restore();
}
