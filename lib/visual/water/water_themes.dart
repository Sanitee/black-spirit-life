import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';
import '../sakura_night_garden/sakura_spec.dart';

/// The illustrated water palettes share the dense workstation layout. Each
/// has its own neutral ramp and independent action, heading and rim colours.
abstract final class WaterThemes {
  static final stillwater = _theme(
    'stillwater',
    'Stillwater',
    deep: const Color(0xff050e20),
    surface: const Color(0xff102039),
    raised: const Color(0xff1d344e),
    accent: const Color(0xff85c9f8),
    highlight: const Color(0xffc6e4ff),
    rim: const Color(0xff87bde2),
    muted: const Color(0xffadc3d9),
    text: const Color(0xffedf3ff),
    secondary: const Color(0xffffd6a2),
  );
  static final blueBelow = _theme(
    'blue-below',
    'The Blue Below',
    deep: const Color(0xff040b23),
    surface: const Color(0xff101932),
    raised: const Color(0xff1e3055),
    accent: const Color(0xffbdb2fa),
    highlight: const Color(0xffd7d1ff),
    rim: const Color(0xff9aaaf1),
    muted: const Color(0xffafc2e0),
    text: const Color(0xffeef5ff),
    secondary: const Color(0xff6be0fe),
  );
  static final koiRain = _theme(
    'koi-rain',
    'Koi in the Rain',
    deep: const Color(0xff051626),
    surface: const Color(0xff0c2436),
    raised: const Color(0xff1f3a4b),
    accent: const Color(0xffedb78f),
    highlight: const Color(0xffffdaca),
    rim: const Color(0xff85c9ce),
    muted: const Color(0xffafc4ce),
    text: const Color(0xfff1f5f7),
    secondary: const Color(0xff70cecf),
  );
  static final all = List<ThemeSpec>.unmodifiable([
    stillwater,
    blueBelow,
    koiRain,
  ]);

  static ThemeSpec _theme(
    String id,
    String name, {
    required Color deep,
    required Color surface,
    required Color raised,
    required Color accent,
    required Color highlight,
    required Color rim,
    required Color muted,
    required Color text,
    required Color secondary,
  }) {
    final p = ThemePalette(
      canvas: Color.lerp(deep, surface, .45)!,
      canvasDeep: deep,
      surface: surface,
      surfaceRaised: raised,
      surfaceInset: Color.lerp(deep, surface, .19)!,
      primary: accent,
      primaryBright: highlight,
      secondary: secondary,
      trim: Color.lerp(raised, rim, .48)!,
      trimBright: rim,
      text: text,
      textMuted: muted,
      success: const Color(0xff8adbc0),
      warning: const Color(0xffffcd8b),
      danger: const Color(0xffff9eae),
      shadow: const Color(0x96010614),
      specular: rim.withAlpha(54),
    );
    final font = SakuraNightGardenSpec.typography;
    LinearGradient depth(List<Color> colors) => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colors,
    );
    return ThemeSpec(
      id: id,
      displayName: name,
      family: RetainedVisualFamily.water,
      layoutProfile: ThemeLayoutProfile.denseSplitWorkspace,
      brightness: Brightness.dark,
      geometry: SakuraNightGardenSpec.geometry,
      palette: p,
      typography: ThemeTypography(
        display: font.display.copyWith(color: text),
        section: font.section.copyWith(
          color: text,
          shadows: [
            Shadow(color: deep, blurRadius: 4, offset: const Offset(0, 1)),
          ],
        ),
        body: font.body.copyWith(color: text),
        meta: font.meta.copyWith(color: muted),
        label: font.label.copyWith(color: muted),
        button: font.button.copyWith(color: text),
      ),
      materials: ThemeMaterials(
        canvas: depth([surface, deep]),
        surface: depth([Color.lerp(raised, surface, .4)!, surface, deep]),
        surfaceRaised: depth([raised, surface, p.surfaceInset]),
        primary: depth([Color.lerp(raised, accent, .22)!, raised, surface]),
        secondary: depth([raised, deep]),
        modalScrim: deep.withAlpha(188),
        lowShadow: [
          BoxShadow(
            color: p.shadow.withAlpha(80),
            offset: const Offset(0, 2),
            blurRadius: 6,
          ),
        ],
        highShadow: [
          BoxShadow(
            color: p.shadow,
            offset: const Offset(0, 8),
            blurRadius: 28,
          ),
        ],
      ),
      motion: const ThemeMotionCapabilities(
        interactionDuration: Duration(milliseconds: 160),
        supportsAtmosphere: false,
        supportsButtonEffects: false,
        supportsOrnament: true,
      ),
    );
  }
}

class WaterBackdrop extends StatelessWidget {
  const WaterBackdrop(this.spec, {super.key, this.image});
  final ThemeSpec spec;
  final Widget? image;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: spec.palette.canvasDeep,
    child: Stack(
      fit: StackFit.expand,
      children: [
        image ??
            Image.asset(
              'assets/water/${spec.id}-pond.webp',
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
            ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .105, .205, .35, 1],
              colors: [
                spec.palette.canvasDeep.withAlpha(
                  spec == WaterThemes.blueBelow ? 156 : 98,
                ),
                spec.palette.canvasDeep.withAlpha(
                  spec == WaterThemes.koiRain ? 48 : 100,
                ),
                spec.palette.canvasDeep.withAlpha(45),
                spec.palette.canvasDeep.withAlpha(115),
                spec.palette.canvasDeep.withAlpha(62),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class WaterOrnament extends StatelessWidget {
  const WaterOrnament(
    this.spec,
    this.part, {
    this.width,
    this.height = 26,
    super.key,
  });
  final ThemeSpec spec;
  final String part;
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final divider = part == 'line' || part == 'right';
    final art = Image.asset(
      'assets/water/${spec.id}-$part.png',
      width: width,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    );
    if (!divider) return art;
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth || box.maxWidth <= height * 3) return art;
        return Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        spec.palette.trim.withAlpha(110),
                        spec.palette.trimBright.withAlpha(204),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            art,
          ],
        );
      },
    );
  }
}
