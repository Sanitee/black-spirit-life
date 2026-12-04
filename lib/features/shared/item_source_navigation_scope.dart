import 'package:flutter/material.dart';
import '../planner/planner_contracts.dart';

/// Shared by Planner, Recipe Book and Opportunities, including their dialogs.
class ItemSourceNavigationScope extends InheritedTheme {
  const ItemSourceNavigationScope({
    required this.openMap,
    required super.child,
    super.key,
  });
  final OpenPlannerMapLookup openMap;
  static OpenPlannerMapLookup? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ItemSourceNavigationScope>()
      ?.openMap;
  @override
  bool updateShouldNotify(ItemSourceNavigationScope oldWidget) =>
      openMap != oldWidget.openMap;
  @override
  Widget wrap(BuildContext context, Widget child) =>
      ItemSourceNavigationScope(openMap: openMap, child: child);
}
