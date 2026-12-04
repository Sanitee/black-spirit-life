import 'package:flutter/widgets.dart';

import '../../domain/state/planner_state.dart';
import '../../visual/visual.dart';

Widget appearanceSceneBackdrop(
  AppearanceSettings appearance, {
  required bool reducedMotion,
  String? backgroundId,
}) => StandardBackdrop(
  backgroundId: backgroundId ?? appearance.background,
  blurSigma: appearance.backdropBlur * 12,
  atmosphere: StandardAtmosphere(
    reduceMotion: reducedMotion,
    settings: AtmosphereVisualSettings(
      style: appearance.particleStyle,
      density: appearance.particleDensity,
      opacity: appearance.particleOpacity,
      minimumSize: appearance.particleMinSize * appearance.particleSize,
      maximumSize: appearance.particleMaxSize * appearance.particleSize,
      blur: appearance.particleBlur,
      speed: appearance.motionSpeed,
      strength: appearance.motionIntensity,
      hue: appearance.particleHue,
      customColor: appearance.particleCustomColor,
      rainbow: appearance.particleRainbow,
      neon: appearance.particleNeon,
      animated: appearance.liveBackdrop,
    ),
  ),
);
