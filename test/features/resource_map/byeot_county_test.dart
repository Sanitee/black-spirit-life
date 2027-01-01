import 'dart:convert';

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BdoResourceMapDataset map;
  late Map<String, Object?> source;
  late List<Map<String, Object?>> rows;
  const town = '1795';
  const sites = {
    '1826': ('Rice', 820117, BdoWorldPoint(-1020120, 1285580)),
    '1827': ('Napa Cabbage', 820120, BdoWorldPoint(-1022980, 1300130)),
    '1828': ('Radish', 820123, BdoWorldPoint(-1020000, 1301300)),
    '1829': ('Scarlet Rosebay', 820101, BdoWorldPoint(-1006000, 1294740)),
  };
  setUpAll(() async {
    final text = await rootBundle.loadString(BdoResourceMapLoader.bundledAsset);
    source = jsonDecode(text) as Map<String, Object?>;
    rows = (source['workerNodes']! as List).cast<Map<String, Object?>>();
    map = BdoResourceMapDataset.fromJson(source);
  });

  test(
    'the four orphaned sites connect to Byeot without changing other CP costs or outputs',
    () {
      final parent = map.workerNodesById[town]!;
      expect(parent.linkIds, ['1781', '1793', '1796', ...sites.keys, '1832']);
      expect(map.workerNodes, hasLength(rows.length));
      for (final (i, row) in rows.indexed) {
        final old = BdoWorkerNode.fromJson(row);
        final current = map.workerNodes[i];
        expect(current.id, old.id);
        expect(current.contributionPoints, old.contributionPoints);
        expect(current.resourceIds, orderedEquals(old.resourceIds));
        if (sites.containsKey(current.id)) {
          expect(old.parentId, isNull);
          expect(old.linkIds, isEmpty);
          expect(old.location.z, isNegative);
          expect(current.parentId, town);
          expect(current.siteName, parent.name);
          expect(current.name, "${parent.name} - ${current.activity.label}");
          expect(current.linkIds, [town]);
          expect(current.contributionPoints, 1);
          continue;
        }
        // Other reviewed positions and paired links have their own
        // full-network regression in farm_location_test.dart.
        if (current.isResourceNode || old.linkIds.any((id)=> const {
          '1803','1816','1813','1815','1896','1897','2073','2074','2076','2082'
        }.contains(id))) {
          expect(current.parentId == town, old.parentId == town);
          continue;
        }
        expect(current.name, old.name);
        expect(current.location, old.location);
        expect(current.parentId, old.parentId);
        if (current.id == town) {
          expect(old.linkIds, ['1781', '1793', '1796', '1832']);
        } else {
          expect(current.linkIds, old.linkIds);
        }
      }
      expect(
        map.workerNodes
            .where((n) => n.isProductionNode && n.parentId == null)
            .map((n) => n.id),
        ['2056'],
      );
      expect(map.workerNodesById['2056']!.isResourceNode, isFalse);
    },
  );

  test(
    'map search, saved pins, outputs and route planner agree on location',
    () {
      final routes = const BdoProductionNodePathCostService().calculateAll(
        data: map,
      );
      for (final entry in sites.entries) {
        final node = map.workerNodesById[entry.key]!;
        final (crop, itemId, point) = entry.value;
        expect(node.location, point);
        expect(node.outputs.first.name, crop);
        expect(
          map.workerNodesForResource('item:$itemId'),
          contains(same(node)),
        );
        final key = 'map:workerNode:${node.id}';
        final pin = map.favoriteEntriesByKey[key]!;
        expect(pin.location, point);
        expect(
          map.search('Byeot $crop').map((hit) => hit.favoriteKey),
          contains(key),
        );
        final path = routes[node.id]!.minimumTotalPath!;
        expect(path.orderedNodeIds, [town, node.id]);
        expect(path.totalContributionPoints, 1);
      }
      final result = MaterialRoutePreview.calculate((
        nodes: map.workerNodes,
        eligibleTowns: const <String, Set<String>>{},
        order: const <String>[],
        request: BdoNodeNetworkRequest(
          rootNodeIds: {town},
          contributionPointBudget: 4,
          desiredResourceNodeCounts: {
            for (final (_, itemId, _) in sites.values) 'item:$itemId': 1,
            'item:820102': 1,
          },
        ),
      ));
      expect(result.plan.totalContributionPoints, 4);
      expect(result.plan.selectedNodeIds, containsAll(sites.keys));
      expect(result.paths['item:820102']!.single.targetNodeId, '1829');
    },
  );

  test('a different dataset or a revised site retains its own facts', () {
    final custom = BdoResourceMapDataset.fromJson({
      ...source,
      'manifest': {
        ...source['manifest']! as Map<String, Object?>,
        'datasetVersion': 'other',
      },
    });
    expect(custom.workerNodesById['1826']!.parentId, isNull);
    final revised = BdoResourceMapDataset.fromJson({
      ...source,
      'workerNodes': [
        for (final row in rows)
          if (row['id'] == '1826') {...row, 'name': 'Revised site'} else row,
      ],
    });
    expect(revised.workerNodesById['1826']!.name, 'Revised site');
    expect(revised.workerNodesById[town]!.linkIds, isNot(contains('1826')));
    expect(revised.workerNodesById['1828']!.parentId, town);
  });
}
