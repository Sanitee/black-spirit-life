import 'dart:convert';
import 'dart:io';

DateTime imperialFixtureTime() => DateTime.utc(2026, 12, 20, 18);

/// Replay the original offline delivery cases through the real regional reader.
/// The clock is the test repository's. No user files or network are needed.
Future<Directory> seedImperialPrices(Directory root, DateTime now) async {
  final books =
      jsonDecode(await File('assets/data/trial-books.json').readAsString())
          as Map;
  final menu =
      jsonDecode(await File('assets/data/imperial-preview.json').readAsString())
          as List;
  for (final item in menu.cast<Map>()) {
    final id = item['id'].toString();
    final book = books[id] as List?;
    // Both ingredients and dishes now read the same book. A menu entry
    // can lack listings even for a stocked ingredient such as Makgeolli.
    books[id] = [
      book?[0] ?? item['levels'],
      book?[1] ?? const [],
      item['sales'],
    ];
  }
  final stamp = now.toUtc().millisecondsSinceEpoch;
  final today = stamp ~/ Duration.millisecondsPerDay;
  final items = <String, List>{};
  final totals = <String, Map<String, int>>{};
  for (final entry in books.cast<String, List>().entries) {
    final levels = <int, List<int>>{};
    for (final side in [0, 1]) {
      for (final level in (entry.value[side] as List).cast<List>()) {
        final price = level[0] as int;
        (levels[price] ??= [price, 0, 0])[side + 1] = level[1] as int;
      }
    }
    items[entry.key] = [
      stamp,
      levels.keys.firstOrNull ?? 1,
      levels.values.toList(),
    ];
    if (entry.value[2] case final int sales) {
      totals[entry.key] = {
        for (var day = today - 8; day < today; day++)
          '$day': day == today - 1 ? sales : 0,
      };
    }
  }
  final directory = Directory('${root.path}/market-snapshots');
  await directory.create(recursive: true);
  final file = File('${directory.path}/eu.json.gz');
  await file.writeAsBytes(
    gzip.encode(
      utf8.encode(
        jsonEncode({
          'version': 1,
          'region': 'eu',
          'items': items,
          'totals': totals,
        }),
      ),
    ),
  );
  await file.setLastModified(now.subtract(const Duration(seconds: 1)));
  return directory;
}
