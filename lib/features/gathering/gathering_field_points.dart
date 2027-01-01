import 'package:bdo_gathering_companion/bdo_gathering_companion.dart';
import 'package:bdo_gathering_companion/domain/models.dart' show Spot;
import 'package:bdo_map_core/bdo_map_core.dart';

/// Match an actual material AND its local target. A shared drop alone can
/// point to unrelated animals, ordinary crabs for a sniper hunt, or any tree.
const _targets = {
  'goosefoot-myeonggyun': {'Goosefoot': 820104},
  'goosefoot-shimnidae': {'Goosefoot': 820104},
  'bracken-yeowoo': {'Bracken': 5532},
  'byeot-cabbage': {'Napa Cabbage': 820120},
  'byeot-radish': {'Radish': 820123},
  'godu-rice': {'Rice Stalk': 820117},
  'imp-cave-wolves': {'Wolf': 6014},
  'forest-seclusion-foxes': {'Fox': 6003},
  'sheep-mountain': {'Sheep': 6002},
  'behr-deer': {'Deer': 6001},
  'stonetail-bisons': {'Wild Cattle': 6006},
  'northwestern-lizards': {'Lizard': 6008},
  'gorgo-cobras': {'Snake': 6019},
  'tshira-snake-scorpion': {'Rock Scorpion': 7924, 'Stone Cobra': 7922},
  'valencia-female-elephant': {'Valencia Female Elephant': 6026},
  'morning-light-truffles': {'Truffle Mushroom · Morning Light': 5420},
  'orc-camp-maple': {'Maple Tree': 5002},
  'loopy-tree-sap': {'Loopy Tree': 5019},
  'snowfield-cedar': {'Snowfield Cedar Tree': 4721},
  'edania-caphras-trees': {'Spirit-laden Caphras Tree': 821259},
  'stillcoral-rusalka-mining': {'Coral Stoneback Crab': 821255},
};

/// Use the host's indexed world data. These are exact source coordinates
/// around the guide, never the positions of worker nodes or a fitted route.
Future<List<GatheringRecipePoint>> gatheringFieldPoints(
  Spot spot,
  Future<BdoResourceMapDataset> Function() load,
) async {
  final targets = _targets[spot.id];
  if (!spot.mapped || targets == null) return const [];
  final radius = switch (spot.id) {
    'goosefoot-myeonggyun' || 'godu-rice' => 12000,
    'goosefoot-shimnidae' => 5500,
    'bracken-yeowoo' => 8000,
    'byeot-cabbage' || 'byeot-radish' => 5000,
    _ => 35000,
  };
  final data = await load();
  final result = <GatheringRecipePoint>[];
  for (final entry in targets.entries) {
    if (!spot.materials.any((m) => m['itemId'] == entry.value)) continue;
    for (final point in data.gatheringPointsForResource(
      'item:${entry.value}',
    )) {
      if (point.target != entry.key) continue;
      final p = point.location;
      final x = p.x - spot.x!, z = p.z - spot.z!;
      if (x * x + z * z >= radius * radius) continue;
      final source = switch (point.verification) {
        BdoGatheringVerification.stale => 'Historical · SomethingLovely',
        BdoGatheringVerification.communityReported => 'Community · BDO Codex',
        _ => 'Resource Map',
      };
      result.add(
        GatheringRecipePoint(
          id: point.id,
          caption: spot.mapPrecision == 'community area'
              ? spot.summary
              : targets.length > 1
              ? point.target
              : point.verification == BdoGatheringVerification.stale
              ? 'Historical'
              : 'Community',
          label: '${point.target} · $source',
          x: p.x,
          z: p.z,
        ),
      );
    }
  }
  return result;
}
