import 'dart:convert';
import 'dart:math' as math;

import 'package:bdo_map_core/bdo_map_core.dart';

import '../../data/catalog/resource_map_vendor_prices.dart';
import '../../domain/catalog/temporarily_archived_items.dart';
import '../../domain/models/catalog_models.dart';
import '../../domain/planner/ingredient_quality.dart';
import '../../domain/planner/planner_engine.dart';
import '../../domain/planner/planner_models.dart';
import '../../domain/planner/source_resolution.dart';

/// Fractional steady-state requirements for one final item. Rounding every
/// subrecipe to one craft would distort long-run node ratios. This projection
/// never reads the Craft Planner's target, inventory, completion or buy flags.
class RecipeWorkerLeaf {
  const RecipeWorkerLeaf(
    this.name,
    this.quantity,
    this.itemId,
    this.vendor,
    this.manual, {
    this.alternativeUnits = const {},
    this.group,
  });
  final String name;
  final double quantity;
  final int? itemId;
  final bool vendor;
  final bool manual;
  final Map<String, double> alternativeUnits;
  final String? group;

  RecipeWorkerLeaf scaled(double factor) => RecipeWorkerLeaf(
    name,
    quantity * factor,
    itemId,
    vendor,
    manual,
    alternativeUnits: alternativeUnits,
    group: group,
  );

  String get key {
    final identity = itemId == null ? name.toLowerCase() : 'item:$itemId';
    final options = alternativeUnits.keys.toList()..sort();
    return [
      identity,
      for (final n in options) '$n=${alternativeUnits[n]}',
    ].join('|');
  }
}

class _RecipeWorkerCycle extends StateError {
  _RecipeWorkerCycle(String name) : super('Recipe cycle at $name');
}

class RecipeWorkerCatalog {
  RecipeWorkerCatalog(Map<String, Recipe> source, this.rules)
    : recipes = Map.unmodifiable(source),
      _byName = {for (final r in source.values) r.name.toLowerCase(): r};
  factory RecipeWorkerCatalog.fromModes(
    Map<String, Map<String, Recipe>> modes,
    PlannerRules rules,
  ) {
    final items = <String, Recipe>{};
    final versions = <String, Map<String, Recipe>>{};
    for (final mode in modes.entries) {
      for (final recipe in mode.value.values) {
        if (recipe.isCraftable) {
          (versions[recipe.name] ??= {})[mode.key] = recipe;
        }
        if (recipe.isCraftable || items[recipe.name]?.isCraftable != true) {
          items[recipe.name] = recipe;
        }
      }
    }
    for (final entry in versions.entries.where((e) => e.value.length > 1)) {
      items[entry.key] = _combinePreparations(entry.value);
    }
    return RecipeWorkerCatalog(items, rules);
  }

