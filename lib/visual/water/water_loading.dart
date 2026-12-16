import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';
import 'water_scenery.dart';
import 'water_themes.dart';

/// Light and suspended particles extend it across the wider loading stage.
class WaterLoading extends StatefulWidget {
  const WaterLoading({required this.spec, required this.still, super.key});

  final ThemeSpec spec;
  final bool still;

  @override
  State<WaterLoading> createState() => _WaterLoadingState();
}

class _WaterLoadingState extends State<WaterLoading>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.still) _clock.repeat();
  }

  @override
  void didUpdateWidget(WaterLoading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.still == oldWidget.still) return;
    if (widget.still) {
      _clock.reset();
    } else {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: const ValueKey('market-spirit-stage'),
      child: SizedBox(
        width: 864,
        height: 480,
        child: CustomPaint(
          painter: _WaterLight(widget.spec, _clock),
          child: WaterEmblem(spec: widget.spec, still: widget.still),
        ),
      ),
    );
  }
}

class _WaterLight extends CustomPainter {
  _WaterLight(this.spec, this.clock) : super(repaint: clock);

  final ThemeSpec spec;
  final Animation<double> clock;

  @override
  void paint(Canvas canvas, Size size) {
    const turn = 2 * math.pi;
    final t = clock.value * turn;
    final ocean = spec.id == WaterThemes.blueBelow.id;
    final lake = spec.id == WaterThemes.stillwater.id;
    final tint = ocean ? spec.palette.secondary : spec.palette.primaryBright;
    final brush = Paint();
    canvas.save();
    canvas.scale(size.width / 864, size.height / 480);
    if (ocean) {
      for (var i = 0; i < 6; i++) {
        final x = 340 + 47.0 * i + 30 * math.sin(t + i * 1.7);
        final shift = 85 + 50 * math.cos(t + i * .6);
        brush.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tint.withAlpha(0), tint.withAlpha(9), tint.withAlpha(0)],
          stops: const [0, .24, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 864, 420));
        canvas.drawPath(
          Path()
            ..moveTo(x, 0)
            ..lineTo(x + 13, 0)
            ..lineTo(x + 57 - shift, 420)
            ..lineTo(x - shift - 50, 420)
            ..close(),
          brush,
        );
      }
      brush.shader = null;
    }
    for (var i = 0; i < 86; i++) {
      final seed = i * 31.7821;
      final phase = (clock.value * (1 + i % 3) + i * .6137) % 1;
      final wave = math.sin(phase * math.pi);
      final x = 432 + 331 * math.sin(seed) + 19 * math.sin(phase * turn + i);
      final y =
          (lake ? 318 : 444) -
          phase * (lake ? 155 : 370) +
          21 * math.cos(phase * turn + seed);
      final center = Offset(x, y);
      final color = i % 4 == 0 ? spec.palette.secondary : tint;
      final opacity = (.62 * wave * wave * (1 - (x - 432).abs() / 395));
      final radius = .6 + 1.35 * math.pow(math.sin(seed * 54), 4);
      brush.color = color.withValues(alpha: opacity);
      canvas.drawCircle(center, radius, brush);
      if (i % 4 == 0) {
        brush.color = color.withValues(alpha: opacity * .24);
        brush.maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
        canvas.drawCircle(center, radius * 3, brush);
        brush.maskFilter = null;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaterLight oldDelegate) =>
      spec != oldDelegate.spec || clock != oldDelegate.clock;
}
