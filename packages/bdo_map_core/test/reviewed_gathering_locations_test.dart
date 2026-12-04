import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/reviewed_gathering_locations.dart';

void main() {
  test(
    'regeneration reapplies reviewed additions once without changing the graph',
    () {
      final file = File('tool/data/reviewed_gathering_locations.json');
      final current =
          jsonDecode(File('assets/data/resource_map.json').readAsStringSync())
              as Map<String, Object?>;
      final rebuilt = jsonDecode(jsonEncode(current)) as Map<String, Object?>;
      applyReviewedGatheringLocations(rebuilt, reviewFile: file);
      expect(rebuilt, current);
      applyReviewedGatheringLocations(rebuilt, reviewFile: file);
      expect(rebuilt, current);
    },
  );
}
