import 'package:flutter/widgets.dart';

import '../domain/models.dart' show Spot;
import '../recipe_checklist.dart' show GatheringRecipePoint;

/// The host supplies its map surfaces. The standalone companion can use its own.
class GatheringMapFrame extends InheritedWidget {
  const GatheringMapFrame({
    required this.dock,
    required this.pane,
    required this.finder,
    required this.zoomRail,
    required this.ornament,
    this.guideArtwork,
    this.guideLocations,
    required super.child,
    super.key,
  });

  final Widget Function(
    double opacity,
    Widget menu,
    Widget tools,
    Widget footer,
  )
  dock;
  final Widget Function(double opacity, double radius, Widget content) pane;
  final Widget Function(double opacity, Widget content) finder;
  final Widget Function(
    double opacity,
    double zoom,
    double min,
    double max,
    ValueChanged<double> onZoom,
    VoidCallback onReset,
    bool overview,
  )
  zoomRail;
  final Widget? ornament;
  final Widget Function(String name, double size)? guideArtwork;
  final Future<List<GatheringRecipePoint>> Function(Spot spot)? guideLocations;

  static GatheringMapFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GatheringMapFrame>();

  @override
  bool updateShouldNotify(GatheringMapFrame oldWidget) =>
      dock != oldWidget.dock ||
      pane != oldWidget.pane ||
      finder != oldWidget.finder ||
      zoomRail != oldWidget.zoomRail ||
      guideArtwork != oldWidget.guideArtwork ||
      guideLocations != oldWidget.guideLocations ||
      ornament != oldWidget.ornament;
}
