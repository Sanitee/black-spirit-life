import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/state/water_motion_settings.dart';
import '../foundations/theme_spec.dart';
import 'water_scenery.dart';
import 'water_themes.dart';

/// Only the decorative layers subscribe to the scene controls.
class WaterMotionScope
    extends InheritedNotifier<ValueListenable<WaterMotionSettings>> {
  const WaterMotionScope({
    super.key,
    required super.notifier,
    required super.child,
  });

  static WaterMotion? _motion(BuildContext context, ThemeSpec spec) {
    if (MediaQuery.maybeDisableAnimationsOf(context) == true ||
        !TickerMode.valuesOf(context).enabled) {
      return null;
    }
    final scope = context
        .dependOnInheritedWidgetOfExactType<WaterMotionScope>();
    final motion = scope?.notifier?.value.forTheme(spec.id);
    return motion?.animated == true ? motion : null;
  }
}

/// The workspace, rail and their still versions share the same crop and tint.
class WaterScene extends StatelessWidget {
  const WaterScene(this.spec, {super.key, this.active = true})
    : rail = false,
      transparentStill = false;
  const WaterScene.rail(
    this.spec, {
    super.key,
    this.active = true,
    this.transparentStill = false,
  }) : rail = true;

  final ThemeSpec spec;
  final bool active;
  final bool rail;
  final bool transparentStill;

  @override
  Widget build(BuildContext context) {
    final motion = active ? WaterMotionScope._motion(context, spec) : null;
    final moving = motion == null
        ? null
        : WaterScenery(
            spec: spec,
            rail: rail,
            speed: motion.speed / 100,
            strength: motion.strength / 100,
            paused: motion.paused,
          );
    if (!rail) return WaterBackdrop(spec, image: moving);
    if (moving != null) return moving;
    if (transparentStill) return const SizedBox.expand();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: spec.palette.canvasDeep,
        image: DecorationImage(
          image: AssetImage('assets/water/${spec.id}-rail.webp'),
          fit: BoxFit.cover,
          alignment: Alignment.bottomCenter,
          filterQuality: FilterQuality.medium,
          opacity: spec == WaterThemes.blueBelow ? .68 : .94,
        ),
      ),
    );
  }
}
