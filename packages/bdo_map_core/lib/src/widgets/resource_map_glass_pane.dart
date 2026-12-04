import 'dart:ui' as ui show Gradient, ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'resource_map_chrome_theme.dart';

/// One clipped frost layer per floating surface, shared by its controls and rows.
class ResourceMapGlassPane extends StatelessWidget {
  const ResourceMapGlassPane({
    required this.child,
    this.radius = 12,
    this.docked = false,
    this.tint,
    super.key,
  });
  final Widget child;
  final double radius;
  final bool docked;
  final Color? tint;

  static Widget navigationViewport(
    BuildContext context, {
    required double sideInset,
    required Widget child,
  }) {
    final dock = context.dependOnInheritedWidgetOfExactType<_DockGlassScope>();
    return dock == null
        ? child
        : _DockGlassViewport(
            opacity: dock.opacity,
            inset: sideInset,
            child: child,
          );
  }

  @override
  Widget build(BuildContext context) {
    if (ResourceMapReadingPlane.contains(context)) return child;
    final chrome = context.mapChrome;
    final opacity = chrome.uiOpacity;
    final surface = BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      enabled: opacity > 0 && opacity < 1,
      child: CustomPaint(
        painter: _MapGlassPaint(
          tint: tint ?? chrome.chromeBase,
          light: Color.lerp(Colors.white, chrome.finishAccent, .22)!,
          opacity: opacity,
          docked: docked,
          radius: radius,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: docked
              ? _DockGlassScope(opacity: opacity, child: child)
              : child,
        ),
      ),
    );
    return ResourceMapReadingPlane(
      child: docked
          ? ClipRect(child: surface)
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: surface,
            ),
    );
  }
}

/// Reflected light is visible even over the blank edges of the world map.
/// The backdrop filter supplies the actual frosted terrain when the map pans.
class _MapGlassPaint extends CustomPainter {
  const _MapGlassPaint({
    required this.tint,
    required this.light,
    required this.opacity,
    required this.radius,
    required this.docked,
  });

  final Color tint;
  final Color light;
  final double opacity;
  final double radius;
  final bool docked;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity == 0 || size.isEmpty) return;
    final bounds = Offset.zero & size;
    // Let more terrain through the body of the glass at intermediate settings.
    // The highlights add their own opacity, particularly near the edges.
    // Give floating controls enough contrast over pale sand and snow.
    final fill = docked ? opacity * opacity : opacity * (.75 + .25 * opacity);
    // Ease the tint away beneath the controls. Keep the fully opaque setting
    // solid and retain a little more tint under text on floating panels.
    final fade = ((1 - opacity) / .4).clamp(0.0, 1.0);
    // Short controls have little glass behind their glyphs over bright terrain.
    final taper = docked ? .78 : (.18 + .38 * (size.height / 420).clamp(0, 1));
    final lowerFill = fill * (1 - fade * taper);
    final brush = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        [
          tint.withValues(alpha: fill),
          tint.withValues(alpha: fill),
          tint.withValues(alpha: lowerFill),
        ],
        const [0, .28, 1],
      );
    canvas.drawRect(bounds, brush);
    final reflected = Color.lerp(light, const Color(0xFFB7C7DA), .35)!;
    // Use pane width for the angle of incidence. Stretching a diagonal
    // gradient to screen height makes its reflections look horizontal.
    final span = size.width.clamp(1.0, 330.0);
    brush.shader = ui.Gradient.linear(
      Offset(-.2 * span, size.height * .38 - span * .9),
      Offset(.85 * span, size.height * .38 + span * .95),
      [
        reflected.withValues(alpha: .12 * opacity),
        reflected.withValues(alpha: .08 * opacity),
        light.withValues(alpha: .24 * opacity),
        light.withValues(alpha: .27 * opacity),
        reflected.withValues(alpha: .07 * opacity),
        reflected.withValues(alpha: .12 * opacity),
        reflected.withValues(alpha: .015 * opacity),
      ],
      const [0, .18, .45, .55, .66, .72, 1],
    );
    canvas.drawRect(bounds, brush);
    brush.shader = ui.Gradient.radial(Offset(0, -span * .2), span * 1.65, [
      light.withValues(alpha: .25 * opacity),
      light.withValues(alpha: 0),
    ]);
    canvas.drawRect(bounds, brush);
    final edge = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        light.withValues(alpha: .72 * opacity),
        light.withValues(alpha: .20 * opacity),
        light.withValues(alpha: .46 * opacity),
        light.withValues(alpha: .14 * opacity),
        light.withValues(alpha: .09 * opacity),
      ],
      stops: const [0, .18, .35, .76, 1],
    );
    brush.shader = edge.createShader(bounds);
    if (docked) {
      canvas.drawRect(Rect.fromLTWH(size.width - 1, 0, 1, size.height), brush);
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 1), brush);
    } else {
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds.deflate(.5), Radius.circular(radius)),
        brush,
      );
    }
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_MapGlassPaint old) =>
      tint != old.tint ||
      light != old.light ||
      opacity != old.opacity ||
      radius != old.radius ||
      docked != old.docked;
}

