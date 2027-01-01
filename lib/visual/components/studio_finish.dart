import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../foundations/theme_spec.dart';

const studioTrial = bool.fromEnvironment('BSL_ATELIER_TRIAL', defaultValue: true);

bool motionAllowed(BuildContext context) =>
    !MediaQuery.disableAnimationsOf(context) &&
    !MediaQuery.accessibleNavigationOf(context) &&
    (ThemeSpecScope.maybeOf(context)?.motion.interactionDuration !=
        Duration.zero);

/// Retain a single copy of each live page. No page snapshots or animated lists.
class StudioEntrance extends StatefulWidget {
  const StudioEntrance({
    super.key,
    required this.page,
    required this.child,
    this.active = true,
    this.distance = 12,
    this.enabled = true,
  });
  final Object page;
  final Widget child;
  final double distance;
  final bool active;
  final bool enabled;
  @override
  State<StudioEntrance> createState() => _StudioEntranceState();
}

class _StudioEntranceState extends State<StudioEntrance>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 350),
  );
  bool _ready = false;
  bool _firstFrame = true;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ready = studioTrial && motionAllowed(context);
    if (_firstFrame && _ready && widget.enabled && widget.active) {
      _clock.forward(from: 0);
    }
    _firstFrame = false;
    if (!_ready && _clock.value != 1) _clock.value = 1;
  }

  @override
  void didUpdateWidget(StudioEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active || !_ready || !widget.enabled) {
      if (_clock.value != 1) _clock.value = 1;
    } else if (!oldWidget.active || oldWidget.page != widget.page) {
      _clock.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: widget.child,
    builder: (context, child) {
      final rest = 1 - Curves.easeOutQuart.transform(_clock.value);
      // The layer is opaque at rest. The map can keep its own camera motion.
      return Transform.translate(
        offset: Offset(0, widget.distance * rest),
        child: Opacity(opacity: 1 - .39 * rest, child: child),
      );
    },
  );
}

void _glint(
  Canvas canvas,
  Offset at,
  double width,
  double height,
  Color color,
) {
  final x = at.dx, y = at.dy;
  final path = Path()
    ..moveTo(x, y - height)
    ..quadraticBezierTo(x + .12 * width, y - .12 * height, x + width, y)
    ..quadraticBezierTo(x + .12 * width, y + .12 * height, x, y + height)
    ..quadraticBezierTo(x - .12 * width, y + .12 * height, x - width, y)
    ..quadraticBezierTo(x - .12 * width, y - .12 * height, x, y - height);
  canvas.drawPath(path, Paint()..color = color);
}

/// Shared four-point glint for the theme edge and the queue's item trail.
void drawStudioSpark(
  Canvas canvas, Offset at, double radius, Color tint, double brightness, {
  double glow = 12,
}) {
  if (radius <= 0 || brightness <= 0) return;
  canvas.drawCircle(
    at,
    glow,
    Paint()..shader = RadialGradient(
      colors: [
        tint.withValues(alpha: .31 * brightness),
        tint.withValues(alpha: 0),
      ],
    ).createShader(Rect.fromCircle(center: at, radius: glow)),
  );
  _glint(canvas, at, .74 * radius, radius, Color.lerp(tint, Colors.white, .8)!.withValues(alpha: brightness));
}

/// Paint at the natural size of the control. Nothing here changes its hit box.
class StudioRim extends CustomPainter {
  const StudioRim(
    this.spec, {
    this.rail = false,
    this.radius = 12,
    this.emphasis = false,
  });
  final ThemeSpec spec;
  final bool rail, emphasis;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 90 || size.height < 37) return;
    final p = spec.palette;
    final ink = p.primaryBright;
    final rect = (Offset.zero & size).deflate(.65);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final w = size.width;
    if (rail && size.height > 184) {
      // The two arcs echo the windows in the theme gallery.
      final h = math.min(82.0, size.height * .16);
      final middle = w / 2;
      for (final inset in [1.0, 5.0]) {
        final outline = Path()
          ..moveTo(inset, size.height - 10)
          ..lineTo(inset, h)
          ..cubicTo(inset, h * .29, middle * .51, inset, middle, inset)
          ..cubicTo(middle * 1.49, inset, w - inset, h * .29, w - inset, h)
          ..lineTo(w - inset, size.height - 10);
        stroke.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ink.withAlpha(inset == 1 ? 150 : 70),
            p.trimBright.withAlpha(inset == 1 ? 100 : 38),
            p.trim.withAlpha(8),
            p.trimBright.withAlpha(74),
          ],
          stops: const [0, .16, .68, 1],
        ).createShader(rect);
        canvas.drawPath(outline, stroke);
      }
      _glint(canvas, Offset(middle, 4.5), 6, 4.5, ink);
      return;
    }
    final r = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    stroke.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        ink.withAlpha(emphasis ? 186 : 112),
        p.trimBright.withAlpha(42),
        p.trim.withAlpha(19),
        p.trimBright.withAlpha(emphasis ? 119 : 68),
      ],
      stops: const [0, .28, .59, 1],
    ).createShader(rect);
    canvas.drawRRect(r, stroke);
    if (emphasis && size.height > 84) {
      final beam = Rect.fromLTWH(radius, 0, math.min(225, w * .69), 2);
      final paint = Paint()
        ..shader = LinearGradient(
          colors: [ink.withAlpha(0), ink.withAlpha(238), ink.withAlpha(0)],
          stops: const [0, .28, 1],
        ).createShader(beam);
      canvas.drawRect(beam, paint);
      _glint(canvas, Offset(beam.left + beam.width * .28, 2.4), 7, 2.4, ink);
    }
  }

  @override
  bool shouldRepaint(StudioRim old) =>
      old.spec != spec ||
      old.rail != rail ||
      old.emphasis != emphasis ||
      old.radius != radius;
  @override
  bool? hitTest(Offset position) => false;
}

