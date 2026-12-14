part of 'production_node_path_cost.dart';

/// Each click extends the paths already shown. Full-network optimization is a
/// separate action which may replace earlier sites to lower the total cost.
class MaterialRoutePreview {
  const MaterialRoutePreview(this.plan, this.paths, this.next);

  final BdoNodeNetworkPlan plan;
  final Map<String, List<BdoProductionNodePath>> paths;
  final Map<String, BdoProductionNodePath> next;

  static MaterialRoutePreview calculate(
    ({
      List<BdoWorkerNode> nodes,
      BdoNodeNetworkRequest request,
      List<String> order,
      Map<String, Set<String>> eligibleTowns,
    })
    input,
  ) {
    final graph = _PreparedProductionNodePathService(input.nodes);
    final request = input.request;
    final context = graph._prepareRequest(
      currentNodeIds: request.currentNodeIds,
      allowedRootNodeIds: request.rootNodeIds,
    );
    final roots = context.roots;
    final saved = context.currentIndexes;
    final connected = {...saved};
    final paths = <String, List<BdoProductionNodePath>>{
      for (final id in request.desiredResourceNodeCounts.keys) id: [],
    };
    final sites = <String, Set<int>>{};
    for (final (index, node) in graph.nodes.indexed) {
      if (!node.isProductionNode || !node.isResourceNode) continue;
      for (final output in node.outputs) {
        if (paths.containsKey(output.resourceId)) {
          (sites[output.resourceId] ??= {}).add(index);
        }
      }
    }

    // One shortest-path tree serves all outstanding materials until a new
    // connection changes the incremental costs. Never use a farm as a bridge.
    const objective = _PathObjective.incrementalContributionPoints;
    List<_PathCandidate?>? tree;
    BdoProductionNodePath? cheapest(String id) {
      if (context.hasErrors) return null;
      final used = paths[id]!.map((p) => p.targetNodeId).toSet();
      _PathCandidate? best;
      for (final site in sites[id] ?? const <int>{}) {
        final nodeId = graph.nodes[site].id;
        if (used.contains(nodeId)) continue;
        final eligible = input.eligibleTowns[nodeId];
        if (eligible != null && eligible.isEmpty) continue;
        tree ??= graph._findBasePaths(
          roots: roots,
          currentIndexes: connected,
          objective: objective,
        );
        var candidate = graph._findEndpointPath(
          targetIndex: site,
          basePaths: tree!,
          roots: roots,
          currentIndexes: connected,
          objective: objective,
        );
        if (candidate == null) continue;
        // A town may be a valid network root without being able to send
        // a worker to this particular production site.
        if (eligible != null &&
            !eligible.contains(graph.nodes[candidate.path.first].id)) {
          final allowed = roots
              .where((i) => eligible.contains(graph.nodes[i].id))
              .toSet();
          if (allowed.isEmpty) continue;
          candidate = graph._findEndpointPath(
            targetIndex: site,
            basePaths: graph._findBasePaths(
              roots: allowed,
              currentIndexes: connected,
              objective: objective,
            ),
            roots: allowed,
            currentIndexes: connected,
            objective: objective,
          );
          if (candidate == null) continue;
        }
        if (best == null ||
            _compareCandidates(candidate, best, objective) < 0) {
          best = candidate;
        }
      }
      return best == null
          ? null
          : graph._buildPath(best, currentIndexes: connected, roots: roots);
    }

    final selected = <String, BdoProductionNodePath>{};
    final exhausted = <String>{};
    void add(String id) {
      final rows = paths[id];
      if (rows == null ||
          rows.length >= request.desiredResourceNodeCounts[id]! ||
          exhausted.contains(id)) {
        return;
      }
      final path = cheapest(id);
      if (path == null) {
        exhausted.add(id);
        return;
      }
      rows.add(path);
      selected.putIfAbsent(path.targetNodeId, () => path);
      for (final nodeId in path.orderedNodeIds) {
        if (connected.add(graph.indexById[nodeId]!)) tree = null;
      }
    }

    for (final id in input.order) {
      add(id);
    }
    // Restored preferences may contain counts without individual click history.
    for (final entry in request.desiredResourceNodeCounts.entries) {
      while (paths[entry.key]!.length < entry.value &&
          !exhausted.contains(entry.key)) {
        add(entry.key);
      }
    }
    final next = <String, BdoProductionNodePath>{
      for (final id in paths.keys) id: ?cheapest(id),
    };

    final edges = <(String, String), BdoNodeNetworkEdgeChange>{};
    final added = connected.difference(saved).difference(roots);
    final addedIds = {for (final i in added) graph.nodes[i].id};
    for (final path in selected.values) {
      for (final edge in path.edges) {
        final a = edge.fromNodeId;
        final b = edge.toNodeId;
        edges[a.compareTo(b) < 0 ? (a, b) : (b, a)] = BdoNodeNetworkEdgeChange(
          firstNodeId: a,
          secondNodeId: b,
          kind: addedIds.contains(a) || addedIds.contains(b)
              ? BdoNodeNetworkChangeKind.connect
              : BdoNodeNetworkChangeKind.retained,
        );
      }
    }
    int cp(Set<int> indices) => indices.fold(
      0,
      (sum, index) => sum + graph.nodes[index].contributionPoints,
    );
    final plan = BdoNodeNetworkPlan(
      optimizationMode: BdoNodeNetworkOptimizationMode.scalable,
      contributionPointBudget: request.contributionPointBudget,
      totalContributionPoints: cp(connected),
      currentContributionPoints: cp(saved),
      requestedNodeCountByResource: request.desiredResourceNodeCounts,
      workerNodeIdsByResource: {
        for (final row in paths.entries)
          row.key: [for (final path in row.value) path.targetNodeId],
      },
      selectedNodeIds: [for (final i in connected) graph.nodes[i].id],
      selectedRootNodeIds: selected.values
          .map((p) => p.rootNodeId)
          .toSet()
          .toList(),
      selectedProductionNodeIds: selected.keys.toList(),
      changeSet: BdoNodeNetworkChangeSet(
        retainedNodeIds: [for (final i in saved) graph.nodes[i].id],
        connectNodeIds: addedIds.toList(),
        disconnectNodeIds: const [],
        edges: edges.values.toList(),
        connectContributionPoints: cp(added),
        disconnectContributionPoints: 0,
      ),
    );
    return MaterialRoutePreview(plan, paths, next);
  }
}
