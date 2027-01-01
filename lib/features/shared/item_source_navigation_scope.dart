import 'package:flutter/material.dart';
import '../planner/planner_contracts.dart';

/// Shared by Planner, Recipe Book and Opportunities, including their dialogs.
class ItemSourceNavigationScope extends InheritedTheme {
  const ItemSourceNavigationScope({
    required this.openMap,
    this.workerGuide,
    this.onVisit,
    required super.child,
    super.key,
  });
  final OpenPlannerMapLookup openMap;
  final void Function(BuildContext, PlannerMapLookupRequest)? onVisit;
  final Widget Function(String, VoidCallback)? workerGuide;
  static Widget Function(String, VoidCallback)? guideOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ItemSourceNavigationScope>()
          ?.workerGuide;
  static OpenPlannerMapLookup? maybeOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<ItemSourceNavigationScope>();
    if (scope == null) return null;
    final visit = scope.onVisit;
    return visit == null ? scope.openMap : (request) => visit(context, request);
  }

  @override
  bool updateShouldNotify(ItemSourceNavigationScope oldWidget) =>
      openMap != oldWidget.openMap ||
      onVisit != oldWidget.onVisit ||
      workerGuide != oldWidget.workerGuide;
  @override
  Widget wrap(BuildContext context, Widget child) => ItemSourceNavigationScope(
    openMap: openMap,
    onVisit: onVisit,
    workerGuide: workerGuide,
    child: child,
  );
}