  static Recipe _combinePreparations(Map<String, Recipe> versions) {
    final preferred = versions.values.last;
    List<RecipeVariant> formulas(Recipe r) {
      if (r.variants.isNotEmpty) return r.variants;
      final label = switch (r.type.toLowerCase()) {
        'alchemy' => 'Residence Alchemy',
        'cooking' => 'Cooking',
        _ when r.ingredients.length == 1 => r.ingredients.single.name,
        _ => r.method ?? 'Processing',
      };
      return [
        RecipeVariant(
          id: 'default',
          label: label,
          type: r.type,
          baseOutput: r.baseOutput,
          method: r.method,
          ingredients: r.ingredients,
          outputMinimum: r.outputMinimum,
          outputMaximum: r.outputMaximum,
        ),
      ];
    }

    // Some modes include an identical copy of a processing formula with the
    // inputs in a different order. Only add genuinely different preparations.
    String signature(RecipeVariant v) {
      final slots = [
        for (final input in v.ingredients)
          jsonEncode([
            for (final name in ({
              input.name,
              ...input.options,
            }.toList()..sort()))
              [name, input.unitsPerCraft(name)],
          ]),
      ]..sort();
      // Embedded Simple Alchemy formulas also occur as Processing recipes.
      final skill = const {'alchemy', 'cooking'}.contains(v.type)
          ? v.type
          : 'processing';
      return jsonEncode([skill, v.batchMultiplier, slots]);
    }

    final base = formulas(preferred);
    final known = base.map(signature).toSet();
    final options = [...base];
    for (final entry in versions.entries.toList().reversed.skip(1)) {
      for (final v in formulas(entry.value)) {
        if (!known.add(signature(v))) continue;
        options.add(
          RecipeVariant(
            id: '${entry.key}/${v.id}',
            label: v.label,
            type: v.type,
            routeId: '${entry.key}/${v.routeId}',
            batchMultiplier: v.batchMultiplier,
            baseOutput: v.baseOutput,
            method: v.method,
            ingredients: v.ingredients,
            outputMinimum: v.outputMinimum,
            outputMaximum: v.outputMaximum,
          ),
        );
      }
    }
    if (options.length == base.length) return preferred;
    return Recipe(
      name: preferred.name,
      type: preferred.type,
      baseOutput: preferred.baseOutput,
      group: preferred.group,
      method: preferred.method,
      ingredients: preferred.ingredients,
      marketId: preferred.marketId,
      sourceNote: preferred.sourceNote,
      vendor: preferred.vendor,
      location: preferred.location,
      npcPrice: preferred.npcPrice,
      qualityBase: preferred.qualityBase,
      qualityGrade: preferred.qualityGrade,
      outputMinimum: preferred.outputMinimum,
      outputMaximum: preferred.outputMaximum,
      role: preferred.role,
      variants: options,
      defaultVariantId: preferred.defaultVariant?.id ?? base.first.id,
    );
  }

  final Map<String, Recipe> recipes;
  final Map<String, Recipe> _byName;
  final PlannerRules rules;
  final _sources = <String, ResolvedSourceInfo>{};
  // The planner and map sometimes use different names for the same item
  // (Fortune Mushroom / Fortune Teller Mushroom). Never infer a shop from
  // the base name of a different grade, or from a non-silver exchange.
  late final _vendorsById = <String, String>{
    for (final entry in rules.vendorInfo.entries)
      if (entry.value.price > 0 && entry.value.price.isFinite)
        if (rules.marketIds[entry.key] case final id? when id.isNotEmpty)
          id: entry.key,
  };

  ResolvedSourceInfo sourceFor(String name) => _sources.putIfAbsent(name, () {
    final recipe = _byName[name.toLowerCase()];
    final source = resolveSourceInfo(name: name, recipe: recipe, rules: rules);
    final id = recipe?.marketId ?? rules.marketIds[name];
    if (source.npcPrice > 0 || !_available(name)) return source;
    final alias = _vendorsById[id];
    if (alias != null && alias != name) {
      return sourceFor(alias);
    }
    final price = resourceMapVendorPrices[id];
    if (price == null) return source;
    return ResolvedSourceInfo(
      vendor: source.vendor,
      role: source.role,
      location: source.location,
      sourceNote: source.sourceNote,
      npcPrice: price,
    );
  });

  // The map and recipe catalog use different casing for some crop names.
  late final _materialGrades = <String, ({String base, String grade})>{
    for (final base in {
      ...rules.qualityIngredients,
      ...rules.qualityConversions.keys,
    }) ...{
      base.toLowerCase(): (base: base, grade: 'normal'),
      for (final alt in ingredientQualityAlternatives(
        rules: rules,
        ingredientName: base,
      ))
        if (alt.grade == 'high' || alt.grade == 'special')
          alt.name.toLowerCase(): (base: base, grade: alt.grade),
    },
    for (final r in recipes.values)
      if (r.qualityBase != null &&
          const {'high', 'special'}.contains(r.qualityGrade))
        r.name.toLowerCase(): (base: r.qualityBase!, grade: r.qualityGrade!),
  };

