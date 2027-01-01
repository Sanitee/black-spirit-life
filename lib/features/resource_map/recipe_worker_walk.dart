import 'package:bdo_map_core/bdo_map_core.dart';

/// Some farm subnodes have the same generic name, even for different crops.
/// Compare with all plots on the farm so a filter cannot rename a twin.
({String item, String label})? workerFarmPlot(
  BdoResourceMapDataset data,
  BdoWorkerNode node,
) {
  if (!node.isProductionNode || node.nodeType != 'Farm') return null;
  final primary = node.outputs.where((o) => o.isPrimary);
  if (primary.length != 1) return null;
  final item = primary.single;
  final parent = data.workerNodesById[node.parentId];
  if (parent == null) return null;
  final others = parent.linkIds
      .where((id) => id != node.id)
      .map((id) => data.workerNodesById[id])
      .nonNulls
      .where(
        (n) =>
            n.parentId == parent.id &&
            n.outputs.any(
              (o) => o.isPrimary && o.resourceId == item.resourceId,
            ),
      );
  var label = item.name;
  if (others.length == 1) {
    final other = others.single.location;
    final dx = node.location.x - other.x;
    final dz = node.location.z - other.z;
    if (dx != 0 || dz != 0) {
      final side = dx.abs() >= dz.abs()
          ? (dx < 0 ? 'West' : 'East')
          : (dz < 0 ? 'South' : 'North');
      label = '${item.name} · $side';
    }
  }
  return (item: item.name, label: label);
}

/// Order only the selected paths. A short jump on the map never authorizes
/// another connection or changes the CP cost of the plan.
List<BdoWorkerNode> orderedWorkerWalk(
  BdoResourceMapDataset data,
  Iterable<BdoProductionNodePath> paths,
) {
  final routes = paths.toList();
  if (routes.isEmpty) return const [];
  final nodes = data.workerNodesById;
  final roots = routes.map((path) => path.rootNodeId).toSet();
  final next = <String, Set<String>>{};
  final pending = <String, int>{};
  final reached = <String>{};
  for (final path in routes) {
    String? previous;
    for (final id in path.orderedNodeIds) {
      if (roots.contains(id)) {
        previous = null;
        continue;
      }
      if (!nodes.containsKey(id) || id == previous) continue;
      pending.putIfAbsent(id, () => 0);
      if (previous == null) {
        reached.add(id);
      } else if ((next[previous] ??= {}).add(id)) {
        pending[id] = pending[id]! + 1;
      }
      previous = id;
    }
  }
  if (pending.isEmpty) return const [];

  // Regions are blank in the packaged map. Use the actual Velia landmark
  // even when a plan begins just outside town on another town's network.
  final velia = data.workerNodes.where((n) => n.name == 'Velia').firstOrNull;
  final fallback = (roots.toList()..sort())
      .map((id) => nodes[id])
      .nonNulls
      .firstOrNull;
  var from = (velia ?? fallback)?.location.mapPoint ?? BdoMapPoint.zero;
  final ready = reached.where((id) => pending[id] == 0).toSet();
  final sameSite = <String>{};
  final walk = <BdoWorkerNode>[];
  while (pending.isNotEmpty) {
    // When routes from opposite towns cross in both directions there may
    // be a cycle. Only break it at a node already reachable from a town.
    final choices = sameSite.isNotEmpty
        ? sameSite
        : ready.isNotEmpty
        ? ready
        : reached;
    String? nearest;
    var bestDistance = double.infinity;
    for (final id in choices) {
      final distance = from.distanceTo(nodes[id]!.location.mapPoint);
      if (nearest == null ||
          distance < bestDistance ||
          (distance == bestDistance && id.compareTo(nearest) < 0)) {
        nearest = id;
        bestDistance = distance;
      }
    }
    final node = nodes[nearest]!;
    walk.add(node);
    from = node.location.mapPoint;
    pending.remove(node.id);
    reached.remove(node.id);
    ready.remove(node.id);
    sameSite.remove(node.id);
    for (final child in next[node.id] ?? const <String>{}) {
      final count = pending[child];
      if (count == null) continue;
      reached.add(child);
      pending[child] = count - 1;
      if (count == 1) {
        ready.add(child);
        // Finish a farm's production sites together before moving the map.
        if (nodes[child]!.isProductionNode) sameSite.add(child);
      }
    }
  }
  return List.unmodifiable(walk);
}
