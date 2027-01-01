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
    this.sidebarFade = false,
    this.topFade = 0,
    this.tint,
    super.key,
  }) : assert(topFade >= 0),
       assert(topFade == 0 || !sidebarFade);
  final Widget child;
  final double radius;
  final bool docked;

  /// Uses the sidebar tint and its clear space beneath scrollable rows.
  final bool sidebarFade;

  /// Fade above the controls of a separate tools panel, in logical pixels.
  final double topFade;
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
    final content = Material(
      type: MaterialType.transparency,
      child: docked && !sidebarFade && topFade == 0
          ? _DockGlassScope(opacity: opacity, child: child)
          : child,
    );
    // A town under the clear part of the lower fade should still be visible
    // and clickable. Reserve only the controls as a reading plane.
    final footer = topFade > 0;
    final surface = BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      enabled: opacity > 0 && opacity < 1,
      child: CustomPaint(
        willChange: footer,
        painter: _MapGlassPaint(
          tint: tint ?? chrome.chromeBase,
          accent: chrome.finishAccent,
          light: Color.lerp(Colors.white, chrome.finishAccent, .22)!,
          opacity: opacity,
          docked: docked,
          topFade: topFade,
          sidebarFade: docked || sidebarFade || footer,
          radius: radius,
        ),
        child: sidebarFade
            ? _OpenGlassEdge(opacity: opacity, child: content)
            : footer
            ? Padding(
                padding: EdgeInsets.only(top: topFade),
                child: ResourceMapReadingPlane(child: content),
              )
            : content,
      ),
    );
    final clipped = docked
        ? ClipRect(child: surface)
        : ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: surface,
          );
    return footer ? clipped : ResourceMapReadingPlane(child: clipped);
  }
}

/// Reflected light is visible even over the blank edges of the world map.
/// The backdrop filter supplies the actual frosted terrain when the map pans.
class _MapGlassPaint extends CustomPainter {
  const _MapGlassPaint({
    required this.tint,
    required this.accent,
    required this.light,
    required this.opacity,
    required this.radius,
    required this.docked,
    required this.sidebarFade,
    required this.topFade,
  });

  final Color tint;
  final Color accent;
  final Color light;
  final double opacity;
  final double radius;
  final bool docked;
  final bool sidebarFade;
  final double topFade;

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity == 0 || size.isEmpty) return;
    final footer = topFade > 0;
    // At full opacity the backdrop filter is off. Isolate the fade so that
    // dstOut cannot erase the map underneath the dock.
    if (footer && opacity == 1) canvas.saveLayer(Offset.zero & size, Paint());
    final bounds = Offset.zero & size;
    // Let more terrain through the body of the glass at intermediate settings.
    // The highlights add their own opacity, particularly near the edges.
    // Give floating controls enough contrast over pale sand and snow.
    final fill = sidebarFade
        ? opacity * opacity
        : opacity * (.75 + .25 * opacity);
    // Ease the tint away beneath the controls. Keep the fully opaque setting
    // solid and retain a little more tint under text on floating panels.
    final fade = ((1 - opacity) / .4).clamp(0.0, 1.0);
    // Short controls have little glass behind their glyphs over bright terrain.
    final taper = sidebarFade
        ? .78
        : (.18 + .38 * (size.height / 420).clamp(0, 1));
    final lowerFill = fill * (1 - fade * taper);
    final brush = Paint()
      ..shader = ui.Gradient.linear(
        footer ? bounds.bottomLeft : bounds.topLeft,
        footer ? bounds.topLeft : bounds.bottomLeft,
        [
          tint.withValues(alpha: fill),
          tint.withValues(alpha: fill),
          tint.withValues(alpha: lowerFill),
        ],
        const [0, .28, 1],
      );
    canvas.drawRect(bounds, brush);
    // The title catches the light. The tools sit in the quieter end of the glass.
    final shine = footer ? opacity * .48 : opacity;
    final reflected = Color.lerp(light, const Color(0xFFB7C7DA), .35)!;
    // Use pane width for the angle of incidence. Stretching a diagonal
    // gradient to screen height makes its reflections look horizontal.
    final span = size.width.clamp(1.0, 330.0);
    brush.shader = ui.Gradient.linear(
      Offset(-.2 * span, size.height * .38 - span * .9),
      Offset(.85 * span, size.height * .38 + span * .95),
      [
        reflected.withValues(alpha: .12 * shine),
        reflected.withValues(alpha: .08 * shine),
        light.withValues(alpha: .24 * shine),
        light.withValues(alpha: .27 * shine),
        reflected.withValues(alpha: .07 * shine),
        reflected.withValues(alpha: .12 * shine),
        reflected.withValues(alpha: .015 * shine),
      ],
      const [0, .18, .45, .55, .66, .72, 1],
    );
    canvas.drawRect(bounds, brush);
    brush.shader = ui.Gradient.radial(Offset(0, -span * .2), span * 1.65, [
      light.withValues(alpha: .25 * shine),
      light.withValues(alpha: 0),
    ]);
    canvas.drawRect(bounds, brush);
    final edge = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        light.withValues(alpha: .72 * shine),
        light.withValues(alpha: .20 * shine),
        light.withValues(alpha: .46 * shine),
        light.withValues(alpha: .14 * shine),
        light.withValues(alpha: .09 * shine),
      ],
      stops: const [0, .18, .35, .76, 1],
    );
    brush.shader = edge.createShader(bounds);
    if (docked) {
      canvas.drawRect(Rect.fromLTWH(size.width - 1, 0, 1, size.height), brush);
      if (!footer) {
        canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 1), brush);
      }
    } else {
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds.deflate(.5), Radius.circular(radius)),
        brush,
      );
    }
    if (const bool.fromEnvironment('BSL_ATELIER_TRIAL', defaultValue: true) &&
        !footer &&
        size.width >= 170 &&
        size.height >= 76) {
      // A fine glint on the rim, clear of the controls and the lower fade.
      final center = Offset(size.width * .32, 1);
      final pearl = Color.lerp(light, accent, .4)!;
      final edgeLight = Paint()
        ..shader = ui.Gradient.radial(center, 76, [
          pearl.withValues(alpha: .93 * shine),
          accent.withValues(alpha: 0),
        ]);
      canvas.drawRect(
        Rect.fromCenter(center: center, width: 152, height: 2),
        edgeLight,
      );
      edgeLight.shader = ui.Gradient.radial(center, 24, [
        pearl.withValues(alpha: .34 * shine),
        accent.withValues(alpha: 0),
      ]);
      canvas.drawCircle(center, 24, edgeLight);
      canvas.drawPath(
        Path()
          ..moveTo(center.dx - 6, 1)
          ..quadraticBezierTo(center.dx, 1, center.dx, 6)
          ..quadraticBezierTo(center.dx, 1, center.dx + 6, 1)
          ..close(),
        Paint()..color = light.withValues(alpha: shine),
      );
    }
    if (footer) {
      final band = Rect.fromLTWH(0, 0, size.width, topFade);
      _fadeGlass(canvas, band, band.bottomLeft, band.topLeft);
      if (opacity == 1) canvas.restore();
    }
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_MapGlassPaint old) =>
      tint != old.tint ||
      accent != old.accent ||
      light != old.light ||
      opacity != old.opacity ||
      radius != old.radius ||
      docked != old.docked ||
      topFade != old.topFade ||
      sidebarFade != old.sidebarFade;
}

