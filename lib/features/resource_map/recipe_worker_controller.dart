import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/foundation.dart';

import 'recipe_worker_catalog.dart';

enum RecipeWorkerPage { recipe, items, nodes }

// Expand nested recipes once, off the UI thread. The host can also supply
// mapped spots that are absent from the worker catalogue.
Map<String, List<RecipeWorkerLeaf>> _checklistCandidates(
  (RecipeWorkerCatalog, BdoResourceMapDataset) input,
) {
  final (catalog, map) = input;
  final resources = RecipeWorkerResources(map);
  return {
    for (final target in catalog.targets)
      target: [
        for (final route in catalog.workerRoutes(target, resources))
          for (final leaf in route)
            if (!leaf.vendor && !resources.hasSource(leaf)) leaf,
      ],
  };
}

class RecipeWorkerController extends ChangeNotifier {
  RecipeWorkerController({
    required this.catalogBuilder,
    required this.loadMap,
    required this.loadEconomics,
    required BdoRecipeWorkerPreferences initial,
    required this.onSave,
  }) : _targets = [...initial.targets],
       budget = initial.budget,
       checkedItems = {...initial.checkedItems},
       extraResourceIds = {...initial.extraResourceIds},
       manualNodeIds = {...initial.manualNodeIds},
       investedNodeIds = {...initial.investedNodeIds},
       _saved = initial;
  final RecipeWorkerCatalog Function() catalogBuilder;
  final Future<BdoResourceMapDataset> Function() loadMap;
  final Future<BdoWorkerEconomicsDataset> Function() loadEconomics;
  final ValueChanged<BdoRecipeWorkerPreferences> onSave;
  RecipeWorkerCatalog? catalog;
  BdoResourceMapDataset? data;
  BdoWorkerEconomicsDataset? economics;
  final List<String> _targets;
  List<String> get targets => List.unmodifiable(_targets);
  String get target => _targets.firstOrNull ?? '';
  int budget;
  Set<String> checkedItems;
  final Set<String> extraResourceIds, manualNodeIds, investedNodeIds;
  RecipeWorkerPage page = RecipeWorkerPage.recipe;
  String itemQuery = '';
  final scrollOffsets = <String, double>{};
  String get pageTitle => switch (page) {
    RecipeWorkerPage.recipe => 'Plan',
    RecipeWorkerPage.items => 'Add items',
    RecipeWorkerPage.nodes => 'Invest nodes',
  };
  void showPage(RecipeWorkerPage value) {
    _focusedSource = null;
    page = value;
    notifyListeners();
  }

  bool back() {
    if (page == RecipeWorkerPage.recipe) return false;
    showPage(RecipeWorkerPage.recipe);
    return true;
  }

  final BdoRecipeWorkerPreferences _saved;
  List<RecipeWorkerLeaf> leaves = const [];
  Map<String, List<RecipeWorkerLeaf>> leavesByTarget = const {};
  Map<String, Set<String>> _ownersByDemand = const {};
  List<RecipeWorkerGroup> get groups {
    // The selection can change while the worker is still calculating. Group
    // the displayed demands with the recipes from that same completed plan.
    final plannedRecipes = leavesByTarget.keys;
    final exclusive = {
      for (final name in plannedRecipes) name: <BdoWorkerRecipeDemand>[],
    };
    final shared = <BdoWorkerRecipeDemand>[], added = <BdoWorkerRecipeDemand>[];
    final sharedOwners = <String>{};
    for (final demand in demands) {
      final owners = _ownersByDemand[demand.id] ?? const <String>{};
      if (owners.length > 1) {
        shared.add(demand);
        sharedOwners.addAll(owners);
      } else if (owners.isNotEmpty) {
        exclusive[owners.single]!.add(demand);
      } else {
        added.add(demand);
      }
    }
    return [
      for (final entry in exclusive.entries)
        if (entry.value.isNotEmpty)
          RecipeWorkerGroup('recipe:${entry.key}', entry.key, [
            entry.key,
          ], entry.value),
      if (shared.isNotEmpty)
        RecipeWorkerGroup(
          'shared',
          'Shared',
          plannedRecipes.where(sharedOwners.contains).toList(),
          shared,
        ),
      if (added.isNotEmpty)
        RecipeWorkerGroup('added', 'Added items', const [], added),
    ];
  }

