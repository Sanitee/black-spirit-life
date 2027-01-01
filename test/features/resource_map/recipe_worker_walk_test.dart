import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/features/resource_map/recipe_worker_walk.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_worker_fixture.dart';

BdoProductionNodePath _path(List<String> ids) => BdoProductionNodePath(
  rootNodeId: ids.first,
  targetNodeId: ids.last,
  orderedNodeIds: ids,
  edges: [
    for (var i = 1; i < ids.length; ++i)
      BdoProductionNodePathEdge(fromNodeId: ids[i - 1], toNodeId: ids[i]),
  ],
  totalContributionPoints: 0,
  incrementalContributionPoints: 0,
  retainedNodeIds: const [],
  connectNodeIds: const [],
);

double _length(Iterable<BdoWorkerNode> nodes) {
  BdoMapPoint? previous;
  var result = 0.0;
  for (final node in nodes) {
    final point = node.location.mapPoint;
    result += previous?.distanceTo(point) ?? 0;
    previous = point;
  }
  return result;
}

void main() {
  test('Toscani corn follows the farm, never the previously checked crop', () {
    final paths = [
      _path(['1', '21', '45', '171']),
      _path(['1', '21', '45', '172']),
    ];
    final plan = BdoRecipeWorkerPlan(
      budget: 550,
      demands: const [],
      paths: {for (final p in paths) p.targetNodeId: p},
      rates: const {},
      costs: const {'21': 1, '45': 1, '171': 1, '172': 1},
    );
    final invested = {'21', '45', '171'};
    final network = plan.networkFor(
      paths,
      stopAt: '172',
      investedNodeIds: invested,
    );
    final guide = network.investmentGuide!;
    expect(guide.nodeStatus('21'), BdoInvestmentStatus.invested);
    expect(guide.nodeStatus('172'), BdoInvestmentStatus.current);
    expect(network.selectedProductionNodeIds, ['172']);
    expect(network.selectedNodeIds, isNot(contains('171')));
    final edges = network.changeSet.edges;
    expect(edges.map(guide.edgeStatus), [
      BdoInvestmentStatus.invested,
      BdoInvestmentStatus.invested,
      BdoInvestmentStatus.current,
    ]);
    // The undirected edge is stored in lexical order, opposite to travel.
    expect(edges.last.firstNodeId, '172');
    expect(edges.last.secondNodeId, '45');
    expect(
      guide.edgeStatus(
        const BdoNodeNetworkEdgeChange(
          firstNodeId: '171',
          secondNodeId: '172',
          kind: BdoNodeNetworkChangeKind.connect,
        ),
      ),
      BdoInvestmentStatus.pending,
    );
    invested.add('172');
    expect(guide.nodeStatus('172'), BdoInvestmentStatus.current);
    expect(plan.network.investmentGuide, isNull);
    expect(plan.spent, 4);
    final skipped = plan.networkFor(
      paths,
      stopAt: '172',
      investedNodeIds: const {},
    );
    expect(skipped.changeSet.edges.map(skipped.investmentGuide!.edgeStatus), [
      BdoInvestmentStatus.pending,
      BdoInvestmentStatus.pending,
      BdoInvestmentStatus.current,
    ]);
  });

  test('filtering crossing routes uses the selected route direction', () {
    final left = _path(['townA', 'road', 'junction', 'siteA']);
    final right = _path(['townB', 'junction', 'road', 'siteB']);
    final plan = BdoRecipeWorkerPlan(
      budget: 20,
      demands: const [],
      paths: {'siteA': left, 'siteB': right},
      rates: const {},
      costs: const {},
    );
    for (final path in [left, right]) {
      final network = plan.networkFor(
        [path],
        stopAt: 'junction',
        investedNodeIds: {'road'},
      );
      final guide = network.investmentGuide!;
      final active = network.changeSet.edges.singleWhere(
        (e) => guide.edgeStatus(e) == BdoInvestmentStatus.current,
      );
      expect(
        {active.firstNodeId, active.secondNodeId},
        {'junction', path == left ? 'road' : 'townB'},
      );
      expect(network.selectedNodeIds, isNot(contains(path.targetNodeId)));
    }
    expect(
      plan
          .networkFor([right], stopAt: 'siteA', investedNodeIds: const {})
          .investmentGuide,
      isNull,
    );
  });

  test(
    'empty and partial paths skip missing nodes and never list town roots',
    () {
      final data = workerMap();
      expect(orderedWorkerWalk(data, []), isEmpty);
      expect(
        orderedWorkerWalk(data, [
          _path(['root', 'absent']),
        ]),
        isEmpty,
      );
      final walk = orderedWorkerWalk(data, [
        _path(['root', 'bridge', 'missing', 'A0']),
        _path(['root', 'bridge', 'B0']),
        _path(['root', 'bridge', 'A0']),
      ]);
      expect(walk.map((n) => n.id), ['bridge', 'A0', 'B0']);
    },
  );

  test(
    'shared branches respect both parents and remain stable on distance ties',
    () {
      final data = workerMap();
      final paths = [
        _path(['root', 'B0', 'bridge', 'B3']),
        _path(['root', 'A0', 'bridge', 'A3']),
      ];
      for (final order in [paths, paths.reversed]) {
        final walk = orderedWorkerWalk(data, order);
        expect(walk.map((n) => n.id), ['A0', 'B0', 'bridge', 'A3', 'B3']);
      }
    },
  );

  test('crossing saved paths stay reachable even with opposite directions', () {
    final data = workerMap();
    final walk = orderedWorkerWalk(data, [
      _path(['root', 'bridge', 'A0', 'B1']),
      _path(['B5', 'A0', 'bridge', 'A1']),
    ]);
    expect(walk.first.id, 'bridge');
    expect(
      walk.map((n) => n.id),
      unorderedEquals(['bridge', 'A0', 'B1', 'A1']),
    );
    expect(
      walk.indexWhere((n) => n.id == 'A0'),
      lessThan(walk.indexWhere((n) => n.id == 'B1')),
    );
  });

  group('bundled worker map', () {
    final data = BdoResourceMapDataset.fromJson(
      jsonDecode(
        File(
          'packages/bdo_map_core/assets/data/resource_map.json',
        ).readAsStringSync(),
      ),
    );
    final paths = const BdoProductionNodePathCostService().calculateAll(
      data: data,
    );

    test('mixed crops and twin plots have distinct labels, even filtered', () {
      final labels = {
        '131': 'Potato',
        '171': 'Corn · West',
        '172': 'Corn · East',
        '1671': 'Barley',
        '1672': 'Corn',
        '1673': 'Barley',
        '1674': 'Corn',
        '1826': 'Rice',
        '1827': 'Napa Cabbage',
        '1828': 'Radish',
      };
      for (final entry in labels.entries) {
        final plot = workerFarmPlot(data, data.workerNodesById[entry.key]!)!;
        expect(plot.item, entry.value.split(' · ').first);
        expect(plot.label, entry.value);
      }
      for (final id in ['21', '1071', '1072']) {
        expect(workerFarmPlot(data, data.workerNodesById[id]!), isNull);
      }
      final titles = <String>{};
      for (final n in data.workerNodes.where(
        (n) => n.nodeType == 'Farm' && n.isProductionNode,
      )) {
        final plot = workerFarmPlot(data, n);
        expect(plot, isNotNull, reason: n.name);
        expect(
          titles.add('${n.parentId}/${plot!.label}'),
          isTrue,
          reason: n.name,
        );
      }
    });

    test(
      'Velia farms stay together before Port Epheria and its offshore sites',
      () {
        final routes = [
          for (final id in ['1072', '132', '1071', '151', '1073', '135', '131'])
            paths[id]!.minimumTotalPath!,
        ];
        final walk = orderedWorkerWalk(data, routes);
        final ids = walk.map((n) => n.id).toList();
        expect(ids, isNot(contains('1')));
        expect(ids, isNot(contains('604')));
        expect(ids, containsAllInOrder(['21', '131']));
        expect(ids, containsAllInOrder(['21', '132']));
        expect(
          ids.indexOf('21') + 1,
          anyOf(ids.indexOf('131'), ids.indexOf('132')),
        );
        expect((ids.indexOf('131') - ids.indexOf('132')).abs(), 1);
        expect(
          walk.where((n) => n.isProductionNode).take(4).map((n) => n.id),
          unorderedEquals(['131', '132', '135', '151']),
        );
      },
    );

    test(
      'whole map covers every shared connection and production site in order',
      () {
        final routes = paths.values
            .map((p) => p.minimumTotalPath)
            .nonNulls
            .toList();
        final walk = orderedWorkerWalk(data, routes);
        final ids = walk.map((n) => n.id).toList();
        final roots = routes.map((p) => p.rootNodeId).toSet();
        final before = routes.toList()
          ..sort((a, b) {
            final root = data.workerNodesById[a.rootNodeId]!.name.compareTo(
              data.workerNodesById[b.rootNodeId]!.name,
            );
            return root != 0 ? root : a.targetNodeId.compareTo(b.targetNodeId);
          });
        final expected = <String>{
          for (final path in before)
            for (final id in path.orderedNodeIds)
              if (!roots.contains(id)) id,
        };
        expect(ids, unorderedEquals(expected));
        expect(orderedWorkerWalk(data, routes.reversed).map((n) => n.id), ids);
        for (final path in routes) {
          expect(
            ids,
            containsAllInOrder(
              path.orderedNodeIds.where((id) => !roots.contains(id)),
            ),
          );
        }
        final previousLength = _length(
          expected.map((id) => data.workerNodesById[id]!),
        );
        expect(_length(walk), lessThan(previousLength));
      },
    );
  });
}
