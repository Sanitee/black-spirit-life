import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../visual/visual.dart';
import '../shared/availability_game_icon.dart';
import 'planner_keys.dart';

/// Positive, independent controls. The caller translates the saved ignore flag.
class PlannerLightControls extends StatefulWidget {
  const PlannerLightControls({
    required this.fullAmount,
    required this.useInventory,
    required this.onFullAmountChanged,
    required this.onUseInventoryChanged,
    required this.feedbackWidth,
    super.key,
  });

  final bool fullAmount;
  final bool useInventory;
  final ValueChanged<bool> onFullAmountChanged;
  final ValueChanged<bool> onUseInventoryChanged;
  final double feedbackWidth;

  static TextStyle labelStyle(BuildContext context) => context
      .visualTheme
      .typography
      .button
      .copyWith(fontSize: 11, height: 12 / 11, fontWeight: FontWeight.w600);

  static double buttonSize(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: 'Amount', style: labelStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final size = math
        .max(52.0, math.max(painter.width + 10, painter.height * 2 + 18))
        .ceilToDouble();
    painter.dispose();
    return size;
  }

  static double pairWidth(BuildContext context) => buttonSize(context) * 2 + 8;

  static const fullOnMessage = 'Craft full amount, even if already owned.';
  static const fullOffMessage = "Craft only what's missing.";

  @override
  State<PlannerLightControls> createState() => _PlannerLightControlsState();
}

class _PlannerLightControlsState extends State<PlannerLightControls> {
  Timer? _dismiss;
  String? _message;

  void _changed(bool full, bool value) {
    _dismiss?.cancel();
    setState(
      () => _message = full
          ? (value
                ? PlannerLightControls.fullOnMessage
                : PlannerLightControls.fullOffMessage)
          : (value ? 'Use inventory' : 'Ignore inventory'),
    );
    _dismiss = Timer(Duration(milliseconds: full && value ? 2800 : 1900), () {
      if (mounted) setState(() => _message = null);
    });
    (full ? widget.onFullAmountChanged : widget.onUseInventoryChanged)(value);
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        context.visualTheme.motion.interactionDuration == Duration.zero ||
        !TickerMode.valuesOf(context).enabled;
    final size = PlannerLightControls.buttonSize(context);
    // The command band's existing lower gap holds feedback, without shifting
    // either the controls or the recipe list when a setting changes.
    return SizedBox(
      width: size * 2 + 8,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            children: [
              PlannerLightButton(
                key: PlannerActionKeys.p05,
                value: widget.fullAmount,
                label: 'Craft full amount regardless of target inventory',
                size: size,
                onChanged: (value) => _changed(true, value),
              ),
              const SizedBox(width: 8),
              PlannerLightButton(
                key: PlannerActionKeys.p06,
                value: widget.useInventory,
                label: 'Use inventory',
                inventory: true,
                size: size,
                onChanged: (value) => _changed(false, value),
              ),
            ],
          ),
          Positioned(
            top: size + 5,
            right: 0,
            width: widget.feedbackWidth,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                reverseDuration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topRight,
                  children: [...previous, ?current],
                ),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .12),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: _message == null
                    ? const SizedBox.shrink()
                    : Semantics(
                        key: ValueKey(_message),
                        liveRegion: true,
                        child: Text(
                          _message!,
                          textAlign: TextAlign.right,
                          style: context.visualTheme.typography.body.copyWith(
                            fontSize: 11,
                            height: 1.25,
                            color: context.visualTheme.palette.textMuted,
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
}

class PlannerLightButton extends StatefulWidget {
  const PlannerLightButton({
    required this.value,
    required this.label,
    required this.size,
    required this.onChanged,
    this.inventory = false,
    super.key,
  });

  final bool value;
  final String label;
  final double size;
  final bool inventory;
  final ValueChanged<bool> onChanged;

  @override
  State<PlannerLightButton> createState() => _PlannerLightButtonState();
}

class _PlannerLightButtonState extends State<PlannerLightButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 570),
    value: widget.value ? 1 : 0,
  );
  final _focus = FocusNode();
  bool _focused = false;
  bool _pressed = false;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        context.visualTheme.motion.interactionDuration == Duration.zero ||
        !TickerMode.valuesOf(context).enabled;
    if (_reduced) _light.value = widget.value ? 1 : 0;
  }

  @override
  void didUpdateWidget(PlannerLightButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      if (_reduced) {
        _light.value = widget.value ? 1 : 0;
      } else {
        _light.animateTo(widget.value ? 1 : 0, curve: Curves.easeOutCubic);
      }
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _light.dispose();
    super.dispose();
  }

  void _activate() => widget.onChanged(!widget.value);

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final palette = spec.palette;
    final lit = spec.isIlluminatedLedger
        ? palette.primary
        : palette.primaryBright;
    return Semantics(
      button: true,
      enabled: true,
      toggled: widget.value,
      label: widget.label,
      onTap: _activate,
      child: ExcludeSemantics(
        child: FocusableActionDetector(
          focusNode: _focus,
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _activate();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) {
              _focus.requestFocus();
              setState(() => _pressed = true);
            },
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: _activate,
            child: SizedBox.square(
              dimension: widget.size,
              child: AnimatedContainer(
                duration: _reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 230),
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(0, _pressed ? 1 : 0, 0),
                padding: const EdgeInsets.all(2),
                child: AnimatedBuilder(
                  animation: _light,
                  builder: (context, _) {
                    final glow = (_light.value / .77).clamp(0.0, 1.0);
                    final glyph = Color.lerp(
                      palette.textMuted,
                      spec.isIlluminatedLedger ? palette.primary : palette.text,
                      glow,
                    )!;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        gradient: spec.materials.surfaceRaised,
                        border: Border.all(
                          color: _focused
                              ? lit
                              : Color.lerp(
                                  palette.trim.withAlpha(120),
                                  lit.withAlpha(170),
                                  glow,
                                )!,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(_pressed ? 20 : 65),
                            offset: Offset(0, _pressed ? 1 : 2),
                            blurRadius: _pressed ? 2 : 4,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(3),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color.alphaBlend(
                                      lit.withAlpha((30 * glow).round()),
                                      palette.surfaceRaised,
                                    ),
                                    palette.surfaceInset,
                                  ],
                                ),
                                border: Border.all(
                                  color: palette.trim.withAlpha(50),
                                ),
                              ),
                            ),
                            ClipRect(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: ClipRect(
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    heightFactor: _light.value,
                                    child: SizedBox(
                                      height: widget.size - 10,
                                      width: widget.size - 10,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                          border: Border.all(
                                            color: lit.withAlpha(150),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: widget.inventory
                                    ? AvailabilityGameIcon(
                                        artwork: AvailabilityArtwork.inventory,
                                        size: 22,
                                        color: glyph,
                                      )
                                    : Text(
                                        'Full\nAmount',
                                        textAlign: TextAlign.center,
                                        style: PlannerLightControls.labelStyle(
                                          context,
                                        ).copyWith(color: glyph),
                                      ),
                              ),
                            ),
                            Positioned(
                              left: (widget.size - 10 - 13) / 2,
                              right: (widget.size - 10 - 13) / 2,
                              bottom: 4,
                              height: 2,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: palette.trim.withAlpha(55),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    widthFactor: glow,
                                    heightFactor: 1,
                                    child: ColoredBox(color: lit),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
