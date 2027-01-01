import 'package:flutter/material.dart';

import 'resource_map_chrome_theme.dart';
import 'resource_map_glass_pane.dart';

TextStyle resourceMapNavLettering(Color color, double size) => TextStyle(
  fontFamily: 'Georgia',
  fontFeatures: const [FontFeature.enable('smcp')],
  fontWeight: FontWeight.w700,
  fontSize: size,
  height: 1.18,
  color: color,
);

/// Docked map navigation, optionally paired with a separate tools panel.
class ResourceMapFieldDesk extends StatelessWidget {
  const ResourceMapFieldDesk({
    required this.navigation,
    this.title = 'Resource Map',
    this.compactHeader = false,
    this.onHome,
    this.controls,
    this.tools,
    this.headerOrnament,
    super.key,
  });

  static const double sideInset = 16;

  // Keep the labels legible over snow and sand without darkening the entire pane.
  static const toolsText = TextStyle(
    shadows: [
      Shadow(color: Color(0xE6000000), blurRadius: 2),
      Shadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 1)),
    ],
  );

  final Widget navigation;
  final Widget? controls;
  final Widget? tools;
  final Widget? headerOrnament;
  final String title;
  final bool compactHeader;
  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    final chrome = context.mapChrome;
    final heading = resourceMapNavLettering(chrome.ink, 30);
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          button: onHome != null,
          child: InkWell(
            key: const ValueKey('resource-map-field-desk-home'),
            onTap: onHome,
            canRequestFocus: onHome != null,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child:
                  compactHeader &&
                      MediaQuery.textScalerOf(context).scale(30) > 48
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        title.replaceFirst(' ', '\n'),
                        semanticsLabel: title,
                        style: heading,
                      ),
                    )
                  : Text(title, style: heading),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child:
              headerOrnament ??
              Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                width: 52,
                height: 1,
                color: chrome.accent.withValues(alpha: .64),
              ),
        ),
      ],
    );
    if (tools case final secondary?) {
      return LayoutBuilder(
        builder: (context, bounds) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final short = bounds.maxHeight < 700 * scale;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ResourceMapGlassPane(
                    key: const ValueKey('resource-map-navigation-glass'),
                    docked: true,
                    sidebarFade: true,
                    child: SingleChildScrollView(
                      primary: false,
                      key: const ValueKey('resource-map-field-desk-scroll'),
                      padding: EdgeInsets.fromLTRB(
                        sideInset,
                        short ? 12 : 22,
                        sideInset,
                        10,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          header,
                          SizedBox(
                            height: compactHeader
                                ? 12
                                : short
                                ? 18
                                : 45,
                          ),
                          navigation,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: bounds.maxHeight * .46,
                  ),
                  child: ResourceMapGlassPane(
                    key: const ValueKey('resource-map-tools-glass'),
                    radius: 14,
                    topFade: 12,
                    child: DefaultTextStyle.merge(
                      style: toolsText,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(12, 1, 12, short ? 6 : 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Flexible(
                              child: SingleChildScrollView(
                                primary: false,
                                child: secondary,
                              ),
                            ),
                            if (controls != null) ...[
                              const SizedBox(height: 6),
                              controls!,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }
    return ResourceMapGlassPane(
      docked: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(sideInset, 22, sideInset, 12),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            if (bounds.maxHeight < 350 * scale) {
              final scrollFooter = bounds.maxHeight < 150 * scale;
              final body = SingleChildScrollView(
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 24),
                    navigation,
                    if (scrollFooter && controls != null) controls!,
                  ],
                ),
              );
              if (scrollFooter || controls == null) return body;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: body),
                  controls!,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 45),
                Expanded(child: navigation),
                if (controls != null) ...[const SizedBox(height: 4), controls!],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The original item artwork sits inside a small inset, never a recolored icon.
class ResourceMapArtworkMount extends StatelessWidget {
  const ResourceMapArtworkMount({
    required this.child,
    required this.size,
    super.key,
  });

  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final chrome = context.mapChrome;
    final top = chrome.chromeRaised.withValues(alpha: 1);
    final bottom = chrome.controlInset.withValues(alpha: 1);
    final light = chrome.brightness == Brightness.light;
    return CustomPaint(
      foregroundPainter: ResourceMapArtworkMountEdge(
        light: chrome.accent,
        edge: chrome.readingOutline,
        accent: chrome.finishAccent,
        opacity: chrome.materialOpacity,
        lightSurface: light,
      ),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: .22 * chrome.materialOpacity,
              ),
              offset: const Offset(0, 1),
              blurRadius: 2,
            ),
          ],
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(
                bottom,
                Colors.black,
                light ? .04 : .22,
              )!.withValues(alpha: .86 * chrome.materialOpacity),
              Color.lerp(
                bottom,
                top,
                .25,
              )!.withValues(alpha: .761 * chrome.materialOpacity),
              Color.lerp(
                bottom,
                top,
                .58,
              )!.withValues(alpha: .68 * chrome.materialOpacity),
            ],
            stops: const [0, .55, 1],
          ),
        ),
        child: child,
      ),
    );
  }
}

/// The same coloured rim and recessed contact cut as the item mounts in
/// Opportunities. All paint stays inside the existing artwork square.
class ResourceMapArtworkMountEdge extends CustomPainter {
  const ResourceMapArtworkMountEdge({
    required this.light,
    required this.edge,
    required this.accent,
    required this.opacity,
    required this.lightSurface,
  });

  final Color light, edge, accent;
  final double opacity;
  final bool lightSurface;

  Color fade(Color color, int alpha) =>
      color.withValues(alpha: alpha / 255 * opacity);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 8) return;
    final rect = (Offset.zero & size).deflate(.5);
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(3.5));
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fade(Colors.black, lightSurface ? 110 : 180),
            fade(edge, 45),
            fade(light, 165),
          ],
          stops: const [0, .5, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      shape.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fade(Colors.black, lightSurface ? 65 : 120),
            fade(Colors.black, 0),
            fade(light, 40),
          ],
          stops: const [0, .5, 1],
        ).createShader(rect),
    );
    final underline = Rect.fromLTWH(
      size.width * .25,
      size.height - 2,
      size.width * .5,
      1,
    );
    canvas.drawRect(
      underline,
      Paint()
        ..shader = LinearGradient(
          colors: [fade(accent, 0), fade(accent, 115), fade(accent, 0)],
        ).createShader(underline),
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(covariant ResourceMapArtworkMountEdge oldDelegate) =>
      light != oldDelegate.light ||
      edge != oldDelegate.edge ||
      accent != oldDelegate.accent ||
      opacity != oldDelegate.opacity ||
      lightSurface != oldDelegate.lightSurface;
}
