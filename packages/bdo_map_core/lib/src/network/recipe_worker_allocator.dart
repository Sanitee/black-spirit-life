import 'dart:math' as math;

import '../economics/worker_economics_data.dart';
import '../lodging/lodging_data.dart';
import '../lodging/lodging_optimizer.dart';
import '../model/resource_map_data.dart';
import 'node_network_models.dart';
import 'node_network_preferences.dart';
import 'production_node_path_cost.dart';

/// One complete-chain leaf. Alternatives are real recipe substitutions: a
/// resource's multiplier converts its output into units of this requirement.
class BdoWorkerRecipeDemand {
  BdoWorkerRecipeDemand({
    required this.id,
    required this.name,
    required this.quantity,
    required Map<String, double> resourceUnits,
  }) : resourceUnits = Map.unmodifiable(resourceUnits);
  final String id;
  final String name;
  final double quantity;
  final Map<String, double> resourceUnits;
}

class BdoRecipeWorkerPlan {
  BdoRecipeWorkerPlan({
    required this.budget,
    required this.demands,
    required Map<String, BdoProductionNodePath> paths,
    required Map<String, Map<String, double>> rates,
    required this.costs,
    this.lodgingByTown = const {},
    this.legacyRoutes = false,
  }) : paths = Map.unmodifiable(paths),
       rates = Map.unmodifiable(rates);
  final int budget;
  final List<BdoWorkerRecipeDemand> demands;
  final Map<String, BdoProductionNodePath> paths;
  final Map<String, Map<String, double>> rates;
  final Map<String, int> costs;
  final Map<String, LodgingPlan> lodgingByTown;
  final bool legacyRoutes;
  int get lodgingCp => lodgingByTown.values.fold(
    0,
    (n, t) => n + t.incrementalContributionPoints,
  );
  int get missingBeds =>
      lodgingByTown.values.fold(0, (n, t) => n + t.capacityShortfall);
  Set<String> get nodeIds => {
    for (final p in paths.values) ...p.orderedNodeIds,
  };
  int get nodeCp => nodeIds.fold(0, (sum, id) => sum + (costs[id] ?? 0));
  int get spent => nodeCp + lodgingCp;
  int get remaining => budget - spent;
  List<String> nodesFor(String demandId) =>
      paths.keys.where((id) => (rates[id]?[demandId] ?? 0) > 0).toList()
        ..sort();
  double coverage(BdoWorkerRecipeDemand d) =>
      paths.keys.fold<double>(0, (sum, id) => sum + (rates[id]?[d.id] ?? 0)) /
      d.quantity;
  BdoNodeNetworkPlan get network => networkFor(paths.values);

  /// Draw a subset of the existing allocation without repricing it or
  /// finding different paths. A guided stop follows just its town connection.
  BdoNodeNetworkPlan networkFor(
    Iterable<BdoProductionNodePath> visiblePaths, {
    String? stopAt,
    Set<String>? investedNodeIds,
  }) {
    final visible = <String>{};
    final roots = <String>{};
    final sites = <String>[];
    final edges = <String, BdoNodeNetworkEdgeChange>{};
    final predecessors = <String, String>{};
    for (final path in visiblePaths) {
      if (stopAt != null && !path.orderedNodeIds.contains(stopAt)) continue;
      roots.add(path.rootNodeId);
      for (final id in path.orderedNodeIds) {
        visible.add(id);
        if (id == stopAt) break;
      }
      if (stopAt == null || path.targetNodeId == stopAt) {
        sites.add(path.targetNodeId);
      }
      for (final edge in path.edges) {
        if (stopAt != null) predecessors[edge.toNodeId] = edge.fromNodeId;
        final pair = [edge.fromNodeId, edge.toNodeId]..sort();
        edges[pair.join('\u0000')] = BdoNodeNetworkEdgeChange(
          firstNodeId: pair[0],
          secondNodeId: pair[1],
          kind: BdoNodeNetworkChangeKind.connect,
        );
        if (edge.toNodeId == stopAt) break;
      }
      if (stopAt != null) break;
    }
    final ids = visible.toList()..sort();
    sites.sort();
    final byDemand = {
      for (final d in demands)
        d.id: [
          for (final id in sites)
            if ((rates[id]?[d.id] ?? 0) > 0) id,
        ],
    };
    final cost = ids.fold<int>(0, (sum, id) => sum + (costs[id] ?? 0));
    return BdoNodeNetworkPlan(
      optimizationMode: BdoNodeNetworkOptimizationMode.scalable,
      contributionPointBudget: budget,
      totalContributionPoints: cost,
      currentContributionPoints: 0,
      requestedNodeCountByResource: {
        for (final e in byDemand.entries) e.key: e.value.length,
      },
      workerNodeIdsByResource: byDemand,
      selectedNodeIds: ids,
      selectedRootNodeIds: roots.toList()..sort(),
      selectedProductionNodeIds: sites,
      investmentGuide:
          stopAt == null || investedNodeIds == null || !visible.contains(stopAt)
          ? null
          : BdoInvestmentGuide(
              stopId: stopAt,
              invested: visible.intersection(investedNodeIds),
              predecessors: predecessors,
            ),
      changeSet: BdoNodeNetworkChangeSet(
        retainedNodeIds: const [],
        connectNodeIds: ids,
        disconnectNodeIds: const [],
        edges: edges.values.toList(),
        connectContributionPoints: cost,
        disconnectContributionPoints: 0,
      ),
    );
  }
}

