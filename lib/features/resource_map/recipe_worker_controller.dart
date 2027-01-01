import 'dart:async';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/foundation.dart';

import 'recipe_worker_adjustment.dart';
import 'recipe_worker_catalog.dart';
import 'recipe_worker_walk.dart';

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
    this.loadLodging,
    this.workerSettings,
    this.onBudgetChanged,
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
  final Future<LodgingDataset> Function()? loadLodging;
  final BdoNodeNetworkPreferences Function()? workerSettings;
  final ValueChanged<int>? onBudgetChanged;
  LodgingDataset? lodging;
  BdoNodeNetworkPreferences? _lastSettings;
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
    _walkIndex = null;
    _undoWalkId = null;
    _mapNetwork = null;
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
  _WorkerView? _currentView;
  _WorkerView? get _view => _currentView;
  set _view(_WorkerView? value) {
    final previous = walkNode?.id;
    final oldFocus = _focus;
    _currentView = value;
    _updateVisiblePaths();
    if (previous != null && oldFocus == _focus) {
      final index = investmentNodes.indexWhere((node) => node.id == previous);
      if (index >= 0) _walkIndex = index;
    }
  }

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
  String? get previewNodeId => _view == null
      ? null
      : walkNode?.id ?? _sourcePreviews[_focusedSource]?.node.id;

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
    // Explicitly previewing a farm takes over from the guided walk.
    _walkIndex = null;
    _undoWalkId = null;
    _mapNetwork = null;
    final siteId = preview.node.id;
    if (_focus != null && !_visiblePaths.any((p) => p.targetNodeId == siteId)) {
      _focus = (group: null, demand: demand, resource: resource);
      _updateVisiblePaths();
    }
    _focusedSource = key;
    notifyListeners();
    return siteId;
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

  BdoRecipeWorkerPlan? _candidate(String id, bool add, String? resourceId) {
    final view = _view;
    if (busy || view == null || _disposed) return null;
    return (add ? view.additions : view.removals)[(id, resourceId)];
  }

  bool canAdd(String id, {String? resourceId}) =>
      _candidate(id, true, resourceId) != null;
  bool canRemove(String id, {String? resourceId}) =>
      _candidate(id, false, resourceId) != null;

  // Hover/focus should only update the cost rows and the map overlay.
  final adjustment = ValueNotifier<RecipeWorkerAdjustment?>(null);

  void previewAdjustment(
    BdoWorkerRecipeDemand demand, {
    required bool add,
    required Object owner,
    String? resourceId,
  }) {
    final next = _candidate(demand.id, add, resourceId);
    final view = _view;
    if (next == null ||
        view == null ||
        identical(adjustment.value?.owner, owner)) {
      return;
    }
    adjustment.value = RecipeWorkerAdjustment.compare(
      owner: owner,
      data: view.allocator.data,
      before: view.plan,
      after: next,
      demand: demand,
      add: add,
      resourceId: resourceId,
    );
  }

  void clearAdjustment([Object? owner]) {
    if (_disposed ||
        (owner != null && !identical(adjustment.value?.owner, owner))) {
      return;
    }
    adjustment.value = null;
  }

  @override
  void notifyListeners() {
    clearAdjustment();
    super.notifyListeners();
  }

  List<BdoResourceDefinition> get addableItems =>
      (data?.resources
                .where((r) => data!.workerNodesForResource(r.id).isNotEmpty)
                .toList() ??
            [])
        ..sort((a, b) => a.name.compareTo(b.name));
  // Eyes change the map projection only. Never persist these paths as the
  // allocation, even if the player changes CP or checks a node while focused.
  ({String? group, String? demand, String? resource})? _focus;
  String? _focusLabel;
  String? get focusLabel => _focusLabel;
  List<BdoProductionNodePath> _visiblePaths = const [];
  List<BdoWorkerNode>? _walk;
  int? _walkIndex;
  String? _undoWalkId;
  bool get canUndoWalk => _undoWalkId != null;
  BdoNodeNetworkPlan? _mapNetwork;
  BdoNodeNetworkPlan? get visibleNetwork => _mapNetwork ??= plan?.networkFor(
    _visiblePaths,
    stopAt: walkNode?.id,
    investedNodeIds: investedNodeIds,
  );
  bool get isolatesRoutes => _focus != null || _walkIndex != null;

  RecipeWorkerGroup? groupForRecipe(String name) {
    final needs = demands
        .where((d) => _ownersByDemand[d.id]?.contains(name) ?? false)
        .toList();
    if (needs.isEmpty) return null;
    return RecipeWorkerGroup('recipe:$name', name, [name], needs);
  }

  bool isGroupFocused(RecipeWorkerGroup group) => _focus?.group == group.id;
  bool isDemandFocused(String demandId, [String? resourceId]) =>
      _focus?.demand == demandId && _focus?.resource == resourceId;

  void toggleGroupFocus(RecipeWorkerGroup group) {
    _focus = isGroupFocused(group)
        ? null
        : (group: group.id, demand: null, resource: null);
    _applyFocus();
  }

  void toggleDemandFocus(String demandId, [String? resourceId]) {
    _focus = isDemandFocused(demandId, resourceId)
        ? null
        : (group: null, demand: demandId, resource: resourceId);
    _applyFocus();
  }

  void clearFocus() {
    _focus = null;
    _applyFocus();
  }

  void _applyFocus() {
    _focusedSource = null;
    _updateVisiblePaths();
    notifyListeners();
  }

  void _updateVisiblePaths() {
    _walk = null;
    _walkIndex = null;
    _undoWalkId = null;
    _mapNetwork = null;
    _focusLabel = null;
    final view = _view;
    final focus = _focus;
    if (view == null || focus == null) {
      if (view == null) _focus = null;
      _visiblePaths = view?.plan.paths.values.toList() ?? const [];
      return;
    }
    // Resolve against the new allocation. A recipe's own header also
    // includes its ingredients in the separate Shared section.
    final sites = <String>{};
    if (focus.group case final id?) {
      final group = id.startsWith('recipe:')
          ? groupForRecipe(id.substring('recipe:'.length))
          : groups.where((g) => g.id == id).firstOrNull;
      if (group != null) {
        _focusLabel = group.title;
        for (final d in group.demands) {
          sites.addAll(view.plan.nodesFor(d.id));
        }
      }
    } else {
      final demand = demands.where((d) => d.id == focus.demand).firstOrNull;
      final resource = focus.resource;
      if (demand != null &&
          (resource == null || demand.resourceUnits.containsKey(resource))) {
        _focusLabel =
            view.allocator.data.resourcesById[resource]?.name ?? demand.name;
        sites.addAll(
          view.allocator.sourceNodeIds(demand.id, resourceId: resource),
        );
      }
    }
    if (_focusLabel == null) _focus = null;
    _visiblePaths = [
      for (final path in view.plan.paths.values)
        if (_focus == null || sites.contains(path.targetNodeId)) path,
    ];
  }

  List<BdoWorkerNode> get investmentNodes => _walk ??= _visiblePaths.isEmpty
      ? const []
      : orderedWorkerWalk(data!, _visiblePaths);
  int get walkCount => investmentNodes.length;
  // Count only this route. Saved checks may also belong to a hidden crop,
  // a previous recipe or a connection shared by several destinations.
  int get walkRemaining =>
      investmentNodes.where((n) => !investedNodeIds.contains(n.id)).length;
  int get walkPosition => (_walkIndex ?? -1) + 1;
  BdoWorkerNode? get walkNode =>
      _walkIndex == null ? null : investmentNodes[_walkIndex!];

  String? stepWalk(int delta) => _stepWalk(delta);

  String? _stepWalk(int delta, {String? undoId}) {
    if (busy || walkCount == 0) return null;
    final nodes = investmentNodes;
    final from = _walkIndex ?? (delta < 0 ? 0 : -1);
    var index = (from + delta) % nodes.length;
    // Opening and advancing find unfinished steps in the original order.
    // Back always reaches checked nodes for corrections. If there is no
    // other unfinished step, allow review instead of looping in place.
    if (delta == 1) {
      for (var i = 0; i < nodes.length; i++) {
        final candidate = (index + i) % nodes.length;
        if (candidate == from) break;
        if (!investedNodeIds.contains(nodes[candidate].id)) {
          index = candidate;
          break;
        }
      }
    }
    _undoWalkId = undoId;
    _walkIndex = index;
    _focusedSource = null;
    _mapNetwork = null;
    final id = walkNode!.id;
    notifyListeners();
    return id;
  }

  void endWalk() {
    if (_walkIndex == null) return;
    _walkIndex = null;
    _undoWalkId = null;
    _mapNetwork = null;
    notifyListeners();
  }

  // Only a new check in the guide moves the camera. Manual list checks stay put.
  String? completeWalkNode(String id) {
    if (busy || walkNode?.id != id || !investedNodeIds.add(id)) return null;
    _save();
    if (walkRemaining > 0) return _stepWalk(1, undoId: id);
    _undoWalkId = id;
    _mapNetwork = null;
    notifyListeners();
    return null;
  }

  String? undoWalk() {
    final id = _undoWalkId;
    if (busy || id == null) return null;
    final index = investmentNodes.indexWhere((node) => node.id == id);
    if (index < 0 || !investedNodeIds.remove(id)) return null;
    _walkIndex = index;
    _undoWalkId = null;
    _mapNetwork = null;
    _save();
    notifyListeners();
    return id;
  }

  void toggleInvested(String id) {
    if (!investmentNodes.any((n) => n.id == id)) return;
    _undoWalkId = null;
    if (!investedNodeIds.remove(id)) investedNodeIds.add(id);
    if (_walkIndex != null) _mapNetwork = null;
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
      final loaded = await Future.wait<Object>([
        loadMap(),
        loadEconomics(),
        if (loadLodging != null) loadLodging!(),
      ]);
      if (_disposed) return;
      data = loaded[0] as BdoResourceMapDataset;
      economics = loaded[1] as BdoWorkerEconomicsDataset;
      if (loaded.length > 2) lodging = loaded[2] as LodgingDataset;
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

  void receiveWorkerSettings(
    BdoNodeNetworkPreferences value, {
    required bool sharedBudget,
  }) {
    final cp = sharedBudget ? value.recipeWorkers.budget : budget;
    if (cp == budget && (_lastSettings?.sameWorkerHousingAs(value) ?? true)) {
      return;
    }
    receiveBudget(cp);
  }

  void receiveBudget(int value) {
    // A profile edit can arrive before the first visit to the map. Retain the
    // saved sites and checklist until the dataset is ready to restore them.
    budget = value;
    if (data == null || economics == null) {
      notifyListeners();
      return;
    }
    unawaited(
      _calculate(
        restore:
            plan?.paths.keys.toSet() ??
            (_saved.hasSelection ? _saved.nodeIds : null),
        save: false,
      ),
    );
  }

  Future<void> setBudget(int value) async {
    if (value < 0 || value == budget) return;
    budget = value;
    // Imperial needs the total immediately, even while the worker isolate
    // is still looking for a new allocation.
    onBudgetChanged?.call(value);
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
      _lastSettings = workerSettings?.call();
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
          lodging,
          _lastSettings,
          restore != null && (plan?.legacyRoutes ?? !_saved.includesLodging),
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
      if (result.missingSavedSites) {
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
    final next = _candidate(id, add, resourceId);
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
        lodging,
        _lastSettings,
        plan!.legacyRoutes,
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
      includesLodging: lodging != null && plan != null && !plan!.legacyRoutes,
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
    adjustment.dispose();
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
    this.lodging,
    this.settings,
    this.legacyRoutes,
  );
  final BdoResourceMapDataset data;
  final BdoWorkerEconomicsDataset economics;
  final List<BdoWorkerRecipeDemand> demands;
  final int budget;
  final Set<String>? restore;
  final Set<String> extraResourceIds, manualNodeIds;
  final LodgingDataset? lodging;
  final BdoNodeNetworkPreferences? settings;
  final bool legacyRoutes;
}

typedef _AutomaticPlan = ({
  _WorkerView view,
  bool missingSavedSites,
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

  // A pin for one shop item must not restore every old automatic site for
  // that item. Keep pins and any site that can supply another recipe need.
  Set<String>? savedSites(List<BdoWorkerRecipeDemand> needs) {
    final ids = job.restore;
    if (ids == null) return null;
    final requiredResources = {for (final d in needs) ...d.resourceUnits.keys};
    return {
      for (final id in ids)
        if (job.manualNodeIds.contains(id) ||
            !resources.replacedByShop(id) ||
            job.data.workerNodesById[id]!.outputs.any(
              (o) => requiredResources.contains(o.resourceId),
            ))
          id,
    };
  }

  (BdoRecipeWorkerAllocator, BdoRecipeWorkerPlan) allocate(
    List<BdoWorkerRecipeDemand> demands,
  ) => _allocate(
    _WorkerJob(
      job.data,
      job.economics,
      demands,
      job.budget,
      savedSites(demands),
      job.extraResourceIds,
      job.manualNodeIds,
      job.lodging,
      job.settings,
      job.legacyRoutes,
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
    missingSavedSites:
        savedSites(demands)?.any((id) => !best.$2.paths.containsKey(id)) ??
        false,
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
    lodging: job.lodging,
    workerSettings: job.settings,
    roots: job.settings?.rootNodeIds,
  );
  final plan = job.restore == null
      ? allocator.allocate(
          job.budget,
          seedNodeIds: job.manualNodeIds,
          automaticDemandIds: job.demands.map((d) => d.id).toSet(),
        )
      : allocator.restore(
          job.budget,
          job.restore!,
          preserveSaved: true,
          legacyRoutes: job.legacyRoutes,
        );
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