  ({String base, String grade})? materialGrade(String name) =>
      _materialGrades[name.toLowerCase()];

  List<String> get targets =>
      recipes.values
          .where(
            (r) =>
                r.isCraftable &&
                !rules.legacyUnavailableItems.contains(r.name) &&
                !isTemporarilyArchivedItem(r.name, itemId: r.marketId),
          )
          .map((r) => r.name)
          .toSet()
          .toList()
        ..sort();

  bool _available(String name) =>
      !rules.legacyUnavailableItems.contains(name) &&
      !isTemporarilyArchivedItem(
        name,
        itemId: _byName[name.toLowerCase()]?.marketId ?? rules.marketIds[name],
      );

  final _amountCache = <(String, String, Ingredient), Map<String, double>>{};

  Map<String, double> ingredientAmounts(Recipe parent, Ingredient slot) =>
      _amountCache.putIfAbsent((parent.name, parent.type, slot), () {
        final amounts = <String, double>{};
        for (final base in {slot.name, ...slot.options}) {
          if (!_available(base)) continue;
          amounts[base] = slot.unitsPerCraft(base);
          if (parent.type.toLowerCase() == 'processing' ||
              recipeHasAuthoritativeQualityVariants(parent.name)) {
            continue;
          }
          for (final grade in ingredientQualityAlternatives(
            rules: rules,
            ingredientName: base,
          )) {
            if (!_available(grade.name)) continue;
            amounts.putIfAbsent(
              grade.name,
              () => slot.unitsPerCraft(
                base,
                qualityName: grade.name,
                qualityValue: grade.ratio,
              ),
            );
          }
        }
        return Map.unmodifiable(amounts);
      });

  List<RecipeWorkerLeaf> expand(String target) => _routes(target, null).first;

  List<List<RecipeWorkerLeaf>> workerRoutes(
    String target,
    RecipeWorkerResources resources,
  ) => _routes(target, resources);