/// Deterministic, budget-bounded bottleneck-first allocation, not a claim of a
/// globally optimal worker simulation. Standard yield / base workload is used
/// only to compare relative supply. No worker stats, market prices, inventory,
/// lucky bonuses or personalized output forecasts enter the yield score.
/// With housing data the CP budget includes newly required lodging chains.
class BdoRecipeWorkerAllocator {
  BdoRecipeWorkerAllocator({
    required this.data,
    required this.economics,
    required Iterable<BdoWorkerRecipeDemand> demands,
    this.lodging,
    this.workerSettings,
    Set<String>? roots,
  }) : demands = List.unmodifiable(demands),
       roots = Set.unmodifiable(
         (roots ?? economics.verifiedFreeNetworkRootNodeIds(data))
             .intersection(economics.verifiedFreeNetworkRootNodeIds(data))
             .where(
               (id) =>
                   lodging == null ||
                   lodging.townsByNodeId[id]?.isWorkerTown == true,
             ),
       ),
       costs = Map.unmodifiable({
         for (final n in data.workerNodes) n.id: n.contributionPoints,
       }) {
    if (costs.values.any((cp) => cp < 0)) {
      throw ArgumentError('Invalid node CP');
    }
    if (this.demands.map((d) => d.id).toSet().length != this.demands.length ||
        this.demands.any(
          (d) =>
              !d.quantity.isFinite ||
              d.quantity <= 0 ||
              d.resourceUnits.values.any((v) => !v.isFinite || v <= 0),
        )) {
      throw ArgumentError('Invalid recipe demand');
    }
    final relevantIds = {
      for (final node in data.workerNodes)
        if (node.isProductionNode &&
            node.outputs.any(
              (o) => this.demands.any(
                (d) => d.resourceUnits.containsKey(o.resourceId),
              ),
            ))
          node.id,
    };
    for (final production in economics.productionNodesById.values.where(
      (p) => relevantIds.contains(p.nodeId),
    )) {
      _eligibleRoots[production.nodeId] = this.roots.where((id) {
        final town = economics.townsByNodeId[id];
        return production.townDistances.containsKey(id) &&
            town != null &&
            town.profiles.any(
              (p) => production.workerTypes.contains(p.workerType),
            );
      }).toSet();
    }
    // Reserve each shared output across the slots that can use it in
    // proportion to their physical requirements. One Wheat from a node can
    // supply either a fixed Wheat slot or a flexible grain slot, only once.
    final physicalDemand = <String, double>{};
    for (final demand in this.demands) {
      for (final resource in demand.resourceUnits.entries) {
        physicalDemand.update(
          resource.key,
          (v) => v + demand.quantity / resource.value,
          ifAbsent: () => demand.quantity / resource.value,
        );
      }
    }
    final initial = _paths(_plan(0, {}), nodesOnly: true);
    for (final node in data.workerNodes.where((n) => n.isProductionNode)) {
      final base = economics.productionNodesById[node.id];
      if (base == null ||
          base.baseWorkload <= 0 ||
          !base.baseWorkload.isFinite ||
          !initial.containsKey(node.id)) {
        continue;
      }
      // Missing/partial economics never become a fabricated one-node estimate.
      final values = <String, double>{};
      for (final demand in this.demands) {
        var quantity = 0.0;
        final seen = <int>{};
        for (final output in node.outputs) {
          final itemId = output.gameItemId;
          if (itemId == null || !seen.add(itemId)) continue;
          final units = demand.resourceUnits[output.resourceId];
          final yield = base.standardYields[itemId] ?? 0;
          if (units == null || !yield.isFinite || yield <= 0) continue;
          (_sources[node.id] ??= {}).add(output.resourceId);
          quantity +=
              yield * (demand.quantity / physicalDemand[output.resourceId]!);
        }
        final rate = quantity / base.baseWorkload;
        if (rate.isFinite && rate > 0) values[demand.id] = rate;
      }
      if (values.isNotEmpty) rates[node.id] = Map.unmodifiable(values);
    }
  }
  final BdoResourceMapDataset data;
  final BdoWorkerEconomicsDataset economics;
  final List<BdoWorkerRecipeDemand> demands;
  final Set<String> roots;
  final Map<String, int> costs;
  final Map<String, Map<String, double>> rates = {};
  final Map<String, Set<String>> _sources = {};
  final Map<String, Set<String>> _eligibleRoots = {};
  final LodgingDataset? lodging;
  final BdoNodeNetworkPreferences? workerSettings;
  late final _graph = BdoWorkerPathIndex(data);
  final _townCache = <(String, int), LodgingPlan>{};