  List<BdoWorkerRecipeDemand> _recipeDemands = const [];
  _WorkerView? _view;
  bool busy = false;
  String? error;
  int _revision = 0;
  bool _disposed = false;
  Future<void>? _loading;
  BdoRecipeWorkerPlan? get plan => _view?.plan;
  List<BdoWorkerRecipeDemand> get demands =>
      _view?.allocator.demands ?? const [];
  int available(String id, {String? resourceId}) =>
      _view?.allocator.available(id, resourceId: resourceId) ?? 0;
  int selected(String id, {String? resourceId}) {
    final view = _view;
    return view == null
        ? 0
        : view.allocator.selected(view.plan, id, resourceId: resourceId);
  }

  final _sourcePreviews = <(String, String?), _SourcePreview>{};
  (String, String?)? _focusedSource;
  String? get previewNodeId =>
      _view == null ? null : _sourcePreviews[_focusedSource]?.node.id;

  ({
    BdoWorkerNode node,
    int number,
    int total,
    List<BdoWorkerNode> sites,
    bool expanded,
    bool focused,
  })?
  sourcePreview(String demand, String? resource) {
    final key = (demand, resource);
    final p = _sourcePreviews[key];
    if (p == null) return null;
    return (
      node: p.node,
      number: p.index + 1,
      total: p.nodes.length,
      sites: p.nodes,
      expanded: p.expanded,
      focused: _focusedSource == key,
    );
  }

  void toggleSourceList(String demand, String? resource) {
    final preview = _sourcePreviews[(demand, resource)];
    if (preview == null || preview.nodes.length < 2) return;
    preview.expanded = !preview.expanded;
    notifyListeners();
  }

  void closeSourcePreview(String demand, String? resource) {
    final key = (demand, resource);
    if (_sourcePreviews.remove(key) == null) return;
    if (_focusedSource == key) _focusedSource = null;
    notifyListeners();
  }

  String? visitSource(
    String demand,
    String? resource, {
    BdoWorldPoint? mapCenter,
    String? nodeId,
  }) {
    final view = _view;
    if (busy || view == null) return null;
    final key = (demand, resource);
    var preview = _sourcePreviews[key];
    if (preview == null) {
      if (nodeId != null) return null;
      final nodes = _orderedSources(view, demand, resource, mapCenter);
      if (nodes.isEmpty) return null;
      preview = _SourcePreview(nodes);
      _sourcePreviews[key] = preview;
    } else {
      final index = nodeId == null
          ? (preview.index + 1) % preview.nodes.length
          : preview.nodes.indexWhere((node) => node.id == nodeId);
      if (index < 0) return null;
      preview.index = index;
    }
    _focusedSource = key;
    notifyListeners();
    return preview.node.id;
  }