  List<List<RecipeWorkerLeaf>> _routes(
    String target,
    RecipeWorkerResources? resources,
  ) {
    final root = _byName[target.toLowerCase()];
    if (root == null || !root.isCraftable || !_available(target)) {
      throw ArgumentError.value(target, 'recipe');
    }
    final state = PlannerState(target: target);
    final cache = <String, List<List<RecipeWorkerLeaf>>>{};
    final path = <String>{};

    // Compare *complete* alternatives before pooling their worker yields.
    // Buying a valid substitute can cover this slot, but buying just one
    // ingredient of a multi-input preparation cannot cover its other inputs.
    void preferSupply(List<List<RecipeWorkerLeaf>> options) {
      if (options.length < 2) return;
      List<RecipeWorkerLeaf>? purchase;
      var cost = double.infinity;
      for (final route in options) {
        if (route.isEmpty || !route.every((l) => l.vendor)) continue;
        final price = route.fold<double>(
          0,
          (total, l) => total + l.quantity * sourceFor(l.name).npcPrice,
        );
        if (price < cost) {
          purchase = route;
          cost = price;
        }
      }
      if (purchase != null) {
        resources?.recordShopAlternatives(options);
        options
          ..clear()
          ..add(purchase);
      } else if (resources != null &&
          options.any((r) => r.any(resources.hasSource))) {
        options.removeWhere((r) => !r.any(resources.hasSource));
      }
    }

    List<List<RecipeWorkerLeaf>> distinct(List<List<RecipeWorkerLeaf>> routes) {
      if (routes.length <= 1) return routes;
      if (resources == null) return [routes.first];
      // The same worker inputs may appear through many different recipes.
      // Keep one representative for each, preferring fewer off-map materials.
      final bySupply = <String, List<RecipeWorkerLeaf>>{};
      final missing = <String, int>{};
      for (final route in routes) {
        final demands = resources.demands(route);
        final key = jsonEncode([
          for (final d
              in demands.toList()..sort((a, b) => a.id.compareTo(b.id)))
            [d.id, d.quantity.toStringAsPrecision(12)],
        ]);
        final gaps = route
            .where((l) => !l.vendor && !resources.hasSource(l))
            .length;
        if (!missing.containsKey(key) || gaps < missing[key]!) {
          bySupply[key] = route;
          missing[key] = gaps;
        }
      }
      return bySupply.values.toList();
    }

    List<List<RecipeWorkerLeaf>> project(String name) {
      final saved = cache[name];
      if (saved != null) return saved;
      final raw = _leaf(name, 1);
      final original = _byName[name.toLowerCase()];
      if (original == null ||
          !original.isCraftable ||
          (name != target && raw.vendor)) {
        if (raw.vendor) resources?.recordShopItem(raw);
        return cache[name] = [
          [raw],
        ];
      }
      if (!path.add(name)) throw _RecipeWorkerCycle(name);
      try {
        final primary = original.defaultVariant?.id;
        final formulas = <String?>[
          primary,
          if (resources != null)
            for (final v in original.variants)
              if (v.id != primary) v.id,
        ];
        final candidates = <List<RecipeWorkerLeaf>>[];
        if (resources != null && name != target && resources.hasSource(raw)) {
          candidates.add([raw]);
        }
        for (final id in formulas) {
          final recipe = original.resolveVariant(id);
          final output = const PlannerEngine().outputPerCraft(
            recipe: recipe,
            state: state,
          );
          if (!output.isFinite || output <= 0) {
            throw StateError('Invalid output for $name');
          }
          var combinations = <List<RecipeWorkerLeaf>>[[]];
          for (final slot in recipe.ingredients) {
            final amounts = ingredientAmounts(recipe, slot);
            if (amounts.isEmpty) {
              throw StateError('No available ingredient for ${slot.name}');
            }
            final options = <List<RecipeWorkerLeaf>>[];
            for (final entry in amounts.entries) {
              try {
                for (final route in project(entry.key)) {
                  options.add([
                    for (final l in route) l.scaled(entry.value / output),
                  ]);
                }
              } on _RecipeWorkerCycle {
                // A cyclic alternative cannot supply its own input.
                continue;
              }
            }
            if (options.isEmpty) {
              combinations = [];
              break;
            }
            preferSupply(options);
            final groups = distinct(
              _poolRoutes(
                options,
                group: slot.substituteGroup,
                resources: resources,
              ),
            );
            combinations = distinct([
              for (final prefix in combinations)
                for (final group in groups) combine([prefix, group]),
            ]);
          }
          candidates.addAll(combinations);
        }
        if (candidates.isEmpty) throw _RecipeWorkerCycle(name);
        preferSupply(candidates);
        return cache[name] = distinct(
          _poolRoutes(candidates, resources: resources),
        );
      } finally {
        path.remove(name);
      }
    }

    return project(target);
  }

