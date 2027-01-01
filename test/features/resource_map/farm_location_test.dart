import 'dart:convert';

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, Object?> source;
  late List<Map<String, Object?>> rows;
  late BdoResourceMapDataset map;
  late String original;
  setUpAll(() async {
    source =
        jsonDecode(
              await rootBundle.loadString(BdoResourceMapLoader.bundledAsset),
            )
            as Map<String, Object?>;
    rows = (source['workerNodes']! as List).cast<Map<String, Object?>>();
    original = jsonEncode(rows);
    map = BdoResourceMapDataset.fromJson(source);
  });

  test('all grain sites stay under the right farm and keep all outputs', () {
    // Parent, grain, X/Z in rounded game units, site CP.
    const expected = {
      '131': ('21', 7003, 12012, 61622, 1),
      '135': ('22', 7003, 32754, 80642, 1),
      '151': ('26', 7003, -10029, 72708, 1),
      '171': ('45', 7005, -30241, 30987, 1),
      '172': ('45', 7005, -25163, 27104, 1),
      '435': ('322', 7001, 11543, -56882, 1),
      '439': ('323', 7001, 71427, -64803, 1),
      '852': ('628', 7001, -215572, -14598, 1),
      '853': ('628', 7002, -221807, -1559, 1),
      '1205': ('1160', 7004, 196905, 19475, 2),
      '1671': ('1650', 7002, -79019, -421166, 1),
      '1672': ('1650', 7005, -73584, -429092, 1),
      '1673': ('1670', 7002, 2200, -399958, 1),
      '1674': ('1670', 7005, -2480, -395923, 1),
      '1708': ('1742', 7003, -184344, -560807, 2),
    };
    final sites = {
      for (final id in [7001, 7002, 7003, 7004, 7005])
        for (final n in map.workerNodesForResource('item:$id')) n.id,
    };
    expect(sites, unorderedEquals(expected.keys));
    for (final entry in expected.entries) {
      final node = map.workerNodesById[entry.key]!;
      final (parent, grain, x, z, cp) = entry.value;
      expect(node.parentId, parent, reason: node.id);
      expect(node.siteName, map.workerNodesById[parent]!.name);
      expect(node.outputs.map((out) => out.gameItemId), [
        grain,
        if (node.id == '1205') ...[7009, 7014],
        1024,
      ]);
      expect(node.contributionPoints, cp);
      expect(node.location.x, closeTo(x, 0.51));
      expect(node.location.z, closeTo(z, 0.51));
    }
  });

  test(
    'entire network is reciprocal, all work sites resolve to PC parents and routes',
    () {
      final routes = const BdoProductionNodePathCostService().calculateAll(
        data: map,
      );
      final pins = <BdoWorldPoint, String>{};
      final canonical = <String>[];
      expect(map.workerNodes, hasLength(rows.length));
      for (final (i, n) in map.workerNodes.indexed) {
        final old = BdoWorkerNode.fromJson(rows[i]);
        expect(n.id, old.id);
        expect(n.contributionPoints, old.contributionPoints);
        expect(n.resourceIds, orderedEquals(old.resourceIds));
        expect(n.linkIds.toSet(), hasLength(n.linkIds.length));
        for (final link in n.linkIds) {
          expect(
            map.workerNodesById[link]!.linkIds,
            contains(n.id),
            reason: n.id,
          );
        }
        if (!n.isResourceNode) continue;
        canonical.add('${n.id}=${n.parentId}');
        expect(n.linkIds, [n.parentId]);
        expect(n.location, isNot(map.workerNodesById[n.parentId]!.location));
        expect(pins[n.location], isNull, reason: n.id);
        pins[n.location] = n.id;
        expect(
          map.favoriteEntriesByKey['map:workerNode:${n.id}']!.location,
          n.location,
        );
        final path = routes[n.id]!.minimumTotalPath!.orderedNodeIds;
        expect(path[path.length - 2], n.parentId, reason: n.id);
      }
      canonical.sort();
      expect(pins, hasLength(366));
      // Independently calculated from the native graph in worker-sites.mjs.
      expect(
        sha256.convert(utf8.encode(canonical.join(','))).toString(),
        '1405113e74c295da4729e21b2c195c2273a9f659ada0f11bb61db38ed977a62d',
      );
      expect(jsonEncode(rows), original);
    },
  );

  test(
    'paired sites, overlapping mines and distant cabin pins retain distinct places',
    () {
      const sites = {
        '206': ('66', -107873, 95063),
        '207': ('72', -209683, 89042),
        '208': ('72', -203731, 90493),
        '209': ('63', -263248, 108841),
        '1640': ('1629', -588298, -376774),
        '1641': ('1628', -577230, -433172),
        '1803': ('1786', -1244770, 1181790),
        '1816': ('1793', -1082560, 1195180),
        '1813': ('1792', -1070500, 1124060),
        '1815': ('1793', -1085110, 1201270),
        '1896': ('1878', -1504620, 1351700),
        '1897': ('1863', -1522290, 1233090),
        '2073': ('1334', 888207, 62269),
        '2074': ('1335', 824306, -20784),
        '2076': ('1393', 1156070, 8497),
        '2082': ('1310', 476258, -70748),
      };
      for (final entry in sites.entries) {
        final n = map.workerNodesById[entry.key]!;
        final (parent, x, z) = entry.value;
        expect(n.parentId, parent);
        expect(n.siteName, map.workerNodesById[parent]!.name);
        expect(n.location.x, closeTo(x, 0.51));
        expect(n.location.z, closeTo(z, 0.51));
      }
      expect(
        map.workerNodesById['1793']!.linkIds,
        containsAll(['1816', '1815']),
      );
    },
  );

  test('do not touch another version, or apply half of a changed pair', () {
    final revised = BdoResourceMapDataset.fromJson({
      ...source,
      'manifest': {
        ...source['manifest']! as Map<String, Object?>,
        'datasetVersion': 'other',
      },
    });
    final missing = BdoResourceMapDataset.fromJson({
      ...source,
      'workerNodes': [
        for (final row in rows)
          if (row['id'] == '1803') {...row, 'outputs': []} else row,
      ],
    });
    for (final (i, row) in rows.indexed) {
      final old = BdoWorkerNode.fromJson(row);
      expect(revised.workerNodes[i].location, old.location);
      expect(revised.workerNodes[i].linkIds, old.linkIds);
      if (const {'1803', '1816'}.contains(old.id)) {
        expect(missing.workerNodes[i].parentId, old.parentId);
        expect(missing.workerNodes[i].location, old.location);
        expect(
          missing.workerNodesById[old.parentId]!.linkIds,
          contains(old.id),
        );
      }
    }
    expect(missing.workerNodesById['1813']!.parentId, '1792');
  });
}
