import 'models.dart';

typedef SpotLootMatch = ({GameItem item, String methodId});

/// A query can contain a place and one drop, e.g. "Ancado blood".
/// Keep drops separate so unrelated names cannot combine into a false match.
class SpotSearch {
  SpotSearch(String query)
    : _words = _normalize(
        query,
      ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

  final List<String> _words;
  bool get isEmpty => _words.isEmpty;

  static String _normalize(String text) =>
      text.toLowerCase().replaceAll(RegExp("['’]"), '').replaceAll('á', 'a');

  bool matches(String name) => _words.every(_normalize(name).contains);
  bool matchesExactly(String name) =>
      !isEmpty && _normalize(name) == _words.join(' ');

  String location(Spot spot) =>
      '${spot.displayName} ${spot.nodeName} ${spot.name} ${spot.region}';

  bool matchesRoute(String place, Iterable<String> drops) {
    if (isEmpty) return true;
    final location = _normalize(place);
    final remaining = _words.where((term) => !location.contains(term)).toList();
    if (remaining.isEmpty) return true;
    return drops.any((name) => remaining.every(_normalize(name).contains));
  }

  SpotLootMatch? lootMatch(Catalog catalog, Spot spot, String method) {
    if (isEmpty) return null;
    final place = _normalize(location(spot));
    final remaining = _words.where((word) => !place.contains(word)).toList();
    final exact = _words.join(' ');
    SpotLootMatch? partial;
    for (final id in spot.methodIds) {
      if (method != 'all' && method != id) continue;
      for (final item in catalog.lootForSpot(spot, id)) {
        final name = _normalize(item.name);
        if (name == exact) return (item: item, methodId: id);
        if (remaining.isNotEmpty && remaining.every(name.contains)) {
          partial ??= (item: item, methodId: id);
        }
      }
    }
    return partial;
  }
}
