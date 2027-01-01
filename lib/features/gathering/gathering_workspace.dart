import 'dart:io';

import 'package:bdo_gathering_companion/bdo_gathering_companion.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../visual/foundations/theme_spec.dart';
import '../resource_map/resource_map_theme_adapter.dart';
import '../shared/shared_silver_amount.dart';
import '../shared/source_availability_badges.dart';
import 'gathering_field_points.dart';

CompanionVisualPalette gatheringPaletteForTheme(ThemeSpec theme) {
  final p = theme.palette;
  return CompanionVisualPalette(
    brightness: theme.brightness,
    canvas: p.canvas,
    canvasDeep: p.canvasDeep,
    surface: p.surface,
    raised: p.surfaceRaised,
    inset: p.surfaceInset,
    ink: p.text,
    // Keep the same warm text hue, with extra strength over the map's glass.
    muted: Color.lerp(p.textMuted, p.text, .27)!,
    accent: p.primary,
    accentBright: p.primaryBright,
    gold: p.secondary,
    edge: p.trim,
    // Opportunities uses the theme's coloured metal, not its pale reflection.
    rim: p.trimBright,
    positive: p.success,
    warning: p.warning,
    danger: p.danger,
  );
}

class GatheringWorkspace extends StatelessWidget {
  const GatheringWorkspace({
    required this.dataDirectory,
    this.durabilityController,
    this.marketRegion = 'eu',
    this.sharedMarketLoader,
    this.sharedMarketUpdates,
    this.marketFreshFor = const Duration(minutes: 2),
    this.theme,
    this.recipeChecklistBuilder,
    this.itemLabel,
    this.recipeChecklistController,
    this.onReturnToResourceMap,
    this.loadGuideMap,
    this.guideArtwork,
    super.key,
  });

  final Directory dataDirectory;
  final GatheringDurabilityController? durabilityController;
  final String marketRegion;
  final GatheringSharedMarketLoader? sharedMarketLoader;
  final Stream<GatheringMarketReceipt>? sharedMarketUpdates;
  final Duration marketFreshFor;
  final ValueListenable<ThemeSpec>? theme;
  final Widget Function(String, Widget)? itemLabel;
  final GatheringRecipeChecklistBuilder? recipeChecklistBuilder;
  final GatheringRecipeChecklistController? recipeChecklistController;
  final VoidCallback? onReturnToResourceMap;
  final Future<BdoResourceMapDataset> Function()? loadGuideMap;
  final Widget Function(String name, double size)? guideArtwork;

  @override
  Widget build(BuildContext context) {
    final source = theme;
    if (source == null) {
      return ThemeSpecScope.maybeOf(context) == null
          ? _feature(null)
          : _presentedFeature(ThemeSpecScope.of(context));
    }
    return ValueListenableBuilder<ThemeSpec>(
      valueListenable: source,
      builder: (context, value, child) =>
          ThemeSpecScope(spec: value, child: _presentedFeature(value)),
    );
  }

  Widget _presentedFeature(ThemeSpec theme) => presentation(
    theme: theme,
    itemLabel: itemLabel,
    guideArtwork: guideArtwork,
    loadGuideMap: loadGuideMap,
    child: _feature(gatheringPaletteForTheme(theme)),
  );

  /// Same desktop glass, map tools and item labels for live and preview hosts.
  static Widget presentation({
    required ThemeSpec theme,
    required Widget child,
    Widget Function(String, Widget)? itemLabel,
    Widget Function(String, double)? guideArtwork,
    Future<BdoResourceMapDataset> Function()? loadGuideMap,
  }) {
    final colors = resourceMapChromeThemeForPlannerTheme(theme);
    final ornament = mapHeaderOrnament(theme);
    return GatheringMapFrame(
      ornament: ornament,
      guideArtwork: guideArtwork,
      guideLocations: loadGuideMap == null
          ? null
          : (spot) => gatheringFieldPoints(spot, loadGuideMap),
      dock: (opacity, menu, tools, footer) => ResourceMapChromeTheme(
        data: colors.withUiOpacity(opacity),
        child: ResourceMapFieldDesk(
          title: 'Gathering Map',
          headerOrnament: ornament,
          navigation: menu,
          tools: tools,
          controls: footer,
        ),
      ),
      zoomRail: (opacity, zoom, min, max, onZoom, onReset, overview) =>
          ResourceMapChromeTheme(
            data: colors.withUiOpacity(opacity),
            child: MapZoomRail(
              value: zoom,
              min: min,
              max: max,
              onZoomChanged: onZoom,
              onReset: onReset,
              resetLabel: overview
                  ? 'Show all matching spots'
                  : 'Recenter spot',
            ),
          ),
      finder: (opacity, content) => ResourceMapChromeTheme(
        data: colors.withUiOpacity(opacity),
        child: ResourceMapGlassPane(
          key: const ValueKey('gathering-spots-glass'),
          sidebarFade: true,
          radius: 14,
          child: content,
        ),
      ),
      pane: (opacity, radius, content) => ResourceMapChromeTheme(
        data: colors.withUiOpacity(opacity),
        child: ResourceMapGlassPane(radius: radius, child: content),
      ),
      child: GatheringSharedMarketStyle(itemLabel: itemLabel, child: child),
    );
  }