  // One worker per production site. Shared drops and transit nodes do not
  // consume any additional beds. Solve each town/count only once per job.
  LodgingPlan _beds(String id, int count) =>
      _townCache.putIfAbsent((id, count), () {
        final town = lodging!.townsByNodeId[id]!;
        final owned = <String>{};
        var active = 0;
        for (final house in town.houses) {
          if (workerSettings?.currentOwnedHouseIds.contains(house.id) != true) {
            continue;
          }
          if (workerSettings?.currentHouseUsageTypeIds[house.id] == 1) {
            active += house.lodgingSpaces;
          }
          String? parent = house.id;
          while (parent != null && owned.add(parent)) {
            parent = town.housesById[parent]?.prerequisiteHouseId;
          }
        }
        final saved = workerSettings?.townWorkerCapacitiesByNodeId[id]
            ?.resolveForKnownTownLodging(
              baseWorkerSlotCount: town.baseWorkerSlots,
              activeOwnedLodgingSlotCount: active,
            );
        return LodgingOptimizer.solve(
          town: town,
          requiredCapacity: count,
          existingCapacity: saved == null
              ? town.baseWorkerSlots + active
              : saved.availableWorkerCount + saved.freeLodgingSlotCount,
          currentOwnedHouseIds: owned,
        );
      });

  int? _nextBed(BdoRecipeWorkerPlan plan, String id) {
    if (lodging == null) return 0;
    final current = plan.lodgingByTown[id];
    final next = _beds(id, (current?.requiredCapacity ?? 0) + 1);
    return next.isFeasible
        ? next.incrementalContributionPoints -
              (current?.incrementalContributionPoints ?? 0)
        : null;
  }

  Map<String, BdoProductionNodePath> _paths(
    BdoRecipeWorkerPlan plan, {
    bool nodesOnly = false,
  }) => _graph.cheapest(
    current: plan.nodeIds,
    bedCosts: {
      for (final id in roots)
        if (nodesOnly) id: 0 else id: ?_nextBed(plan, id),
    },
    eligibleTowns: _eligibleRoots,
  );