  /// Combine routes that differ in exactly one input. All other inputs and
  /// their amounts must match. AB / AC / BC therefore give three possible
  /// pairs, never two slots that could both be filled with A.
  static List<List<RecipeWorkerLeaf>> _poolRoutes(
    List<List<RecipeWorkerLeaf>> routes, {
    String? group,
    RecipeWorkerResources? resources,
  }) {
    if (routes.length < 2) return routes;
    String identity(RecipeWorkerLeaf l) =>
        jsonEncode([l.key, l.quantity.toStringAsPrecision(12)]);
    final unique = <String, List<RecipeWorkerLeaf>>{};
    for (final route in routes) {
      unique.putIfAbsent(
        jsonEncode(route.map(identity).toList()..sort()),
        () => route,
      );
    }
    final groups = <String, List<(List<RecipeWorkerLeaf>, int)>>{};
    for (final route in unique.values) {
      // Shop water and similar side ingredients need no node. Keep the
      // representative route's quantities, but let its worker input compete.
      final active = [
        for (var i = 0; i < route.length; i++)
          if (resources == null || !route[i].vendor) i,
      ];
      final slots = active.isEmpty
          ? List.generate(route.length, (i) => i)
          : active;
      for (final index in slots) {
        final common = [
          for (final j in slots)
            if (j != index) identity(route[j]),
        ]..sort();
        (groups[jsonEncode(common)] ??= []).add((route, index));
      }
    }
    final covered = <List<RecipeWorkerLeaf>>{};
    final result = <List<RecipeWorkerLeaf>>[];
    for (final matches in groups.values.where((g) => g.length > 1)) {
      final (base, index) = matches.first;
      final leaf = base[index];
      final units = <String, double>{};
      for (final (route, slot) in matches) {
        covered.add(route);
        final other = route[slot];
        final scale = leaf.quantity / other.quantity;
        for (final entry in {
          other.name: 1.0,
          ...other.alternativeUnits,
        }.entries) {
          units[entry.key] = math.max(
            units[entry.key] ?? 0,
            scale * entry.value,
          );
        }
      }
      final efficiency = units.remove(leaf.name)!;
      final merged = [...base];
      merged[index] = RecipeWorkerLeaf(
        leaf.name,
        leaf.quantity / efficiency,
        leaf.itemId,
        leaf.vendor,
        leaf.manual,
        alternativeUnits: {
          for (final e in units.entries) e.key: e.value / efficiency,
        },
        group: group ?? leaf.group,
      );
      result.add(merged);
    }
    return [
      ...result,
      for (final route in unique.values)
        if (!covered.contains(route)) route,
    ];
  }

