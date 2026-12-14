import 'package:flutter/widgets.dart';

/// The host supplies its map surfaces. The standalone companion can use its own.
class GatheringMapFrame extends InheritedWidget {
  const GatheringMapFrame({
    required this.dock,
    required this.pane,
    required this.finder,
    required this.zoomRail,
    required this.ornament,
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

  static GatheringMapFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GatheringMapFrame>();

  @override
  bool updateShouldNotify(GatheringMapFrame oldWidget) =>
      dock != oldWidget.dock ||
      pane != oldWidget.pane ||
      finder != oldWidget.finder ||
      zoomRail != oldWidget.zoomRail ||
      ornament != oldWidget.ornament;
}
