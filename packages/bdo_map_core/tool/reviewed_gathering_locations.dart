import 'dart:convert';
import 'dart:io';

/// Reapply the reviewed, factual location additions when rebuilding the map.
/// This never replaces existing spawn coordinates, worker nodes or vendors.
void applyReviewedGatheringLocations(
  Map<String, Object?> map, {
  File? reviewFile,
}) {
  final source =
      reviewFile ??
      File.fromUri(
        Platform.script.resolve('data/reviewed_gathering_locations.json'),
      );
  final review = jsonDecode(source.readAsStringSync()) as Map;
  final additions = review['map'] as Map;
  for (final key in ['resources', 'fieldSources', 'gatheringPoints']) {
    final rows = map[key] as List;
    final positions = <String, int>{
      for (var i = 0; i < rows.length; i++) rows[i]['id'] as String: i,
    };
    for (final raw in additions[key] as List) {
      final row = Map<String, Object?>.from(raw as Map);
      final index = positions[row['id']];
      if (index == null) {
        positions[row['id'] as String] = rows.length;
        rows.add(row);
      } else if (key == 'resources') {
        final original = Map<String, Object?>.from(rows[index] as Map);
        original['acquisitionModes'] = <Object?>{
          ...original['acquisitionModes'] as List,
          'fieldGathering',
        }.toList();
        rows[index] = original;
      }
    }
  }
  final manifest = map['manifest'] as Map;
  final provenance = manifest['provenance'] as List;
  final ids = {for (final p in provenance) p['id']};
  for (final p in additions['provenance'] as List) {
    if (ids.add(p['id'])) provenance.add(p);
  }
  manifest['datasetVersion'] = '2026.11.14-reviewed-gathering-locations';
  manifest['generatedAt'] = '2026-11-14T12:00:00Z';
}