  /// One baseline final item per selected recipe; shared leaves add, rather
  /// than competing as duplicate demands. No inventory or worker stats enter.
  static List<RecipeWorkerLeaf> combine(
    Iterable<List<RecipeWorkerLeaf>> chains,
  ) {
    final totals = <String, RecipeWorkerLeaf>{};
    for (final chain in chains) {
      for (final leaf in chain) {
        final key = leaf.key;
        final previous = totals[key];
        totals[key] = RecipeWorkerLeaf(
          previous?.name ?? leaf.name,
          (previous?.quantity ?? 0) + leaf.quantity,
          leaf.itemId,
          (previous?.vendor ?? false) || leaf.vendor,
          (previous?.manual ?? false) || leaf.manual,
          alternativeUnits: leaf.alternativeUnits,
          group: previous?.group ?? leaf.group,
        );
      }
    }
    return totals.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  RecipeWorkerLeaf _leaf(String name, double quantity) {
    final recipe = _byName[name.toLowerCase()];
    final acquisition = rules.acquisitionInfo[name];
    final routes = acquisition?.status == 'reviewed'
        ? acquisition!.routes.where((r) => r.isDisplayable).toList()
        : const <ItemAcquisitionRoute>[];
    final vendor = sourceFor(name).npcPrice > 0;
    final manual = routes.any(
      (r) => {
        'gathering',
        'hunting',
        'manual_gathering',
        'field_gathering',
        'farming',
      }.contains(r.kind),
    );
    return RecipeWorkerLeaf(
      name,
      quantity,
      int.tryParse(recipe?.marketId ?? rules.marketIds[name] ?? ''),
      vendor,
      manual,
    );
  }

  static BdoResourceDefinition? resourceFor(
    RecipeWorkerLeaf leaf,
    BdoResourceMapDataset data,
  ) {
    final matches = data.resources
        .where(
          (r) =>
              (leaf.itemId != null && r.gameItemId == leaf.itemId) ||
              r.name.toLowerCase() == leaf.name.toLowerCase() ||
              r.aliases.any((s) => s.toLowerCase() == leaf.name.toLowerCase()),
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  static List<BdoWorkerRecipeDemand> workerDemands(
    List<RecipeWorkerLeaf> leaves,
    BdoResourceMapDataset data,
  ) {
    return RecipeWorkerResources(data).demands(leaves);
  }
}

/// Resolves the map's item names and aliases once for one planning request.
class RecipeWorkerResources {
  RecipeWorkerResources(this.data);
  final BdoResourceMapDataset data;
  final _resourceCache = <(String, int?), BdoResourceDefinition?>{};
  final _workerUnits = <String, Map<String, double>>{};
  // A saved proposal can still contain previously recommended sites for
  // these alternatives, including grades the vendor doesn't sell.
  final Set<String> _shopReplacements = {};

  void recordShopItem(RecipeWorkerLeaf leaf) {
    final resource = _resource(leaf);
    if (resource != null) _shopReplacements.add(resource.id);
  }

  void recordShopAlternatives(List<List<RecipeWorkerLeaf>> routes) {
    for (final route in routes) {
      for (final leaf in route) {
        _shopReplacements.addAll(_units(leaf).keys);
      }
    }
  }

  bool replacedByShop(String nodeId) =>
      data.workerNodesById[nodeId]?.outputs.any(
        (output) => _shopReplacements.contains(output.resourceId),
      ) ??
      false;

  BdoResourceDefinition? _resource(RecipeWorkerLeaf leaf) =>
      _resourceCache.putIfAbsent((
        leaf.name,
        leaf.itemId,
      ), () => RecipeWorkerCatalog.resourceFor(leaf, data));

  bool handGathered(RecipeWorkerLeaf leaf, bool Function(String)? hasSpot) {
    if (leaf.vendor || hasSource(leaf)) return false;
    return leaf.manual ||
        hasSpot?.call(leaf.name) == true ||
        _resource(leaf)?.acquisitionModes.any(
              (mode) => mode != BdoAcquisitionMode.workerNode,
            ) ==
            true;
  }

  Map<String, double> _units(RecipeWorkerLeaf leaf) => _workerUnits.putIfAbsent(
    leaf.key,
    () {
      final units = <String, double>{};
      for (final option in {leaf.name: 1.0, ...leaf.alternativeUnits}.entries) {
        final item = option.key == leaf.name
            ? leaf
            : RecipeWorkerLeaf(option.key, 1, null, false, false);
        final resource = _resource(item);
        if (resource != null &&
            data.workerNodesForResource(resource.id).isNotEmpty) {
          units[resource.id] = math.max(units[resource.id] ?? 0, option.value);
        }
      }
      return units;
    },
  );
  bool hasSource(RecipeWorkerLeaf leaf) =>
      !leaf.vendor && _units(leaf).isNotEmpty;

  List<BdoWorkerRecipeDemand> demands(List<RecipeWorkerLeaf> leaves) {
    final demands = <String, BdoWorkerRecipeDemand>{};
    for (final leaf in leaves) {
      if (leaf.vendor) continue;
      final units = _units(leaf);
      if (units.isEmpty) continue;
      final ids = units.keys.toList()..sort();
      // Express equivalent slots in the same units even when their recorded
      // base ingredients differ. A fixed slot retains its own demand.
      final scale = units[ids.first]!;
      final normalized = {for (final id in ids) id: units[id]! / scale};
      final firstName = data.resourcesById[ids.first]!.name;
      final id = ids.length == 1
          ? firstName
          : 'options:${normalized.entries.map((e) => '${e.key}=${e.value}').join('|')}';
      final previous = demands[id];
      final group = leaf.group;
      final label = ids.length == 1
          ? firstName
          : group != null &&
                !group.startsWith('BDO group') &&
                !group.contains(':')
          ? group
          : previous?.name ?? '${leaf.name} or substitute';
      demands[id] = BdoWorkerRecipeDemand(
        id: id,
        name: label,
        quantity: (previous?.quantity ?? 0) + leaf.quantity / scale,
        resourceUnits: normalized,
      );
    }
    return demands.values.toList();
  }
}
