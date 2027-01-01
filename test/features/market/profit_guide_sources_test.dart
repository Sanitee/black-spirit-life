import 'package:bdo_craft_planner_flutter/domain/gukbap_lab.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/features/market/profit_guide_sources.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/gukbap_lab_vendors.dart';
import 'package:bdo_gathering_companion/domain/models.dart' show Catalog;
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BdoResourceMapDataset map;
  late Catalog guides;
  late ProfitGuideSources sources;

  setUpAll(() async {
    map = withGukbapVendors(await BdoResourceMapLoader.loadBundled());
    guides = await Catalog.shared();
    sources = await ProfitGuideSources.load(() async => map);
  });

  test(
    'rare drops use the source, not a secondary drop or market grade',
    () async {
      ItemAcquisitionRule rule(String kind, String summary) =>
          ItemAcquisitionRule(
            canonicalName: 'Test',
            status: 'reviewed',
            itemId: null,
            reviewedAt: '',
            routes: [
              ItemAcquisitionRoute(
                kind: kind,
                summary: summary,
                availability: 'permanent',
                confidence: 'high',
              ),
            ],
          );
      final catalog = await ProfitGuideSources.load(
        () async => map,
        acquisition: {
          'Delotia Essence': rule('manual_gathering', 'Obtain at a low chance'),
          'Test': rule('npc_exchange', 'A rare item'),
        },
      );
      expect(
        catalog.rareDrops,
        containsAll(["Margahan's Fragment", 'Delotia Essence']),
      );
      for (final name in [
        'Rough Marble',
        'Copper Ore',
        'Silver Ore',
        'Iron Ore',
        'Ash Timber',
        'Test',
      ]) {
        expect(catalog.rareDrops, isNot(contains(name)), reason: name);
      }
    },
  );

  test(
    'every offered gather action resolves an actual material and location',
    () {
      for (final name in sources.gatherableNames) {
        final requests = <PlannerMapLookupRequest>[];
        final opened = <String>[];
        sources.gatherAction(
          name,
          openMap: requests.add,
          openGathering: opened.add,
        )!();
        expect(requests.length + opened.length, 1, reason: name);
        if (opened.isNotEmpty) {
          expect(opened.single, name);
          expect(
            guides
                .guidesForLoot(name)
                .any(
                  (g) =>
                      g.spot.mapped &&
                      g.spot.materials.any((m) => m['name'] == name),
                ),
            isTrue,
            reason: name,
          );
        } else {
          final request = requests.single;
          expect(request.source, PlannerMapLookupSource.manualGathering);
          final id = request.resourceId!;
          expect(map.resourcesById[id]!.name, name);
          expect(map.hasMappedManualSource(id), isTrue, reason: name);
        }
      }
    },
  );

  test(
    'crop pins are direct, worker-only, indirect and common drops stay out',
    () {
      for (final entry in const {
        'Goosefoot Leaf': 'item:820104',
        'Bracken': 'item:5532',
        'Napa Cabbage': 'item:820120',
        'Radish': 'item:820123',
        'Rice': 'item:820117',
        'Iron Ore': 'item:4001',
      }.entries) {
        final requests = <PlannerMapLookupRequest>[];
        sources.gatherAction(entry.key, openMap: requests.add)!();
        expect(requests.single.resourceId, entry.value);
        expect(map.gatheringPointsForResource(entry.value), isNotEmpty);
      }
      for (final name in [
        'Coconut',
        'Chicken Meat',
        'Cooking Honey',
        'Trace of Nature',
        'Mineral Water',
        'Unknown',
      ]) {
        expect(sources.gatherableNames, isNot(contains(name)));
        expect(
          sources.gatherAction(name, openMap: (_) {}, openGathering: (_) {}),
          isNull,
        );
      }
    },
  );

  test('direct guide and mapped NPC actions stay independent', () {
    final requests = <PlannerMapLookupRequest>[];
    final opened = <String>[];
    for (final item in ['Lion Meat', 'Milk']) {
      sources.gatherAction(
        item,
        openMap: requests.add,
        openGathering: opened.add,
      )!();
    }
    expect(opened, ['Lion Meat', 'Milk']);
    expect(requests, isEmpty);
    sources.gatherAction('Milk', openMap: requests.add)!();
    expect(requests.single.resourceId, 'item:9065');
    expect(sources.vendorAction('Lion Meat', openMap: requests.add), isNull);
    expect(sources.vendorAction('Mineral Water'), isNull);
    for (final name in [
      'Mineral Water',
      'Buckwheat',
      if (GukbapLab.enabled) 'Beef Stock',
    ]) {
      sources.vendorAction(name, openMap: requests.add)!();
      expect(requests.last.materialName, name);
      expect(requests.last.source, PlannerMapLookupSource.npcVendors);
      expect(map.vendorNpcsForItem(name), isNotEmpty);
    }
  });

  test('missing map and guide fail independently', () async {
    final partial = await ProfitGuideSources.load(null);
    expect(partial.gatherableNames, contains('Milk'));
    expect(partial.vendorAction('Mineral Water', openMap: (_) {}), isNull);
    final pins = await ProfitGuideSources.load(
      () async => map,
      loadGuides: () async => throw Exception('offline'),
    );
    expect(pins.gatherableNames, contains('Iron Ore'));
    expect(pins.vendorAction('Mineral Water', openMap: (_) {}), isNotNull);
  });
}
