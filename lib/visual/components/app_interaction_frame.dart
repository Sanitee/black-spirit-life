import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';
import '../foundations/ticker_visibility.dart';
import 'studio_finish.dart';

/// Local edge lighting for an existing interactive surface. This adds no
/// action, padding, transform or hit target; its child owns every interaction.
class AppInteractionFrame extends StatefulWidget {
  const AppInteractionFrame({
    super.key,
    required this.child,
    this.enabled = true,
    this.selected = false,
    this.radius = 10,
    this.accent,
  });

  final Widget child;
  final bool enabled;
  final bool selected;
  final double radius;
  final Color? accent;

  @override
  State<AppInteractionFrame> createState() => _AppInteractionFrameState();
}

class _AppInteractionFrameState extends State<AppInteractionFrame>
    with TickerProviderStateMixin, TickerVisibility {
  final _point = ValueNotifier<Offset?>(null);
  AnimationController? _drop;
  Offset _origin = Offset.zero;
  void _press(PointerDownEvent event) {
    if (!_motion || !tickersEnabled || event.buttons != 1) return;
    _origin = event.localPosition;
    if (_drop == null) {
      _drop = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 540),
      );
      setState(() {});
    }
    _drop!.forward(from: 0);
  }

  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  bool _hovered = false;
  bool _focused = false;
  bool _motion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final configured = ThemeSpecScope.maybeOf(
      context,
    )?.motion.interactionDuration;
    _motion =
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        configured != Duration.zero;
    _updateLight();
  }

  @override
  void didUpdateWidget(AppInteractionFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _hovered = false;
    _updateLight();
  }

  @override
  void onTickersDisabled() {
    _hovered = false;
    _drop?.stop();
    _point.value = null;
    _updateLight();
  }

  void _updateLight() {
    final target = widget.enabled && (_hovered || _focused) ? 1.0 : 0.0;
    if (!_motion || !tickersEnabled) {
      if (!_light.isAnimating && _light.value == target) return;
      _light.stop();
      _light.value = target;
    } else if (_light.value != target) {
      _light.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  void _hover(bool value) {
    if (_hovered == value) return;
    _hovered = value;
    _updateLight();
  }

  void _focus(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
    _updateLight();
  }

  @override
  void dispose() {
    _point.dispose();
    _drop?.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent =
        widget.accent ??
        ThemeSpecScope.maybeOf(context)?.palette.primaryBright ??
        Theme.of(context).colorScheme.primary;
    return MouseRegion(
      opaque: false,
      onEnter: widget.enabled
          ? (event) {
              if (studioTrial && _motion) _point.value = event.localPosition;
              _hover(true);
            }
          : null,
      onHover: studioTrial && widget.enabled && _motion
          ? (event) => _point.value = event.localPosition
          : null,
      onExit: (_) => _hover(false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: _focus,
        child: RepaintBoundary(
          child: CustomPaint(
            foregroundPainter: AppInteractionEdgePainter(
              point: studioTrial && _motion ? _point : null,
              drop: studioTrial && _motion ? _drop : null,
              origin: () => _origin,
              light: _light,
              accent: accent,
              radius: widget.radius,
              selected: widget.enabled && widget.selected,
              focused: widget.enabled && _focused,
            ),
            child: RepaintBoundary(
              child: studioTrial && widget.enabled
                  ? Listener(onPointerDown: _press, child: widget.child)
                  : widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class AppInteractionEdgePainter extends CustomPainter {
  AppInteractionEdgePainter({
    required this.light,
    required this.accent,
    required this.radius,
    required this.selected,
    required this.focused,
    this.point,
    this.drop,
    this.origin,
  }) : super(
         repaint: point == null
             ? light
             : Listenable.merge([light, point, drop]),
       );
  final ValueNotifier<Offset?>? point;
  final AnimationController? drop;
  final Offset Function()? origin;

  final Animation<double> light;
  final Color accent;
  final double radius;
  final bool selected;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = math.max(selected ? .22 : 0.0, light.value);
    final splash = drop?.isAnimating == true;
    if ((strength <= 0 && !splash) || size.shortestSide < 6) return;
    final rect = (Offset.zero & size).deflate(1);
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(math.min(radius, size.shortestSide / 2)),
    );
    if (point != null && (splash || light.value > 0)) {
      canvas.save();
      canvas.clipRRect(shape);
      final pos = point?.value;
      if (pos != null && light.value > 0) {
        final reach = math.min(148.0, math.max(56.0, size.width * .42));
        final hot = Rect.fromCircle(center: pos, radius: reach);
        final fill = Paint()
          ..shader = RadialGradient(
            colors: [
              accent.withValues(alpha: .115 * light.value),
              accent.withAlpha(0),
            ],
          ).createShader(hot);
        canvas.drawRect(hot, fill);
        canvas.drawRRect(
          shape,
          fill
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..shader = RadialGradient(
              colors: [
                accent.withValues(alpha: .75 * light.value),
                accent.withAlpha(0),
              ],
            ).createShader(hot),
        );
      }
      if (splash) {
        final t = drop!.value;
        final center = origin!();
        final reach = math.min(134.0, size.longestSide * .66);
        final r = 2 + reach * Curves.easeOutCubic.transform(t);
        final k = (1 - t) * (1 - t);
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = accent.withValues(alpha: .46 * k),
        );
        canvas.drawCircle(
          center,
          r * .73,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8
            ..color = accent.withValues(alpha: .36 * k),
        );
        for (int i = 0; i < 6; i++) {
          final d = Offset.fromDirection(i * 2.4, r * (.42 + .069 * i));
          canvas.drawCircle(
            center + d + Offset(0, 12 * t * t),
            1.6 * (1 - t),
            Paint()..color = accent.withValues(alpha: .72 * k),
          );
        }
      }
      canvas.restore();
    }
    final paint = Paint()..style = PaintingStyle.stroke;
    // A narrow contact glow stays inside the existing surface. No blurred
    // backdrop or oversized shadow needs to be recomposited while scrolling.
    canvas.drawRRect(
      shape.deflate(1),
      paint
        ..strokeWidth = 3
        ..color = accent.withValues(alpha: .075 * strength),
    );
    canvas.drawRRect(
      shape,
      paint
        ..strokeWidth = focused ? 1.6 : 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: .85 * strength),
            accent.withValues(alpha: .24 * strength),
            accent.withValues(alpha: .48 * strength),
          ],
          stops: const [0, .55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(covariant AppInteractionEdgePainter oldDelegate) =>
      point != oldDelegate.point ||
      drop != oldDelegate.drop ||
      light != oldDelegate.light ||
      accent != oldDelegate.accent ||
      radius != oldDelegate.radius ||
      selected != oldDelegate.selected ||
      focused != oldDelegate.focused;
}