class _DockGlassScope extends InheritedWidget {
  const _DockGlassScope({required this.opacity, required super.child});
  final double opacity;

  @override
  bool updateShouldNotify(_DockGlassScope oldWidget) =>
      oldWidget.opacity != opacity;
}

/// Keeps the navigation scrollable when crowded. If its content is shorter
/// than its viewport, only the space between the last row and footer clears.
class _DockGlassViewport extends SingleChildRenderObjectWidget {
  const _DockGlassViewport({
    required this.opacity,
    required this.inset,
    required super.child,
  });
  final double opacity;
  final double inset;

  @override
  _RenderDockGlassViewport createRenderObject(BuildContext context) =>
      _RenderDockGlassViewport(opacity, inset);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDockGlassViewport renderObject,
  ) => renderObject.updateGlass(opacity, inset);
}

class _RenderDockGlassViewport extends RenderProxyBox {
  _RenderDockGlassViewport(this._opacity, this._inset);
  double _opacity;
  double _inset;

  void updateGlass(double opacity, double inset) {
    if (_opacity == opacity && _inset == inset) return;
    _opacity = opacity;
    _inset = inset;
    markNeedsPaint();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = constraints.biggest;
    child!.layout(constraints.copyWith(minHeight: 0), parentUsesSize: true);
  }

  @override
  Rect get paintBounds =>
      Rect.fromLTRB(-_inset, 0, size.width + _inset, size.height);

  @override
  void paint(PaintingContext context, Offset offset) {
    final contentHeight = child!.size.height;
    final gap = size.height - contentHeight;
    if (gap > 60 && _opacity > 0 && _opacity < 1) {
      final strength =
          ((gap - 60) / 120).clamp(0.0, 1.0) *
          ((1 - _opacity) / .4).clamp(0.0, 1.0);
      final down = (146 / gap).clamp(0.0, .49);
      final up = (90 / gap).clamp(0.0, .40);
      final bounds = Rect.fromLTRB(
        offset.dx - _inset,
        offset.dy + contentHeight,
        offset.dx + size.width + _inset,
        offset.dy + size.height,
      );
      // Carve only the dock's srcOver backdrop layer. Its transparent pixels
      // reveal the original, sharp map below, including while it pans.
      const amounts = [
        0.0,
        .15625,
        .5,
        .84375,
        1.0,
        1.0,
        .84375,
        .5,
        .15625,
        0.0,
      ];
      final brush = Paint()
        ..blendMode = BlendMode.dstOut
        ..shader = ui.Gradient.linear(
          bounds.topLeft,
          bounds.bottomLeft,
          [
            for (final amount in amounts)
              Colors.white.withValues(alpha: amount * strength),
          ],
          [
            0,
            down * .25,
            down * .5,
            down * .75,
            down,
            1 - up,
            1 - up * .75,
            1 - up * .5,
            1 - up * .25,
            1,
          ],
        );
      context.canvas.drawRect(bounds, brush);
    }
    super.paint(context, offset);
  }
}
