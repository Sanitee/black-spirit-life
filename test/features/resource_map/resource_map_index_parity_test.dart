import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'concurrent worker lookups share one result until asset eviction',
    () async {
      const key = BdoWorkerEconomicsLoader.bundledAssetPath;
      rootBundle.evict(key);
      final (first, second) = await (
        BdoWorkerEconomicsLoader.loadBundled(),
        BdoWorkerEconomicsLoader.loadBundled(),
      ).wait;
      expect(second, same(first));
      expect(await BdoWorkerEconomicsLoader.loadBundled(), same(first));
      rootBundle.evict(key);
      final next = await BdoWorkerEconomicsLoader.loadBundled();
      expect(next, isNot(same(first)));
      expect(
        next.productionNodesById.keys,
        orderedEquals(first.productionNodesById.keys),
      );
    },
  );

  test(
    'every field source returns exactly the original point and spot order',
    () async {
      final map = await BdoResourceMapLoader.loadBundled();
      expect(map.fieldSources, isNotEmpty);
      expect(map.gatheringPoints, isNotEmpty);
      for (final source in map.fieldSources) {
        expect(
          map.gatheringPointsForFieldSource(source.id),
          orderedEquals(
            map.gatheringPoints.where(
              (point) => point.fieldSourceIds.contains(source.id),
            ),
          ),
          reason: source.id,
        );
        expect(
          map.gatheringSpotsForFieldSource(source.id),
          orderedEquals(
            map.gatheringSpots.where(
              (spot) => spot.fieldSourceIds.contains(source.id),
            ),
          ),
          reason: source.id,
        );
      }
      expect(map.gatheringPointsForFieldSource('unknown-source'), isEmpty);
      expect(map.gatheringSpotsForFieldSource('unknown-source'), isEmpty);
    },
  );

  test(
    'background loaders retain all town, worker and house IDs in order',
    () async {
      final (workers, lodging) = await (
        BdoWorkerEconomicsLoader.loadBundled(),
        LodgingDataLoader.loadBundled(),
      ).wait;
      final originalWorkers = await BdoWorkerEconomicsLoader.loadBundled(
        bundle: rootBundle,
      );
      final originalLodging = await LodgingDataLoader.loadBundled(
        bundle: rootBundle,
      );
      expect(
        workers.townsByNodeId.keys,
        orderedEquals(originalWorkers.townsByNodeId.keys),
      );
      expect(
        workers.productionNodesById.keys,
        orderedEquals(originalWorkers.productionNodesById.keys),
      );
      expect(
        lodging.townsByNodeId.keys,
        orderedEquals(originalLodging.townsByNodeId.keys),
      );
      expect(
        lodging.housesById.keys,
        orderedEquals(originalLodging.housesById.keys),
      );
    },
  );
}
