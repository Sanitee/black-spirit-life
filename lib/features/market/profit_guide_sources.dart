import 'package:bdo_gathering_companion/domain/models.dart' show Catalog;
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/foundation.dart';

import '../../domain/planner/planner_models.dart' show ItemAcquisitionRule;
import '../planner/planner_contracts.dart';

/// Real destinations for the profit guide. A search category, a worker output
/// or a description mentioning a raw ingredient is not a place to gather it.
final class ProfitGuideSources {
  ProfitGuideSources._(
    this._resources,
    this._guides,
    this._vendors,
    this.rareDrops,
  ) : gatherableNames = Set.unmodifiable({..._resources.keys, ..._guides});

  final Map<String, String> _resources;
  final Set<String> _guides;
  final Set<String> _vendors;

  /// Canonical item names only. These are possible drops, not promised rates.
  final Set<String> gatherableNames;
  final Set<String> rareDrops;

  // Only reviewed gathering statements count. Equipment grade, market
  // scarcity and the mere word "chance" do not measure drop frequency.
  static final _lowChance = RegExp(
    r'\b(?:rare(?:ly)?|(?:low|small) chance)\b',
    caseSensitive: false,
  );
  static bool rareGather(ItemAcquisitionRule rule) =>
      rule.status == 'reviewed' &&
      rule.routes.any(
        (r) =>
            r.isDisplayable &&
            (r.kind == 'manual_gathering' || r.kind == 'hunting') &&
            _lowChance.hasMatch(r.summary),
      );

  /// Resolve both shared indexes once, outside list builds. An unavailable
  /// source must never make a worker-only material look hand gatherable.
  static Future<ProfitGuideSources> load(
    Future<BdoResourceMapDataset> Function()? loadMap, {
    Future<Catalog> Function()? loadGuides,
    Map<String, ItemAcquisitionRule> acquisition = const {},
  }) async {
    final (map, guides) = await (
      _read(loadMap),
      _read(loadGuides ?? Catalog.shared),
    ).wait;
    final resources = <String, String>{};
    final vendors = <String>{};
    if (map != null) {
      for (final item in map.resources) {
        if (!item.acquisitionModes.contains(
              BdoAcquisitionMode.fieldGathering,
            ) &&
            !item.acquisitionModes.contains(BdoAcquisitionMode.hunting)) {
          continue;
        }
        if (map.hasMappedManualSource(item.id) ||
            map
                .fieldSourcesForResource(item.id)
                .any(
                  (source) =>
                      map.gatheringPointsForFieldSource(source.id).isNotEmpty ||
                      map.gatheringSpotsForFieldSource(source.id).isNotEmpty,
                )) {
          resources[item.name] = item.id;
        }
      }
      for (final listing in map.vendorListings) {
        if (map.vendorNpcsById.containsKey(listing.vendorId)) {
          vendors.add(listing.itemName);
        }
      }
    }
    final mappedGuides = <String>{};
    final rareOnly = <String, bool>{};
    if (guides != null) {
      for (final spot in guides.spots) {
        if (!spot.mapped) continue;
        // Generic bonus loot appears on every trip. Only offer a destination
        // when this spot explicitly names the item and can open its guide.
        for (final material in spot.materials) {
          final name = material['name'] as String?;
          if (name == null) continue;
          if (mappedGuides.contains(name) ||
              guides.guidesForLoot(name).any((guide) => guide.spot == spot)) {
            mappedGuides.add(name);
            rareOnly[name] =
                (rareOnly[name] ?? true) && material['rarity'] == 'rare';
          }
        }
      }
    }
    final rare = <String>{
      // The catalog files this under Resh's exchange. The separate mining
      // source is low chance (https://bdodb.wiki/items/margahans-fragment).
      "Margahan's Fragment",
      for (final entry in acquisition.entries)
        if (rareGather(entry.value)) entry.key,
      // A rare bonus at one spot is not necessarily rare at a dedicated
      // deposit. Only infer rarity for guide-only materials with no exceptions.
      for (final entry in rareOnly.entries)
        if (map != null && entry.value && !resources.containsKey(entry.key))
          entry.key,
    };
    return ProfitGuideSources._(
      resources,
      mappedGuides,
      vendors,
      Set.unmodifiable(rare),
    );
  }

  static Future<T?> _read<T>(Future<T> Function()? loader) async {
    try {
      return await loader?.call();
    } on Exception catch (error) {
      debugPrint('Profit guide source unavailable: $error');
      return null;
    }
  }

  /// Open the exact loot guide when available, otherwise the material pins.
  /// Both host callbacks retain Market's current route for the Back action.
  VoidCallback? gatherAction(
    String name, {
    OpenPlannerMapLookup? openMap,
    ValueChanged<String>? openGathering,
  }) {
    if (openGathering != null && _guides.contains(name)) {
      return () => openGathering(name);
    }
    final resource = _resources[name];
    if (resource == null || openMap == null) return null;
    return () => openMap(
      PlannerMapLookupRequest(
        materialName: name,
        resourceId: resource,
        source: PlannerMapLookupSource.manualGathering,
      ),
    );
  }

  VoidCallback? vendorAction(String name, {OpenPlannerMapLookup? openMap}) {
    if (openMap == null || !_vendors.contains(name)) return null;
    return () => openMap(
      PlannerMapLookupRequest(
        materialName: name,
        source: PlannerMapLookupSource.npcVendors,
      ),
    );
  }
}
