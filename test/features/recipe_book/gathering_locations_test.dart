import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/plain_item_information.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/reviewed_gathering_locations.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'recorded gathering points enable the shared lookup across families',
    () async {
      final dataset = await BdoResourceMapLoader.loadBundled();
      for (final name in [
        'Goosefoot Leaf',
        'Amanita Mushroom',
        'Big Amanita Mushroom',
        'Perilla',
        'Snowfield Cedar Sap',
        'Cabbage',
        'Tomato',
        'Bat Blood',
      ]) {
        final result = resolvePlannerMapLookupAvailability(dataset, name);
        expect(result.hasManualGathering, isTrue, reason: name);
        expect(result.manualLocationCount, greaterThan(0), reason: name);
      }
      final goosefoot = resolvePlannerMapLookupAvailability(
        dataset,
        'Goosefoot Leaf',
      );
      expect(goosefoot.manualResourceId, 'item:820104');
      expect(goosefoot.hasWorkerNodes, isFalse);
      // Breeding/harvesting a farming grade is not direct wild gathering.
      expect(
        resolvePlannerMapLookupAvailability(
          dataset,
          'Special Tomato',
        ).hasManualGathering,
        isFalse,
      );
    },
  );

  test(
    'the complete coral source and tree distinction survive item formatting',
    () {
      List<String> notes(String name, String id, String source) =>
          withPlainItemInformation(
            RecipeBookItemInfo(
              title: name,
              kind: 'Material',
              summary: '',
              acquisitionNotes: [if (source.isNotEmpty) source],
            ),
            itemId: id,
          ).acquisitionNotes;
      for (final source in [
        'Gather after defeating Coral Stoneback Crabs in Edania.',
        '',
      ]) {
        final result = notes("Rusalka's Coral", '821255', source).join(' ');
        expect(result, contains('Sensitive Coral Stoneback Crab'));
        expect(result, contains('sniper hunting'));
      }
      expect(
        notes(
          'Caphras Tree Sap',
          '5025',
          'Collect it from Caphras Tree.',
        ).join(' '),
        contains('Spirit-laden'),
      );
      expect(
        notes(
          'Caphras Essence',
          '821259',
          'Obtain it at a low chance by lumbering Caphras Trees or collecting their sap.',
        ).join(' '),
        contains('Spirit-laden'),
      );
    },
  );

  test('location wording is idempotent and preserves custom instructions', () {
    for (final entry in reviewedGatheringLocations.entries) {
      final row = entry.value;
      for (final name in row.names) {
        const custom = 'My own route: wait until night; use 2 tools.';
        final info = RecipeBookItemInfo(
          title: name,
          kind: 'Material',
          summary: '',
          acquisitionNotes: [...row.replacements.keys, custom],
        );
        final once = withPlainItemInformation(info, itemId: '${entry.key}');
        expect(once.acquisitionNotes, contains(custom), reason: name);
        expect(
          once.acquisitionNotes.toSet().length,
          once.acquisitionNotes.length,
          reason: name,
        );
        expect(
          withPlainItemInformation(
            once,
            itemId: '${entry.key}',
          ).acquisitionNotes,
          once.acquisitionNotes,
          reason: name,
        );
      }
    }
  });

  test(
    'same names or IDs alone cannot transfer a location to a custom item',
    () {
      const old = 'Gathered from Goosefoot with bare hands.';
      for (final pair in [
        ('Custom leaf', '820104'),
        ('Goosefoot Leaf', '999999'),
      ]) {
        final info = RecipeBookItemInfo(
          title: pair.$1,
          kind: 'Material',
          summary: '',
          acquisitionNotes: [old],
        );
        final result = withPlainItemInformation(info, itemId: pair.$2);
        expect(result.acquisitionNotes, contains(old));
        expect(
          result.acquisitionNotes.any((s) => s.contains('Dalbeol')),
          isFalse,
        );
      }
    },
  );

  test(
    'seed directions remain seed directions; no new market or yield facts',
    () {
      final seed = reviewedGatheringLocations[7345]!;
      expect(
        seed.replacements.values.every((s) => s.startsWith('Starter seeds')),
        isTrue,
      );
      for (final row in reviewedGatheringLocations.values) {
        expect(
          row.replacements.keys.any((s) => s.startsWith('Central Market')),
          isFalse,
        );
        expect(
          row.replacements.values.any((s) => s.contains('unverified')),
          isFalse,
        );
      }
    },
  );

  test(
    'map additions have unique IDs, bounded samples and exact source links',
    () {
      final review =
          jsonDecode(
                File(
                  'packages/bdo_map_core/tool/data/reviewed_gathering_locations.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      final additions = review['map'] as Map<String, Object?>;
      final map =
          jsonDecode(
                File(
                  'packages/bdo_map_core/assets/data/resource_map.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      for (final key in ['resources', 'fieldSources', 'gatheringPoints']) {
        final rows = (map[key] as List).cast<Map<String, Object?>>();
        expect(
          rows.map((r) => r['id']).toSet().length,
          rows.length,
          reason: key,
        );
      }
      final provenance = {
        for (final p
            in (additions['provenance'] as List).cast<Map<String, Object?>>())
          p['id']: p,
      };
      final counts = <String, int>{};
      for (final point
          in (additions['gatheringPoints'] as List)
              .cast<Map<String, Object?>>()) {
        final source = provenance[point['provenanceId']];
        expect(source, isNotNull);
        expect(source!['url'], startsWith('https://bdocodex.com/us/'));
        expect(point['verification'], 'communityReported');
        counts.update(
          point['provenanceId'] as String,
          (v) => v + 1,
          ifAbsent: () => 1,
        );
      }
      expect(counts.values.every((n) => n <= 64), isTrue);
    },
  );
}
