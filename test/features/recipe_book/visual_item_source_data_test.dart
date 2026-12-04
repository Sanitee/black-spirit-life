import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/features/recipe_book/mystic_beast_exchanges.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/visual_item_source_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'every reviewed exchange retains its exact identity, reward and artwork',
    () {
      final provenance =
          jsonDecode(File('docs/visual-item-sources.json').readAsStringSync())
              as Map;
      // Independently reviewed source inventory: 190 original + 14 Edania furniture,
      // plus two breaths. Each is a separate exchange, not a combined recipe.
      expect(mysticBeastExchanges, hasLength(206));
      expect(mysticBeastExchanges.map((r) => r.id).toSet(), hasLength(206));
      expect(mysticBeastExchanges.map((r) => r.name).toSet(), hasLength(206));
      final counts = <int, int>{};
      final reviewed = (provenance['exchanges'] as List).cast<Map>();
      for (final row in mysticBeastExchanges) {
        counts.update(row.outputCount, (n) => n + 1, ifAbsent: () => 1);
        expect(File(row.asset).existsSync(), isTrue, reason: row.name);
        final record = reviewed.singleWhere((entry) => entry['id'] == row.id);
        expect(
          [row.name, row.outputCount, row.grade, row.asset],
          [record['name'], record['amount'], record['grade'], record['asset']],
        );
      }
      expect(counts, {3: 107, 70: 2, 75: 48, 150: 49});
      expect(provenance, isNotEmpty);
      expect(
        mysticBeastExchanges
            .firstWhere((r) => r.name == 'Breath of Narcion')
            .outputCount,
        70,
      );
      expect(
        mysticBeastExchanges
            .firstWhere((r) => r.name == 'Stuffed Shadow Lion Head')
            .outputCount,
        3,
      );
      expect(
        mysticBeastExchanges
            .firstWhere((r) => r.name == 'Stuffed Boar Head')
            .outputCount,
        75,
      );
    },
  );

  test(
    'all listed parchment NPCs are actual recorded sellers at this price',
    () {
      final data =
          jsonDecode(
                File(
                  'packages/bdo_map_core/assets/data/resource_map.json',
                ).readAsStringSync(),
              )
              as Map;
      final listings = (data['vendorListings'] as List).cast<Map>();
      final vendors = (data['vendorNpcs'] as List).cast<Map>();
      expect(mysticalParchmentVendors, hasLength(9));
      for (final vendor in mysticalParchmentVendors) {
        final record = vendors.singleWhere((r) => r['id'] == vendor.id);
        expect(record['name'], vendor.name);
        final listing = listings.singleWhere(
          (r) =>
              r['itemId'].toString() == '820901' && r['vendorId'] == vendor.id,
        );
        expect(listing['priceSilver'], 10000000);
      }
      expect(
        mysticalParchmentVendors.singleWhere((v) => v.name == 'Talishia').town,
        'Grána',
      );
    },
  );

  test(
    'only reviewed active acquisition notes receive structured replacement',
    () {
      expect(
        visualItemSourceFor('Remnants of Mystic Beasts', [
          mysticBeastSourceNote,
        ]),
        VisualItemSource.mysticBeasts,
      );
      expect(
        visualItemSourceFor('Mystical Parchment', [
          mysticalParchmentSourceNote,
        ]),
        VisualItemSource.parchment,
      );
      expect(
        visualItemSourceFor('Mystical Parchment', ['My custom source']),
        isNull,
      );
      expect(
        visualItemSourceFor('Old Mystical Parchment', [
          mysticalParchmentSourceNote,
        ]),
        isNull,
      );
      expect(
        visualItemSourceFor('Remnants of Mystic Beasts', [
          mysticBeastSourceNote,
        ], archived: true),
        isNull,
      );
      expect(
        visualItemSourceFor('Remnants of Mystic Beasts', [
          mysticBeastSourceNote,
          'Additional restriction',
        ]),
        VisualItemSource.mysticBeasts,
      );
    },
  );
}