  int _cost(BdoRecipeWorkerPlan plan, BdoProductionNodePath path) =>
      path.incrementalContributionPoints + _nextBed(plan, path.rootNodeId)!;

  BdoRecipeWorkerPlan _plan(
    int budget,
    Map<String, BdoProductionNodePath> paths, {
    bool legacyRoutes = false,
  }) {
    final counts = <String, int>{};
    if (lodging != null) {
      for (final path in paths.values) {
        counts.update(path.rootNodeId, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return BdoRecipeWorkerPlan(
      budget: budget,
      demands: demands,
      paths: paths,
      rates: rates,
      costs: costs,
      legacyRoutes: legacyRoutes,
      lodgingByTown: Map.unmodifiable({
        for (final e in counts.entries) e.key: _beds(e.key, e.value),
      }),
    );
  }

  Iterable<String> _sitesFor(
    Iterable<String> sites,
    String id,
    String? resourceId,
  ) => sites.where(
    (node) =>
        (rates[node]?[id] ?? 0) > 0 &&
        (resourceId == null || (_sources[node]?.contains(resourceId) ?? false)),
  );

  Iterable<String> sourceNodeIds(String id, {String? resourceId}) =>
      _sitesFor(rates.keys, id, resourceId);

  int available(String id, {String? resourceId}) =>
      sourceNodeIds(id, resourceId: resourceId).length;
  int selected(BdoRecipeWorkerPlan plan, String id, {String? resourceId}) =>
      _sitesFor(plan.paths.keys, id, resourceId).length;

  /// A click buys one more production site. Rank by the CP still needed
  /// from this plan; equally cheap sites compete on recipe-adjusted output.
  /// Every group and material sees the same paths and remaining budget.
  Map<(String, String?), BdoRecipeWorkerPlan> cheapestAdditions(
    BdoRecipeWorkerPlan plan,
  ) {
    final best = <(String, String?), BdoProductionNodePath>{};
    if (plan.missingBeds > 0 || plan.remaining < 0) return {};
    final paths = _paths(plan);
    final remaining = plan.remaining;
    for (final node in rates.keys.toList()..sort()) {
      if (plan.paths.containsKey(node)) continue;
      final path = paths[node];
      if (path == null || _cost(plan, path) > remaining) {
        continue;
      }
      for (final demand in demands) {
        final output = rates[node]?[demand.id];
        if (output == null) continue;
        final scopes = <String?>[
          null,
          for (final r in _sources[node]!)
            if (demand.resourceUnits.containsKey(r)) r,
        ];
        for (final resource in scopes) {
          final key = (demand.id, resource);
          final old = best[key];
          if (old == null ||
              _cost(plan, path) < _cost(plan, old) ||
              (_cost(plan, path) == _cost(plan, old) &&
                  output > rates[old.targetNodeId]![demand.id]!)) {
            best[key] = path;
          }
        }
      }
    }
    // A site may win several rows. They share the same next plan.
    final byNode = <String, BdoRecipeWorkerPlan>{};
    return {
      for (final e in best.entries)
        e.key: byNode.putIfAbsent(
          e.value.targetNodeId,
          () => _plan(plan.budget, {
            ...plan.paths,
            e.value.targetNodeId: e.value,
          }),
        ),
    };
  }

  BdoRecipeWorkerPlan allocate(
    int budget, {
    Set<String> seedNodeIds = const {},
    Set<String>? automaticDemandIds,
  }) {
    if (budget < 0) throw ArgumentError.value(budget, 'budget');
    var plan = restore(budget, seedNodeIds);
    // Every iteration adds exactly one distinct production site. Shared route
    // vertices cost zero incrementally, but remain charged once in total CP.
    while (true) {
      final next = add(plan, automaticDemandIds: automaticDemandIds);
      if (next == null) return plan;
      plan = next;
    }
  }

  /// Reconnect only the saved proposal's sites. Never invest the current-game
  /// network or silently replenish a deliberately removed material on restart.
  BdoRecipeWorkerPlan restore(
    int budget,
    Set<String> nodeIds, {
    bool preserveSaved = false,
    bool legacyRoutes = false,
  }) {
    // Expose old shortfalls until the user chooses Auto. Never discard an
    // existing job merely because the newly included lodging exceeds budget.
    final replay = preserveSaved && lodging != null;
    final original = replay && legacyRoutes;
    var plan = _plan(budget, {}, legacyRoutes: original);
    for (final id in nodeIds) {
      if (!rates.containsKey(id)) continue;
      var path = _paths(plan, nodesOnly: original)[id];
      if (path == null && replay && !original) {
        path = _paths(plan, nodesOnly: true)[id];
      }
      if (path != null && (replay || _cost(plan, path) <= plan.remaining)) {
        plan = _plan(budget, {...plan.paths, id: path}, legacyRoutes: original);
      }
    }
    return plan;
  }

  BdoRecipeWorkerPlan? add(
    BdoRecipeWorkerPlan plan, {
    String? demandId,
    String? resourceId,
    Set<String>? automaticDemandIds,
  }) {
    if (demandId != null && automaticDemandIds == null) {
      return cheapestAdditions(plan)[(demandId, resourceId)];
    }
    if (plan.missingBeds > 0 || plan.remaining < 0) return null;
    final paths = _paths(plan);
    final remaining = plan.remaining;
    final coverageById = {for (final d in demands) d.id: plan.coverage(d)};
    BdoProductionNodePath? best;
    var bestScore = -1.0;
    var bestBottleneck = double.infinity;
    for (final id in rates.keys.toList()..sort()) {
      if (plan.paths.containsKey(id) ||
          (resourceId != null &&
              !(_sources[id]?.contains(resourceId) ?? false)) ||
          (automaticDemandIds != null &&
              !automaticDemandIds.any((d) => (rates[id]?[d] ?? 0) > 0)) ||
          (demandId != null && (rates[id]?[demandId] ?? 0) <= 0)) {
        continue;
      }
      final path = paths[id];
      if (path == null || _cost(plan, path) > remaining) {
        continue;
      }
      var gain = 0.0;
      var bottleneck = double.infinity;
      for (final d in demands) {
        if (automaticDemandIds != null && !automaticDemandIds.contains(d.id)) {
          continue;
        }
        final delta = (rates[id]?[d.id] ?? 0) / d.quantity;
        if (delta > 0) {
          final coverage = coverageById[d.id]!;
          if (coverage < bottleneck - 1e-12) {
            bottleneck = coverage;
            gain = delta;
          } else if ((coverage - bottleneck).abs() < 1e-12) {
            gain += delta;
          }
        }
      }
      final score = gain / math.max(1, _cost(plan, path));
      if (bottleneck < bestBottleneck - 1e-12 ||
          ((bottleneck - bestBottleneck).abs() < 1e-12 &&
              (score > bestScore + 1e-12 ||
                  ((score - bestScore).abs() < 1e-12 &&
                      best != null &&
                      _cost(plan, path) < _cost(plan, best))))) {
        best = path;
        bestScore = score;
        bestBottleneck = bottleneck;
      }
    }
    if (best == null) return null;
    final next = _plan(plan.budget, {...plan.paths, best.targetNodeId: best});
    assert(next.remaining >= 0);
    return next;
  }

  BdoRecipeWorkerPlan? remove(
    BdoRecipeWorkerPlan plan,
    String demandId, {
    String? resourceId,
  }) {
    BdoRecipeWorkerPlan? best;
    List<double>? bestCoverage;
    for (final id in _sitesFor(plan.nodesFor(demandId), demandId, resourceId)) {
      final next = _plan(
        plan.budget,
        {...plan.paths}..remove(id),
        legacyRoutes: plan.legacyRoutes,
      );
      final coverage =
          demands.where((d) => available(d.id) > 0).map(next.coverage).toList()
            ..sort();
      final comparison = bestCoverage == null
          ? 1
          : _compare(coverage, bestCoverage);
      if (comparison > 0 || (comparison == 0 && next.spent < best!.spent)) {
        best = next;
        bestCoverage = coverage;
      }
    }
    return best;
  }

  static int _compare(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-12) return a[i].compareTo(b[i]);
    }
    return 0;
  }
}
