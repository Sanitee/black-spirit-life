import 'package:bdo_map_core/bdo_map_core.dart';

/// A read-only comparison of the exact plans the adjustment button switches
/// between. A change to a filtered view must never reprice the shared roads.
class RecipeWorkerAdjustment {
  const RecipeWorkerAdjustment._({
    required this.owner,
    required this.add,
    required this.site,
    required this.place,
    required this.material,
    required this.edges,
    required this.nodeDelta,
    required this.lodgingDelta,
    required this.remaining,
  });

  final Object owner;
  final bool add;
  final BdoWorkerNode site;
  final String place;
  final String material;
  final List<(BdoWorkerNode, BdoWorkerNode)> edges;
  final int nodeDelta;
  final int lodgingDelta;
  final int remaining;

  int get total => nodeDelta + lodgingDelta;
  static String signed(int value) => value > 0 ? '+$value' : '$value';

  static RecipeWorkerAdjustment? compare({
    required Object owner,
    required BdoResourceMapDataset data,
    required BdoRecipeWorkerPlan before,
    required BdoRecipeWorkerPlan after,
    required BdoWorkerRecipeDemand demand,
    required bool add,
    String? resourceId,
  }) {
    final larger = add ? after : before;
    final smaller = add ? before : after;
    // Each manual change adds or drops exactly one production path.
    final changed = larger.paths.keys
        .where((id) => !smaller.paths.containsKey(id))
        .singleOrNull;
    final site = data.workerNodesById[changed];
    if (site == null) return null;
    final product =
        resourceId ??
        site.resourceIds.where(demand.resourceUnits.containsKey).firstOrNull;
    final parent = data.workerNodesById[site.parentId];
    final place = site.siteName == site.name
        ? parent?.siteName ?? site.siteName
        : site.siteName;

    (String, String) pair(String a, String b) =>
        a.compareTo(b) < 0 ? (a, b) : (b, a);
    final retained = {
      for (final path in smaller.paths.values)
        for (final edge in path.edges) pair(edge.fromNodeId, edge.toNodeId),
    };
    final change = <(BdoWorkerNode, BdoWorkerNode)>[];
    for (final edge in larger.paths[changed]!.edges) {
      if (!retained.add(pair(edge.fromNodeId, edge.toNodeId))) continue;
      final from = data.workerNodesById[edge.fromNodeId];
      final to = data.workerNodesById[edge.toNodeId];
      if (from != null && to != null) change.add(add ? (from, to) : (to, from));
    }
    return RecipeWorkerAdjustment._(
      owner: owner,
      add: add,
      site: site,
      place: place,
      material: data.resourcesById[product]?.name ?? demand.name,
      edges: List.unmodifiable(add ? change : change.reversed),
      nodeDelta: after.nodeCp - before.nodeCp,
      lodgingDelta: after.lodgingCp - before.lodgingCp,
      remaining: after.remaining,
    );
  }
}