  Widget _feature(CompanionVisualPalette? palette) => GatheringCompanionFeature(
    recipeChecklistBuilder: recipeChecklistBuilder,
    recipeChecklistController: recipeChecklistController,
    onReturnToResourceMap: onReturnToResourceMap,
    visualPalette: palette,
    dataDirectory: dataDirectory,
    durabilityController: durabilityController,
    marketRegion: marketRegion,
    sharedMarketLoader: sharedMarketLoader,
    sharedMarketUpdates: sharedMarketUpdates,
    marketFreshFor: marketFreshFor,
    // Importing a standalone journal remains an explicit user action.
  );
}

/// Presentation adapter shared by the hosted feature and native review fixtures.
class GatheringSharedMarketStyle extends StatelessWidget {
  const GatheringSharedMarketStyle({
    required this.child,
    this.itemLabel,
    super.key,
  });
  final Widget Function(String, Widget)? itemLabel;
  final Widget child;
  @override
  Widget build(BuildContext context) => GatheringMarketPresentation(
    itemLabel: itemLabel,
    stockBuilder: (context, {required stock, preorders, stockKey}) =>
        SourceAvailabilityBadges(
          stock: stock,
          preorders: preorders,
          stockKey: stockKey,
        ),
    silverBuilder:
        (
          context, {
          required value,
          required style,
          prefix = '',
          suffix = '',
          textKey,
        }) => SharedSilverAmount(
          value: value,
          style: style.copyWith(color: context.visualTheme.palette.text),
          prefix: prefix,
          suffix: suffix,
          textKey: textKey,
        ),
    child: child,
  );
}

@visibleForTesting
Future<void> migrateLegacyGatheringSessions({
  required Directory destinationDirectory,
  Directory? legacyDirectory,
}) async {
  final roamingPath = Platform.environment['APPDATA']?.trim();
  final sourceDirectory =
      legacyDirectory ??
      (roamingPath == null || roamingPath.isEmpty
          ? null
          : Directory(
              '$roamingPath${Platform.pathSeparator}BDO Gathering Companion',
            ));
  if (sourceDirectory == null ||
      sourceDirectory.absolute.path.toLowerCase() ==
          destinationDirectory.absolute.path.toLowerCase()) {
    return;
  }

  final source = File(
    '${sourceDirectory.path}${Platform.pathSeparator}sessions.json',
  );
  final destination = File(
    '${destinationDirectory.path}${Platform.pathSeparator}sessions.json',
  );
  if (!await source.exists() || await destination.exists()) return;

  await destinationDirectory.create(recursive: true);
  await _copyGatheringFileWithoutOverwrite(source, destination);

  final sourceBackup = File('${source.path}.bak');
  final destinationBackup = File('${destination.path}.bak');
  if (await sourceBackup.exists() && !await destinationBackup.exists()) {
    await _copyGatheringFileWithoutOverwrite(sourceBackup, destinationBackup);
  }
}

Future<void> _copyGatheringFileWithoutOverwrite(
  File source,
  File destination,
) async {
  if (await destination.exists()) return;
  final temporary = File('${destination.path}.legacy-import');
  try {
    await source.copy(temporary.path);
    if (await destination.exists()) return;
    await temporary.rename(destination.path);
  } finally {
    if (await temporary.exists()) await temporary.delete();
  }
}