class StudioArch extends CustomClipper<Path> {
  const StudioArch();
  @override
  Path getClip(Size s) {
    final w = s.width, h = math.min(82.0, s.height * .16);
    return Path()
      ..moveTo(0, h)
      ..cubicTo(0, h * .29, w * .255, 0, w / 2, 0)
      ..cubicTo(w * .745, 0, w, h * .29, w, h)
      ..lineTo(w, s.height - 12)
      ..quadraticBezierTo(w, s.height, w - 12, s.height)
      ..lineTo(12, s.height)
      ..quadraticBezierTo(0, s.height, 0, s.height - 12)
      ..close();
  }

  @override
  bool shouldReclip(StudioArch oldClipper) => false;
}

Widget studioSidebar(ThemeSpec spec, Widget child) {
  if (!studioTrial) return child;
  return ClipPath(
    clipper: const StudioArch(),
    child: CustomPaint(
      foregroundPainter: StudioRim(spec, rail: true),
      child: child,
    ),
  );
}

class StudioNavTile extends StatelessWidget {
  const StudioNavTile({
    required this.child,
    required this.active,
    required this.hover,
    required this.spec,
    required this.down,
    super.key,
  });
  final ThemeSpec spec;
  final bool active, hover, down;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = spec.palette;
    final bright = p.primaryBright;
    final light = spec.brightness == Brightness.light;
    final base = light ? p.surface : p.canvasDeep;
    final duration = motionAllowed(context)
        ? const Duration(milliseconds: 280)
        : Duration.zero;
    return TweenAnimationBuilder<double>(
      tween: Tween(
        end: active
            ? 1.0
            : hover
            ? .5
            : 0.0,
      ),
      duration: duration,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, t, content) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          gradient: LinearGradient(
            colors: [
              Color.alphaBlend(
                bright.withValues(alpha: .21 * t),
                base.withAlpha(168),
              ),
              Color.alphaBlend(
                bright.withValues(alpha: .08 * t),
                base.withAlpha(141),
              ),
              base.withAlpha(99),
            ],
          ),
          border: Border.all(
            color: Color.lerp(p.trim.withAlpha(54), bright.withAlpha(179), t)!,
          ),
        ),
        child: CustomPaint(
          foregroundPainter: _NavLight(bright, t),
          child: Transform.translate(
            offset: Offset(0, down ? 1 : 0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 1, 13, 1),
              child: IconTheme(
                data: IconThemeData(color: active ? bright : p.text, size: 19),
                child: DefaultTextStyle(
                  style: spec.typography.button.copyWith(color: p.text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: content!,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavLight extends CustomPainter {
  const _NavLight(this.ink, this.t);
  final Color ink;
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    if (t <= 0 || s.width < 118) return;
    final h = s.height / 2;
    final at = Offset(s.width - 12, h);
    canvas.drawCircle(
      at,
      11,
      Paint()
        ..shader = RadialGradient(
          colors: [
            ink.withValues(alpha: .22 * t),
            ink.withAlpha(0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: 11)),
    );
    _glint(canvas, at, 4 * t, 6 * t, ink.withValues(alpha: t));
    canvas.drawLine(
      Offset(1, h - 9 * t),
      Offset(1, h + 9 * t),
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = ink.withValues(alpha: .94 * t),
    );
  }

  @override
  bool? hitTest(Offset position) => false;
  @override
  bool shouldRepaint(_NavLight old) => old.t != t || old.ink != ink;
}

/// Continuous highlight across the actual widths of the title tabs.
class StudioTabLight extends CustomPainter {
  StudioTabLight(this.band, this.ink);
  final Rect band;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    if (band.isEmpty) return;
    final bloom = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [ink.withAlpha(52), ink.withAlpha(0)],
      ).createShader(band);
    canvas.drawRRect(
      RRect.fromRectAndRadius(band, const Radius.circular(7)),
      bloom,
    );
    final line = Rect.fromLTWH(band.left, band.bottom - 2, band.width, 2);
    canvas.drawRect(
      line,
      Paint()
        ..shader = LinearGradient(
          colors: [ink.withAlpha(0), ink, ink, ink.withAlpha(0)],
          stops: const [0, .28, .72, 1],
        ).createShader(line),
    );
    _glint(canvas, Offset(line.center.dx, band.bottom - 2), 7, 3.8, ink);
  }

  @override
  bool? hitTest(Offset position) => false;
  @override
  bool shouldRepaint(StudioTabLight old) => old.ink != ink || old.band != band;
}
