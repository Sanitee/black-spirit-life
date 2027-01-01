import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../visual/components/studio_finish.dart';
import 'theme_passages.dart';

/// The old theme is one bounded, transient picture. The new scene, controls,
/// focus order and hit targets remain live underneath throughout the change.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;

  static void begin(
    BuildContext context, {
    required String themeId,
    required GlobalKey? card,
    required List<GlobalKey> captions,
    required Color accent,
    required String speed,
  }) {
    context.findAncestorStateOfType<_ThemeRevealState>()?.begin(
      themeId,
      card,
      captions,
      accent,
      speed,
    );
  }

  static void cancel(BuildContext context) =>
      context.findAncestorStateOfType<_ThemeRevealState>()?.clear();

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _scene = GlobalKey();
  AnimationController? _ticker;
  AnimationController get _clock =>
      _ticker ??= AnimationController(vsync: this)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) clear();
        });
  ThemeWavefront? _picture;
  ThemePassages? _art;

  void _syncArt() {
    if (widget.active && _enabled) {
      if (_art == null) {
        final next = _art = ThemePassages();
        unawaited(next.warm());
      }
      return;
    }
    clear();
    final retired = _art;
    _art = null;
    if (retired != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => retired.dispose());
    }
  }

  (Size, double, TextScaler)? _metrics;
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final metrics = (
      MediaQuery.sizeOf(context),
      MediaQuery.devicePixelRatioOf(context),
      MediaQuery.textScalerOf(context),
    );
    _enabled = motionAllowed(context) && TickerMode.valuesOf(context).enabled;
    if (!_enabled || metrics != _metrics) clear();
    _metrics = metrics;
    _syncArt();
  }

  @override
  void didUpdateWidget(ThemeReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncArt();
  }

  void clear() {
    final old = _picture;
    if (old == null) return;
    _clock.stop();
    setState(() => _picture = null);
    // Flutter may still paint the previous frame until this rebuild lands.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void begin(
    String themeId,
    GlobalKey? card,
    List<GlobalKey> captions,
    Color accent,
    String speed,
  ) {
    final scene = _scene.currentContext?.findRenderObject();
    if (!_enabled ||
        !widget.active ||
        scene is! RenderRepaintBoundary ||
        !scene.attached ||
        !scene.hasSize ||
        scene.size.isEmpty) {
      return;
    }
    Rect? bounds(GlobalKey? key) {
      final box = key?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return null;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(scene),
        Offset.zero & box.size,
      );
      return rect.isFinite && !rect.isEmpty ? rect : null;
    }

    final rect = bounds(card);
    final art = _art;
    if (rect == null ||
        art == null ||
        !(Offset.zero & scene.size).overlaps(rect)) {
      return;
    }
    // Cap each image at about 11 MiB. Only water scenes need two.
    final ratio = math.min(
      _metrics!.$2,
      math.sqrt(2800000 / (scene.size.width * scene.size.height)),
    );
    final ui.Image image;

    try {
      image = scene.toImageSync(pixelRatio: ratio);
    } catch (_) {
      // A boundary without a painted frame cannot be sampled. Selection must
      // still take effect, including on unsupported renderers.
      clear();
      return;
    }
    clear();
    setState(
      () => _picture = ThemeWavefront(
        _clock,
        image,
        themeId,
        art,
        rect,
        captions.map(bounds).toList(),
        accent,
        () => bounds(card),
      ),
    );
    final shot = _picture!;
    if (shot.optics != null) {
      // Only a water shot needs the second refraction input. It cannot
      // sample the incoming frame until the selected theme has painted.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(_picture, shot) ||
            !scene.attached ||
            !scene.hasSize ||
            scene.size.isEmpty) {
          return;
        }
        try {
          final current = captions.map(bounds).toList();
          for (var i = 0; i < current.length; i++) {
            final old = shot.captions[i];
            if (old != null) {
              current[i] = old.expandToInclude(current[i] ?? old);
            }
          }
          shot.optics!.attach(
            scene.toImageSync(pixelRatio: ratio),
            controls: current,
          );
        } catch (_) {
          // A deferred layer can be unavailable on resize. Keep the
          // ordinary painted reveal for the rest of this shot.
        }
      });
    }
    _clock
      ..duration = Duration(
        milliseconds: switch (speed) {
          'fast' => 1280,
          'slow' => 2660,
          _ => 2050,
        },
      )
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _art?.dispose();
    _picture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _picture == null ? null : (_) => clear(),
    onPointerSignal: _picture == null ? null : (_) => clear(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _scene, child: widget.child),
        if (_picture != null)
          IgnorePointer(
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('appearance-theme-reveal'),
                  painter: _picture,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class ThemeWavefront extends CustomPainter {
  ThemeWavefront(
    this.clock,
    this.image,
    this.themeId,
    this.art,
    this.card,
    this.captions,
    this.accent,
    this._liveCard,
  ) : optics = art.surface(themeId, image),
      super(repaint: clock);

  final Animation<double> clock;
  final ui.Image image;
  final WaterSurface? optics;
  void dispose() {
    optics?.dispose();
    image.dispose();
  }

  final ThemePassages art;
  final String themeId;
  final Rect card;
  final List<Rect?> captions;
  final Color accent;
  final Rect? Function() _liveCard;
  bool _moved = false;

  @override
  bool shouldRepaint(ThemeWavefront oldDelegate) => oldDelegate.image != image;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    if (t >= 1 || size.isEmpty) return;
    final frame = Offset.zero & size;
    final live = _liveCard();
    if (live == null || !frame.overlaps(live)) return;
    // A small toolbar shift is expected on static themes.
    // Drop the outgoing layer when the card changes columns.
    final shift = live.center - card.center;
    if (shift.distance > math.min(68, card.height * .33) ||
        (live.width - card.width).abs() > 12) {
      _moved = true;
    }
    canvas.save();
    canvas.clipRect(frame);
    if (!_moved) {
      canvas.save();
      if (optics?.hasOptics != true && art.keepsControlsLive(themeId)) {
        // Reveal just the changed play buttons before the wave arrives.
        for (int i = 1; i < math.min(3, captions.length); i++) {
          final caption = captions[i];
          if (caption == null) continue;
          final cut = caption.expandToInclude(caption.shift(shift)).inflate(1);
          canvas.clipRect(cut, clipOp: ui.ClipOp.difference);
        }
      }
      art.compose(canvas, themeId, size, live, t, image, optics);
      canvas.restore();
    }
    art.paint(
      canvas,
      themeId,
      size,
      live,
      t,
      accent,
      optics: _moved ? null : optics,
    );
    canvas.restore();
  }
}