  List<BdoWorkerNode> _orderedSources(
    _WorkerView view,
    String demand,
    String? resource,
    BdoWorldPoint? mapCenter,
  ) {
    final remaining =
        [
          for (final id in view.allocator.sourceNodeIds(
            demand,
            resourceId: resource,
          ))
            view.allocator.data.workerNodesById[id]!,
        ]..sort((a, b) {
          final aPlanned = view.plan.paths.containsKey(a.id);
          final bPlanned = view.plan.paths.containsKey(b.id);
          if (aPlanned != bPlanned) return aPlanned ? -1 : 1;
          final name = a.name.compareTo(b.name);
          return name != 0 ? name : a.id.compareTo(b.id);
        });
    if (remaining.isEmpty) return const [];
    // Build the cycle once so focusing or panning never reorders it halfway.
    // The initial sort breaks distance ties and supplies a start without a map.
    final nodes = <BdoWorkerNode>[];
    var from = mapCenter ?? remaining.first.location;
    while (remaining.isNotEmpty) {
      var nearest = 0;
      var bestDistance = double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final point = remaining[i].location;
        final dx = point.x - from.x, dz = point.z - from.z;
        final distance = dx * dx + dz * dz;
        if (distance < bestDistance) {
          nearest = i;
          bestDistance = distance;
        }
      }
      final next = remaining.removeAt(nearest);
      nodes.add(next);
      from = next.location;
    }
    return List.unmodifiable(nodes);
  }

  void _refreshSourcePreviews(_WorkerView view) {
    _sourcePreviews.removeWhere((key, preview) {
      final (demand, resource) = key;
      final ids = view.allocator
          .sourceNodeIds(demand, resourceId: resource)
          .toSet();
      if (ids.isEmpty) return true;
      if (ids.length != preview.nodes.length ||
          !preview.nodes.every((node) => ids.contains(node.id))) {
        final previous = preview.node;
        preview.nodes = _orderedSources(
          view,
          demand,
          resource,
          previous.location,
        );
        final index = preview.nodes.indexWhere(
          (node) => node.id == previous.id,
        );
        preview.index = index < 0 ? 0 : index;
        if (index < 0 && _focusedSource == key) _focusedSource = null;
      }
      return false;
    });
    if (!_sourcePreviews.containsKey(_focusedSource)) _focusedSource = null;
  }

  List<({BdoResourceDefinition resource, String label})> materialChoices(
    BdoWorkerRecipeDemand demand,
  ) {
    final allocator = _view?.allocator;
    if (allocator == null || demand.resourceUnits.length < 2) return [];
    final groups = <(String, String), List<BdoResourceDefinition>>{};
    for (final id in demand.resourceUnits.keys) {
      final resource = allocator.data.resourcesById[id]!;
      final sites = allocator.sourceNodeIds(demand.id, resourceId: id).toList()
        ..sort();
      if (sites.isEmpty) continue;
      final grade = catalog!.materialGrade(resource.name);
      // A shared site count alone does not mean the controls buy the same sites.
      final key = (grade?.base ?? resource.id, sites.join('|'));
      (groups[key] ??= []).add(resource);
    }
    return [for (final group in groups.values) _materialChoice(group)]
      ..sort((a, b) => a.label.compareTo(b.label));
  }

  ({BdoResourceDefinition resource, String label}) _materialChoice(
    List<BdoResourceDefinition> group,
  ) {
    final first = group.first;
    if (group.length == 1) return (resource: first, label: first.name);
    final regular = group
        .where((r) => catalog!.materialGrade(r.name)?.grade == 'normal')
        .firstOrNull;
    if (regular != null) return (resource: regular, label: regular.name);
    final grades = {
      for (final r in group) catalog!.materialGrade(r.name)!.grade,
    };
    return (
      resource: first,
      label:
          '${catalog!.materialGrade(first.name)!.base} (${_gradeNames(grades)})',
    );
  }

  static String _gradeNames(Set<String> grades) => [
    if (grades.contains('normal')) 'Regular',
    if (grades.contains('high')) 'High-quality',
    if (grades.contains('special')) 'Special',
  ].join(' · ');

  bool canAdd(String id, {String? resourceId}) =>
      !busy && _view?.additions[(id, resourceId)] != null;
  bool canRemove(String id, {String? resourceId}) =>
      !busy && _view?.removals[(id, resourceId)] != null;
  List<BdoResourceDefinition> get addableItems =>
      (data?.resources
                .where((r) => data!.workerNodesForResource(r.id).isNotEmpty)
                .toList() ??
            [])
        ..sort((a, b) => a.name.compareTo(b.name));
  List<BdoWorkerNode> get investmentNodes {
    final paths = plan?.paths.values.toList() ?? <BdoProductionNodePath>[];
    paths.sort((a, b) {
      final root = (data?.workerNodesById[a.rootNodeId]?.name ?? a.rootNodeId)
          .compareTo(data?.workerNodesById[b.rootNodeId]?.name ?? b.rootNodeId);
      return root != 0 ? root : a.targetNodeId.compareTo(b.targetNodeId);
    });
    final roots = paths.map((p) => p.rootNodeId).toSet();
    // Follow each town's paths outward, keeping shared connections once.
    final ids = <String>{for (final path in paths) ...path.orderedNodeIds};
    return ids
        .where((id) => !roots.contains(id))
        .map((id) => data!.workerNodesById[id])
        .whereType<BdoWorkerNode>()
        .toList();
  }

  void toggleInvested(String id) {
    if (!investmentNodes.any((n) => n.id == id)) return;
    if (!investedNodeIds.remove(id)) investedNodeIds.add(id);
    _save();
    notifyListeners();
  }

  List<BdoGatheringPoint> pointsFor(String name) {
    final leaf = leaves.where((l) => l.name == name).firstOrNull;
    if (leaf == null || data == null) return const [];
    final resource = RecipeWorkerCatalog.resourceFor(leaf, data!);
    return resource == null
        ? const []
        : data!
              .gatheringPointsForResource(resource.id)
              .where((p) => p.location.x.isFinite && p.location.z.isFinite)
              .toList();
  }

  String pointSourceNote(String name) {
    final points = pointsFor(name);
    final ids = points.map((p) => p.provenanceId).toSet();
    final sources =
        data?.manifest.provenance
            .where((p) => ids.contains(p.id))
            .map((p) => '${p.title}\n${p.attribution}\n${p.url}')
            .join('\n\n') ??
        '';
    final historical = points.any(
      (p) => p.verification == BdoGatheringVerification.stale,
    );
    return '${historical ? 'Historical locations; not a current spawn guarantee.' : 'Recorded locations; not a rotation guide.'}\n\n$sources';
  }

  Future<Map<String, List<RecipeWorkerLeaf>>>? _checklist;
  Future<Map<String, List<RecipeWorkerLeaf>>> get checklistCandidates =>
      _checklist ??= compute(_checklistCandidates, (catalog!, data!));

  Future<void> load() => _loading ??= _load();
  Future<void> _load() async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      catalog = catalogBuilder();
      final loaded = await Future.wait<Object>([loadMap(), loadEconomics()]);
      if (_disposed) return;
      data = loaded[0] as BdoResourceMapDataset;
      economics = loaded[1] as BdoWorkerEconomicsDataset;
      _targets.retainWhere(catalog!.targets.contains);
      if (target.isNotEmpty || extraResourceIds.isNotEmpty) {
        await _calculate(
          restore: _saved.hasSelection && _saved.recipeChoices.isEmpty
              ? _saved.nodeIds
              : null,
          save: _saved.recipeChoices.isNotEmpty,
        );
      }
    } catch (_) {
      error = 'Recipe data could not be loaded. Try again.';
      _loading = null;
    } finally {
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> select(String name) async {
    // Single-target callers keep their existing replacement contract.
    if (_targets.length == 1 && name == target) return;
    if (name.isNotEmpty && !(catalog?.targets.contains(name) ?? false)) return;
    _targets
      ..clear()
      ..addAll([if (name.isNotEmpty) name]);
    _view = null;
    await _calculate();
  }

  Future<void> addRecipe(String name) async {
    if (busy ||
        _targets.contains(name) ||
        !(catalog?.targets.contains(name) ?? false)) {
      return;
    }
    _targets.add(name);
    await _calculate();
  }

  Future<void> replaceRecipe(String oldName, String name) async {
    final index = _targets.indexOf(oldName);
    if (busy ||
        index < 0 ||
        name == oldName ||
        _targets.contains(name) ||
        !(catalog?.targets.contains(name) ?? false)) {
      return;
    }
    _targets[index] = name;
    await _calculate();
  }

  Future<void> removeRecipe(String name) async {
    if (busy || !_targets.remove(name)) return;
    await _calculate();
  }

  Future<void> setBudget(int value) async {
    if (value < 0 || value == budget) return;
    budget = value;
    await _calculate();
  }

  Future<void> reset() => data == null ? load() : _calculate();
  Future<void> _calculate({Set<String>? restore, bool save = true}) async {
    final generation = ++_revision;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final source = catalog = catalogBuilder();
      if (data == null ||
          economics == null ||
          (target.isEmpty && extraResourceIds.isEmpty)) {
        _view = null;
        _sourcePreviews.clear();
        _focusedSource = null;
        leaves = const [];
        _recipeDemands = const [];
        leavesByTarget = const {};
        _ownersByDemand = const {};
        checkedItems.clear();
        if (save && target.isEmpty) _save();
        return;
      }
      final result = await compute(_automaticPlan, (
        source,
        targets,
        _WorkerJob(
          data!,
          economics!,
          const [],
          budget,
          restore,
          {...extraResourceIds},
          {...manualNodeIds},
        ),
      ));
      if (_disposed || generation != _revision) return;
      final view = result.view;
      leavesByTarget = result.byTarget;
      leaves = RecipeWorkerCatalog.combine(leavesByTarget.values);
      checkedItems.retainAll(leaves.map((l) => l.name));
      _ownersByDemand = result.owners;
      _recipeDemands = result.demands;
      _view = view;
      _refreshSourcePreviews(view);
      manualNodeIds.retainAll(view.plan.paths.keys);
      if (restore != null &&
          !view.plan.paths.keys.toSet().containsAll(restore)) {
        error =
            'Some saved nodes are unavailable or no longer fit. Review the selection.';
      }
      if (save) _save();
    } catch (_) {
      if (!_disposed && generation == _revision) {
        _view = null;
        error = 'This recipe could not be planned. Check its recipe data.';
      }
    } finally {
      if (!_disposed && generation == _revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> adjust(
    String id, {
    required bool add,
    String? resourceId,
  }) async {
    final view = _view;
    if (busy || view == null) return;
    final key = (id, resourceId);
    final next = add ? view.additions[key] : view.removals[key];
    if (next == null) return;
    final revision = ++_revision;
    busy = true;
    notifyListeners();
    try {
      final updated = await compute(_prepareView, (view.allocator, next));
      if (_disposed || revision != _revision) return;
      _view = updated;
      manualNodeIds.retainAll(next.paths.keys);
      if (add && extraResourceIds.any((r) => 'extra:$r' == id)) {
        manualNodeIds.addAll(
          next.paths.keys.toSet().difference(view.plan.paths.keys.toSet()),
        );
      }
      _save();
    } catch (_) {
      if (!_disposed) {
        error = 'The node change could not be calculated. Try again.';
      }
    } finally {
      if (!_disposed && revision == _revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void toggle(String name) {
    if (!checkedItems.remove(name)) checkedItems.add(name);
    _save();
    notifyListeners();
  }

  /// Add one extra site's complete route without reallocating the current plan.
  /// Failure is non-mutating; it never silently frees CP or spends past budget.
  Future<bool> addItem(String resourceId) async {
    if (busy || _view == null || data == null || economics == null) {
      return false;
    }
    final resource = data!.resources
        .where((r) => r.id == resourceId)
        .firstOrNull;
    if (resource == null) return false;
    final existing = demands
        .where((d) => d.resourceUnits.containsKey(resourceId))
        .firstOrNull;
    if (existing != null && existing.resourceUnits.length == 1) {
      if (!canAdd(existing.id)) return false;
      await adjust(existing.id, add: true);
      return true;
    }
    final revision = ++_revision;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final oldIds = plan!.paths.keys.toSet();
      final job = _WorkerJob(
        data!,
        economics!,
        _recipeDemands,
        budget,
        oldIds,
        {...extraResourceIds, resourceId},
        manualNodeIds,
      );
      final next = await compute(_addExtra, (
        job,
        existing?.id ?? 'extra:$resourceId',
        resourceId,
      ));
      if (_disposed || revision != _revision || next == null) return false;
      extraResourceIds.add(resourceId);
      manualNodeIds.addAll(next.plan.paths.keys.toSet().difference(oldIds));
      _view = next;
      _refreshSourcePreviews(next);
      _save();
      return true;
    } catch (_) {
      if (!_disposed) error = 'This item could not be added. Try again.';
      return false;
    } finally {
      if (!_disposed && revision == _revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void _save() => onSave(
    BdoRecipeWorkerPreferences(
      targets: targets,
      budget: budget,
      hasSelection: plan != null,
      nodeIds: plan?.paths.keys.toSet() ?? {},
      checkedItems: checkedItems,
      extraResourceIds: extraResourceIds,
      manualNodeIds: manualNodeIds,
      investedNodeIds: investedNodeIds,
    ),
  );
  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}

class RecipeWorkerGroup {
  const RecipeWorkerGroup(this.id, this.title, this.recipes, this.demands);
  final String id, title;
  final List<String> recipes;
  final List<BdoWorkerRecipeDemand> demands;
}

class _WorkerJob {
  const _WorkerJob(
    this.data,
    this.economics,
    this.demands,
    this.budget,
    this.restore,
    this.extraResourceIds,
    this.manualNodeIds,
  );
  final BdoResourceMapDataset data;
  final BdoWorkerEconomicsDataset economics;
  final List<BdoWorkerRecipeDemand> demands;
  final int budget;
  final Set<String>? restore;
  final Set<String> extraResourceIds, manualNodeIds;
}

typedef _AutomaticPlan = ({
  _WorkerView view,
  Map<String, List<RecipeWorkerLeaf>> byTarget,
  Map<String, Set<String>> owners,
  List<BdoWorkerRecipeDemand> demands,
});

_AutomaticPlan _automaticPlan(
  (RecipeWorkerCatalog, List<String>, _WorkerJob) input,
) {
  final (catalog, targets, job) = input;
  final resources = RecipeWorkerResources(job.data);
  final routes = [
    for (final target in targets) catalog.workerRoutes(target, resources),
  ];
  final selected = List<int>.filled(routes.length, 0);

  List<BdoWorkerRecipeDemand> recipeDemands(List<int> picks) =>
      resources.demands(
        RecipeWorkerCatalog.combine([
          for (var i = 0; i < picks.length; i++) routes[i][picks[i]],
        ]),
      );
  (BdoRecipeWorkerAllocator, BdoRecipeWorkerPlan) allocate(
    List<BdoWorkerRecipeDemand> demands,
  ) => _allocate(
    _WorkerJob(
      job.data,
      job.economics,
      demands,
      job.budget,
      job.restore,
      job.extraResourceIds,
      job.manualNodeIds,
    ),
  );
  var demands = recipeDemands(selected);
  var best = allocate(demands);
  // Compare complete proposals within the same CP budget. Each trial shares
  // both production and path costs with the other selected recipes.
  final tried = <String>{};
  List<double> score(
    List<int> picks,
    List<BdoWorkerRecipeDemand> needs,
    BdoRecipeWorkerPlan plan,
  ) {
    final coverage = needs.map(plan.coverage);
    final supplied = coverage.where((v) => v > 0).toList()..sort();
    final manual = {
      for (var i = 0; i < picks.length; i++)
        for (final l in routes[i][picks[i]])
          if (!l.vendor && !resources.hasSource(l)) l.key,
    };
    final slots = coverage.length + manual.length;
    return [
      if (job.restore != null) plan.paths.length.toDouble(),
      slots == 0 ? 0 : supplied.length / slots,
      supplied.firstOrNull ?? 0,
      -plan.spent.toDouble(),
    ];
  }

  int compareScores(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-12) return a[i].compareTo(b[i]);
    }
    return 0;
  }

  var bestScore = score(selected, demands, best.$2);
  tried.add(selected.join(','));
  bool tryPlan(List<int> picks) {
    if (!tried.add(picks.join(','))) return false;
    final needs = recipeDemands(picks);
    final candidate = allocate(needs);
    final value = score(picks, needs, candidate.$2);
    if (compareScores(value, bestScore) <= 0) return false;
    selected.setAll(0, picks);
    bestScore = value;
    best = candidate;
    demands = needs;
    return true;
  }

  final variable = [
    for (var i = 0; i < routes.length; i++)
      if (routes[i].length > 1) i,
  ];
  // Small sets can be compared jointly, including pairs that only improve
  // together. For large portfolios revisit each recipe as shared routes change.
  const jointLimit = 32;
  var count = 1;
  for (final i in variable) {
    count *= routes[i].length;
    if (count > jointLimit) break;
  }
  if (count <= jointLimit) {
    final picks = [...selected];
    void compareAll(int index) {
      if (index == variable.length) {
        tryPlan(picks);
        return;
      }
      final i = variable[index];
      for (var j = 0; j < routes[i].length; j++) {
        picks[i] = j;
        compareAll(index + 1);
      }
    }

    compareAll(0);
  } else {
    bool changed;
    do {
      changed = false;
      for (final i in variable) {
        for (var j = 0; j < routes[i].length; j++) {
          if (tryPlan([...selected]..[i] = j)) {
            changed = true;
          }
        }
      }
    } while (changed);
  }
  final byTarget = {
    for (var i = 0; i < targets.length; i++) targets[i]: routes[i][selected[i]],
  };
  final owners = <String, Set<String>>{};
  for (final entry in byTarget.entries) {
    for (final d in resources.demands(entry.value)) {
      (owners[d.id] ??= {}).add(entry.key);
    }
  }
  return (
    view: _prepareView(best),
    byTarget: byTarget,
    owners: owners,
    demands: demands,
  );
}

class _SourcePreview {
  _SourcePreview(this.nodes);
  List<BdoWorkerNode> nodes;
  int index = 0;
  bool expanded = false;
  BdoWorkerNode get node => nodes[index];
}

class _WorkerView {
  const _WorkerView(this.allocator, this.plan, this.additions, this.removals);
  final BdoRecipeWorkerAllocator allocator;
  final BdoRecipeWorkerPlan plan;
  final Map<(String, String?), BdoRecipeWorkerPlan?> additions, removals;
}

(BdoRecipeWorkerAllocator, BdoRecipeWorkerPlan) _allocate(_WorkerJob job) {
  final demands = [...job.demands];
  for (final r in job.data.resources.where(
    (r) => job.extraResourceIds.contains(r.id),
  )) {
    if (!demands.any((d) => d.resourceUnits.containsKey(r.id))) {
      demands.add(
        BdoWorkerRecipeDemand(
          id: 'extra:${r.id}',
          name: r.name,
          quantity: 1,
          resourceUnits: {r.id: 1},
        ),
      );
    }
  }
  final allocator = BdoRecipeWorkerAllocator(
    data: job.data,
    economics: job.economics,
    demands: demands,
  );
  final plan = job.restore == null
      ? allocator.allocate(
          job.budget,
          seedNodeIds: job.manualNodeIds,
          automaticDemandIds: job.demands.map((d) => d.id).toSet(),
        )
      : allocator.restore(job.budget, job.restore!);
  return (allocator, plan);
}

_WorkerView? _addExtra((_WorkerJob, String, String) input) {
  final (allocator, plan) = _allocate(input.$1);
  final next = allocator.add(plan, demandId: input.$2, resourceId: input.$3);
  return next == null ? null : _prepareView((allocator, next));
}

_WorkerView _prepareView(
  (BdoRecipeWorkerAllocator, BdoRecipeWorkerPlan) input,
) {
  final (allocator, plan) = input;
  return _WorkerView(allocator, plan, allocator.cheapestAdditions(plan), {
    for (final d in allocator.demands)
      for (final resource in <String?>[
        null,
        if (d.resourceUnits.length > 1) ...d.resourceUnits.keys,
      ])
        (d.id, resource): allocator.remove(plan, d.id, resourceId: resource),
  });
}