// Erase the filtered backdrop as well as its tint. Painting before the controls
// keeps the lettering and icons crisp when the glass fades into the map.
void _fadeGlass(Canvas canvas, Rect bounds, Offset from, Offset to) {
  final mask = Paint()
    ..blendMode = BlendMode.dstOut
    ..shader = ui.Gradient.linear(
      from,
      to,
      const [
        Color(0x00FFFFFF),
        Color(0x28FFFFFF),
        Color(0x80FFFFFF),
        Color(0xD7FFFFFF),
        Color(0xFFFFFFFF),
      ],
      const [0, .25, .5, .75, 1],
    );
  canvas.drawRect(bounds, mask);
}

/// A panel without a footer can end just below the last visible row.
/// Keep the mask directly under the backdrop filter, outside the Material,
/// scroll viewport and any composited layers created by hover effects.
class _OpenGlassEdge extends SingleChildRenderObjectWidget {
  const _OpenGlassEdge({required this.opacity, required super.child});
  final double opacity;

  @override
  _RenderOpenGlassEdge createRenderObject(BuildContext context) =>
      _RenderOpenGlassEdge(opacity);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOpenGlassEdge renderObject,
  ) {
    renderObject.opacity = opacity;
  }
}

class _RenderOpenGlassEdge extends RenderProxyBox {
  _RenderOpenGlassEdge(this._opacity);
  double _opacity;

  set opacity(double value) {
    if (_opacity == value) return;
    _opacity = value;
    markNeedsLayout();
  }

  Size _withFade(Size content, BoxConstraints constraints) {
    final extra = _opacity > 0 && _opacity < 1 ? 146.0 : 0.0;
    return constraints.constrain(Size(content.width, content.height + extra));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _withFade(child!.getDryLayout(constraints), constraints);

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    size = _withFade(child!.size, constraints);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final start = child!.size.height;
    if (size.height > start && _opacity > 0 && _opacity < 1) {
      final bounds = Rect.fromLTWH(
        offset.dx,
        offset.dy + start,
        size.width,
        size.height - start,
      );
      _fadeGlass(context.canvas, bounds, bounds.topLeft, bounds.bottomLeft);
      // A cached transparent picture cannot erase the live filtered terrain.
      context.setWillChangeHint();
    }
    super.paint(context, offset);
  }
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
