import 'package:flutter/foundation.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  BdoWorkerNode node(
    String id,
    int cp,
    List<String> links, [
    List<String> outputs = const [],
  ]) => BdoWorkerNode(
    id: id,
    name: id,
    region: 'Test',
    nodeType: cp == 0
        ? 'Town'
        : outputs.isEmpty
        ? 'Connection'
        : 'Farming',
    contributionPoints: cp,
    linkIds: links,
    location: const BdoWorldPoint(0, 0),
    isResourceNode: outputs.isNotEmpty,
    isProductionNode: outputs.isNotEmpty,
    outputs: [
      for (final name in outputs)
        BdoNodeOutput(name: name, resourceId: name, isPrimary: true),
    ],
  );
  final nodes = [
    node('a', 0, ['road']),
    node('b', 0, ['long']),
    node('road', 2, ['first', 'second']),
    node('long', 5, ['third', 'first']),
    node('first', 1, [], ['crop', 'fruit']),
    node('second', 2, [], ['crop']),
    node('third', 1, [], ['crop']),
    node('unlinked', 1, [], ['crop']),
  ];
  MaterialRoutePreview preview(
    Map<String, int> counts, {
    List<String> order = const [],
    Set<String> current = const {},
    Set<String>? towns,
    Map<String, Set<String>> allowed = const {},
  }) => MaterialRoutePreview.calculate((
    nodes: nodes,
    order: order,
    eligibleTowns: allowed,
    request: BdoNodeNetworkRequest(
      contributionPointBudget: 10,
      desiredResourceNodeCounts: counts,
      currentNodeIds: current,
      rootNodeIds: towns,
    ),
  ));

  test(
    'each + delivers the quoted next site and pays for the shared road once',
    () {
      final one = preview({'crop': 1});
      final two = preview({'crop': 2});
      final all = preview({'crop': 3});
      expect(one.paths['crop']!.single.orderedNodeIds, ['a', 'road', 'first']);
      expect(one.next['crop']!.targetNodeId, 'second');
      expect(one.next['crop']!.incrementalContributionPoints, 2);
      expect(
        two.paths['crop']!.last.orderedNodeIds,
        one.next['crop']!.orderedNodeIds,
      );
      expect(two.plan.totalContributionPoints, 5);
      expect(two.plan.changeSet.edges, hasLength(3));
      expect(two.next['crop']!.rootNodeId, 'b');
      expect(all.plan.totalContributionPoints, 11);
      expect(all.plan.isWithinBudget, isFalse);
      expect(all.next, isEmpty);
      expect(all.plan.selectedNodeIds, isNot(contains('unlinked')));
    },
  );

  test(
    'already active roads can change which town wins, even with no worker on the site',
    () {
      final result = preview({'crop': 1}, current: {'long'});
      expect(result.paths['crop']!.single.rootNodeId, 'b');
      expect(result.plan.changeSet.connectContributionPoints, 1);
      expect(result.plan.currentContributionPoints, 5);
      expect(result.plan.totalContributionPoints, 6);
      expect(result.plan.changeSet.disconnectNodeIds, isEmpty);
    },
  );

  test(
    'shared outputs count the site once and interleaved requests retain their order',
    () {
      final result = preview(
        {'crop': 2, 'fruit': 1},
        order: ['fruit', 'crop', 'crop'],
      );
      expect(result.paths['fruit']!.single.incrementalContributionPoints, 3);
      expect(result.paths['crop']!.first.incrementalContributionPoints, 0);
      expect(result.plan.totalContributionPoints, 5);
      expect(result.plan.selectedProductionNodeIds, hasLength(2));
      expect(result.plan.changeSet.edges, hasLength(3));
    },
  );

  test(
    'use only selected worker towns and fall back when a nearer town cannot staff a site',
    () {
      expect(
        preview({'fruit': 1}, towns: {'b'}).paths['fruit']!.single.rootNodeId,
        'b',
      );
      expect(
        preview(
          {'fruit': 1},
          allowed: {
            'first': {'b'},
          },
        ).paths['fruit']!.single.rootNodeId,
        'b',
      );
      final unreachable = preview(
        {'fruit': 1},
        towns: {'a'},
        allowed: {
          'first': {'b'},
        },
      );
      expect(unreachable.paths['fruit'], isEmpty);
      expect(unreachable.next, isEmpty);
      expect(preview({'crop': 1}, towns: {}).plan.selectedNodeIds, isEmpty);
    },
  );

  test('bundled materials always add a cheapest available town path', () async {
    final map = await BdoResourceMapLoader.loadBundled();
    final data = await BdoWorkerEconomicsLoader.loadBundled();
    final towns = data.verifiedFreeNetworkRootNodeIds(map);
    final nodes = map.workerNodesById;
    final links = {for (final id in nodes.keys) id: <String>{}};
    final byMaterial = <String, Set<String>>{};
    final eligible = <String, Set<String>>{};
    for (final node in nodes.values) {
      for (final neighbor in node.linkIds.where(nodes.containsKey)) {
        links[node.id]!.add(neighbor);
        links[neighbor]!.add(node.id);
      }
      if (!node.isResourceNode || !node.isProductionNode) continue;
      if (data.productionNodesById.containsKey(node.id)) {
        eligible[node.id] = data.eligibleWorkerTownNodeIds(
          productionNodeId: node.id,
          connectedNodeIds: towns,
        );
      }
      for (final output in node.outputs) {
        (byMaterial[output.resourceId] ??= {}).add(node.id);
      }
    }

    // Check the forward planner independently. Search backwards from each
    // remaining production site, stopping once no cheaper road is possible.
    int? cheapest(Set<String> remaining, Set<String> paid) {
      int? best;
      for (final site in remaining) {
        final allowed = eligible[site] ?? towns;
        if (allowed.isEmpty) continue;
        final cost = {
          site: paid.contains(site) ? 0 : nodes[site]!.contributionPoints,
        };
        final pending = [site];
        while (pending.isNotEmpty) {
          final id = pending.removeLast();
          final cp = cost[id]!;
          if (best != null && cp >= best) continue;
          if (allowed.contains(id)) {
            best = cp;
            continue;
          }
          for (final neighbor in links[id]!) {
            final node = nodes[neighbor]!;
            if (node.isProductionNode) continue;
            final next =
                cp + (paid.contains(neighbor) ? 0 : node.contributionPoints);
            if (cost[neighbor] == null || next < cost[neighbor]!) {
              pending.add(neighbor);
              cost[neighbor] = next;
            }
          }
        }
      }
      return best;
    }

    var checked = 0;
    final covered = <String>{};
    for (final entry in byMaterial.entries) {
      final id = entry.key;
      final remaining = {...entry.value};
      final result = MaterialRoutePreview.calculate((
        nodes: map.workerNodes,
        request: BdoNodeNetworkRequest(
          contributionPointBudget: 600,
          desiredResourceNodeCounts: {id: remaining.length},
          rootNodeIds: towns,
        ),
        order: const <String>[],
        eligibleTowns: eligible,
      ));
      final paid = <String>{};
      var total = 0;
      for (final path in result.paths[id]!) {
        final site = path.targetNodeId;
        expect(
          path.incrementalContributionPoints,
          cheapest(remaining, paid),
          reason: '$id to $site',
        );
        expect(remaining.remove(site), isTrue);
        expect(eligible[site] ?? towns, contains(path.rootNodeId));
        for (final edge in path.edges) {
          expect(links[edge.fromNodeId], contains(edge.toNodeId));
        }
        for (final step in path.orderedNodeIds) {
          if (paid.add(step)) total += nodes[step]!.contributionPoints;
        }
        covered.add(site);
        checked++;
      }
      expect(
        cheapest(remaining, paid),
        isNull,
        reason: 'Missing sites for $id',
      );
      expect(result.plan.totalContributionPoints, total);
    }
    expect(checked, greaterThan(0));
    expect(
      covered,
      byMaterial.values
          .expand((ids) => ids)
          .where((id) => links[id]!.isNotEmpty)
          .toSet(),
      reason:
          'Every linked production site in this catalog has a worker route.',
    );
    debugPrint(
      'Checked $checked connections across ${byMaterial.length} materials and ${covered.length} distinct worker sites, using ${towns.length} towns.',
    );
  });
}
