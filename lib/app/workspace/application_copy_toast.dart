import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../visual/visual.dart';
import '../window/app_title_bar_visual.dart';

abstract final class ApplicationCopyToastKeys {
  static const overlay = ValueKey<String>('application-copy-toast');
  static const surface = ValueKey<String>('application-copy-toast-surface');
}

class ApplicationCopyToastOverlay extends StatefulWidget {
  const ApplicationCopyToastOverlay({
    required this.message,
    required this.spec,
    required this.standardSettings,
    required this.onDismissed,
    this.region,
    this.workspaceVisual,
    super.key,
  });

  final String message;
  final String? region;
  final ThemeSpec spec;
  final StandardVisualSettings standardSettings;
  final AppTitleBarVisual? workspaceVisual;
  final VoidCallback onDismissed;

  @override
  State<ApplicationCopyToastOverlay> createState() => _RibbonState();
}

class _RibbonState extends State<ApplicationCopyToastOverlay>
    with SingleTickerProviderStateMixin {
  static const drop = Duration(milliseconds: 440);
  static const draw = Duration(milliseconds: 400);
  static const retreat = Duration(milliseconds: 600);
  late final motion = AnimationController(
    vsync: this,
    duration: drop + draw,
    reverseDuration: retreat,
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? timer;
  bool? reduced;
  bool leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lessMotion =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (reduced == lessMotion) return;
    reduced = lessMotion;
    if (leaving) return;
    timer?.cancel();
    final hold = Duration(milliseconds: widget.region == null ? 1850 : 2200);
    if (lessMotion) {
      motion.value = 1;
    } else {
      motion.forward(from: 0);
    }
    timer = Timer(lessMotion ? hold : drop + draw + hold, () async {
      leaving = true;
      if (!reduced!) {
        try {
          await motion.reverse(from: 1).orCancel;
        } on TickerCanceled {
          return;
        }
      }
      if (mounted) widget.onDismissed();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final sakura = spec.family == RetainedVisualFamily.sakuraNightGarden;
    final palette = spec.palette;
    final paper = sakura ? const Color(0xfff5e8dc) : palette.text;
    final accent = sakura
        ? const Color(0xffe0adae)
        : widget.workspaceVisual?.tabAccent ??
              (spec.family == RetainedVisualFamily.standard
                  ? StandardSpec.accentBrush(
                      widget.standardSettings.accentHue,
                      alpha: 1,
                      neon: widget.standardSettings.neon,
                    )
                  : palette.trimBright);
    final region = widget.region;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 22),
        Flexible(
          child: Text(
            widget.message,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: paper,
              fontFamily: 'Georgia',
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        if (region != null) ...[
          const SizedBox(width: 8),
          SizedBox(
            width: 1,
            height: 13,
            child: ColoredBox(color: accent.withAlpha(145)),
          ),
          const SizedBox(width: 8),
          Text(
            region,
            style: TextStyle(
              color: paper,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
    return IgnorePointer(
      child: Semantics(
        key: ApplicationCopyToastKeys.overlay,
        container: true,
        liveRegion: true,
        label: region == null ? widget.message : '${widget.message} · $region',
        child: ExcludeSemantics(
          child: Stack(
            children: [
              Positioned(
                top: spec.geometry.titleStripHeight,
                left: 8,
                right: 8,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ClipRect(
                    child: AnimatedBuilder(
                      animation: motion,
                      child: label,
                      builder: (_, text) {
                        final elapsed =
                            motion.value * (drop + draw).inMilliseconds;
                        final entry = const Cubic(.18, .73, .23, 1).transform(
                          (elapsed / drop.inMilliseconds).clamp(0, 1),
                        );
                        final exit = leaving
                            ? const Cubic(
                                .4,
                                0,
                                .7,
                                1,
                              ).transform(1 - motion.value)
                            : 0.0;
                        final offset = exit < .5
                            ? lerpDouble(0, .42, exit * 2)!
                            : lerpDouble(.42, 1, (exit - .5) * 2)!;
                        final opacity = exit < .5
                            ? lerpDouble(1, .8, exit * 2)!
                            : lerpDouble(.8, 0, (exit - .5) * 2)!;
                        final stroke = leaving
                            ? 1.0
                            : Curves.easeInOut.transform(
                                ((elapsed - drop.inMilliseconds) /
                                        draw.inMilliseconds)
                                    .clamp(0, 1),
                              );
                        return FractionalTranslation(
                          translation: Offset(
                            0,
                            leaving ? -offset : (entry - 1) * 1.05,
                          ),
                          child: Opacity(
                            opacity: opacity,
                            child: CustomPaint(
                              key: ApplicationCopyToastKeys.surface,
                              painter: _RibbonSurface(
                                sakura: sakura,
                                base: palette.surfaceRaised,
                                trim: accent,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 430,
                                  minHeight: 34,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 8,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.centerLeft,
                                    children: [
                                      text!,
                                      CustomPaint(
                                        size: const Size.square(14),
                                        painter: _DrawCheck(stroke, accent),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RibbonSurface extends CustomPainter {
  const _RibbonSurface({
    required this.sakura,
    required this.base,
    required this.trim,
  });
  final bool sakura;
  final Color base, trim;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    void layer(Rect r, List<Color> colors) {
      final path = Path()
        ..moveTo(r.left, r.top)
        ..lineTo(r.right, r.top)
        ..lineTo(r.right - 8, 7)
        ..lineTo(r.right - 12, r.bottom - 4)
        ..lineTo(r.right - 18, r.bottom)
        ..lineTo(r.left + 18, r.bottom)
        ..lineTo(r.left + 12, r.bottom - 4)
        ..lineTo(r.left + 8, 7)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ).createShader(r),
      );
    }

    layer(
      rect,
      sakura
          ? const [Color(0xff684953), Color(0xff896171), Color(0xffb78889)]
          : [Color.lerp(base, trim, .4)!, trim],
    );
    layer(
      Rect.fromLTRB(1.35, 0, size.width - 1.35, size.height - 1.25),
      sakura
          ? const [Color(0xff2d2226), Color(0xff452f36), Color(0xff422f35)]
          : [base, Color.lerp(base, trim, .12)!],
    );
  }

  @override
  bool shouldRepaint(_RibbonSurface old) =>
      old.sakura != sakura || old.base != base || old.trim != trim;
}

class _DrawCheck extends CustomPainter {
  const _DrawCheck(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) return;
    final path = Path()
      ..moveTo(2.2, 7.3)
      ..lineTo(5.5, 10.6)
      ..lineTo(12, 3.8);
    final line = path.computeMetrics().first;
    canvas.drawPath(
      line.extractPath(0, line.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_DrawCheck old) =>
      old.progress != progress || old.color != color;
}
