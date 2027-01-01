part of 'models.dart';

// The desktop host supplies the original artwork for the four crops missing
// from the standalone Gathering bundle. Keep the two catalogues in sync.
const _includeGukbapFields = true;
const _fieldCrops = {
  820104: 'Goosefoot Leaf',
  820117: 'Rice',
  820120: 'Napa Cabbage',
  820123: 'Radish',
  5532: 'Bracken',
};

String _cropIcon(int id) => id == 5532
    ? 'assets/icons/items/5532.webp'
    : 'host-item:${_fieldCrops[id]}';

Iterable<Map<String, dynamic>> _reviewedItems(
  List<Map<String, dynamic>> base,
) sync* {
  yield* base;
  if (!_includeGukbapFields) return;
  for (final crop in _fieldCrops.entries) {
    if (base.any((row) => textOf(row, 'id') == '${crop.key}')) continue;
    yield {'id': crop.key, 'name': crop.value, 'icon': _cropIcon(crop.key)};
  }
}

// Public creator links only. Titles describe the scope of the footage,
// especially for older or alternative routes. They never supply coordinates.
typedef _Clip = ({
  String id,
  String author,
  String date,
  String title,
  int start,
});
_Clip _clip(
  String id,
  String author,
  String date,
  String title, [
  int start = 0,
]) => (id: id, author: author, date: date, title: title, start: start);

List<_Clip> _clips(String id) => switch (id) {
  'goosefoot-myeonggyun' || 'goosefoot-shimnidae' => [
    _clip(
      'TIJ_yMbEpMQ',
      'ShadoSabre',
      '2024-11-30',
      'Goosefoot Leaf locations',
    ),
    _clip(
      'RRwwJj6Iy6Y',
      'Quendya',
      '2026-12-26',
      'Gathering Goosefoot Leaf',
      272,
    ),
  ],
  'byeot-cabbage' || 'byeot-radish' || 'godu-rice' => [
    _clip(
      'HTE0td84FDA',
      'Teddy Twighlite',
      '2023-06-21',
      'Gathering for Byeot County Gukbap',
    ),
    if (id == 'godu-rice')
      _clip(
        'RRwwJj6Iy6Y',
        'Quendya',
        '2026-12-26',
        'Preparing Cooked Rice',
        215,
      ),
  ],
  'bracken-yeowoo' => [
    _clip(
      '4he6mbdCAew',
      'Kali Gold',
      '2022-09-04',
      'Bracken · Alternative location',
    ),
    _clip(
      'ZUjZPp864to',
      'Teddy Twighlite',
      '2022-04-30',
      'Bracken · Alternative route',
    ),
  ],
  'imp-cave-wolves' => [
    _clip(
      'KaA-IljKdLQ',
      'Human Being',
      '2023-10-18',
      'Imp Cave · Wolf Meat',
      18,
    ),
  ],
  'behr-deer' => [
    _clip('T_Ri8L3feho', 'PuteraGaming', '2023-03-15', 'Behr · Deer Meat'),
  ],
  'kamasylvia-wild-feather-wolves' => [
    _clip('MEb9DdXyH3g', 'Khur', '2019-10-12', 'Feather Wolf rotation'),
    _clip('qON4tkJ1xrY', 'Hinfrem', '2020-05-15', 'Hunting Feather Wolves'),
  ],
  'narcion-shadow-lion-hunting' => [
    _clip('18ajvVmMhVc', '지혜jinxan', '2026-08-29', 'Shadow Lion rotation', 170),
  ],
  'edania-rock-elephant-hunting' => [
    _clip('qFJMKEQkXRQ', '만두집아들', '2026-03-04', 'Rock Elephant · Korean', 308),
    _clip(
      'ZUNbWYWs9iw',
      'Moonbreaker',
      '2026-02-27',
      'Rock Elephant rotation',
      1525,
    ),
  ],
  'edania-cliffside-sheep-hunting' => [
    _clip(
      'qFJMKEQkXRQ',
      '만두집아들',
      '2026-03-04',
      'Cliffside Sheep · Korean',
      698,
    ),
  ],
  'edania-golden-leaf-hunting' => [
    _clip(
      'qFJMKEQkXRQ',
      '만두집아들',
      '2026-03-04',
      'Golden Leaf Snake · Korean',
      991,
    ),
  ],
  'edania-coral-crab-hunting' => [
    _clip('qFJMKEQkXRQ', '만두집아들', '2026-03-04', 'Coral crab · Korean', 1304),
  ],
  'edania-sensitive-coral-crab' => [
    _clip(
      'yZKGWxBDrQ8',
      'Jonlaw',
      '2026-12-11',
      'Sniper hunting · Coral Stoneback Crab',
    ),
  ],
  'valencia-female-elephant' => [
    _clip(
      'jKHaWnjH_r0',
      'Djarta',
      '2019-09-07',
      'Ancado Coast · Elephant location',
      622,
    ),
  ],
  'ancado-lions' => [
    _clip(
      'jKHaWnjH_r0',
      'Djarta',
      '2019-09-07',
      'Ancado Coast · Lion location',
      622,
    ),
  ],
  'winter-wildlife' => [
    _clip(
      '9nFB8ev8uN0',
      'Teddy Twighlite',
      '2023-06-10',
      'Yak hunting · Sherekhan Iron Mine',
    ),
  ],
  'morning-light-truffles' => [
    _clip(
      'loEztyJylx4',
      'bunnygirl',
      '2026-07-23',
      'Morning Light · Truffle rotation',
    ),
  ],
  'ocean-blue-whale' => [
    _clip('4Dm8nGzbVUg', 'LP_Dispenser', '2024-07-12', 'Blue Whale hunting'),
  ],
  'coastal-shellfish' => [
    _clip(
      'iS6k3okucyQ',
      '만두집아들',
      '2025-02-05',
      'Clam gathering locations · Korean',
    ),
  ],
  'lakiaro-roots' => [
    _clip('mQBISffGUsk', 'MrRapolas', '2020-10-14', 'Lakiaro minigame', 133),
    _clip('-yGD9gBkfsc', 'Toef', '2019-06-25', 'Lakiaro · Manos Hoe basics'),
  ],
  'narcion-rawr-rawr' => [
    _clip(
      'SqCzPwXOfsY',
      'Narita MD Ch. - Narita MD TV',
      '2022-12-28',
      'Rawr-Rawr · Hunting footage',
    ),
  ],
  _ when id.startsWith('dairy-cow-') => [
    _clip(
      'LHbDR0tKjyk',
      'Lorekeeper Meerah',
      '2022-05-28',
      'Dairy farms and milking',
    ),
  ],
  _ => const [],
};

// These area anchors are recorded points from the same world data as the
// Resource Map. They are separate from worker nodes and the recipe NPCs.
Iterable<Map<String, dynamic>> _morningLightFields() sync* {
  const areas = [
    (
      'goosefoot-myeonggyun',
      820104,
      18511,
      'Myeonggyun Hall',
      'West of Myeonggyun Hall',
      -1401647.375,
      1395341.625,
    ),
    (
      'goosefoot-shimnidae',
      820104,
      18511,
      'Shimnidae Forest',
      'North of Shimnidae Forest',
      -1299119.75,
      1205918.375,
    ),
    (
      'bracken-yeowoo',
      5532,
      11936,
      'Yeowoo Pass',
      'Southeast of Yeowoo Pass',
      -1074007.5,
      1238185.375,
    ),
    (
      'byeot-cabbage',
      820120,
      18552,
      'Byeot County',
      'Southeast of Byeot County',
      -1025009.438,
      1300757.875,
    ),
    (
      'byeot-radish',
      820123,
      18554,
      'Byeot County',
      'East of Byeot County',
      -1021130.5,
      1302459.375,
    ),
    (
      'godu-rice',
      820117,
      18560,
      'Godu Village',
      'South of Godu Village',
      -1429451.0,
      1223834.0,
    ),
  ];
  for (final (index, area) in areas.indexed) {
    final (id, itemId, gatherable, node, direction, x, z) = area;
    final crop = _fieldCrops[itemId]!;
    final icon = _cropIcon(itemId);
    final source = 'https://bdocodex.com/us/gatherable/$gatherable/';
    yield {
      'id': id,
      'name': '$node · $crop',
      'nodeName': node,
      'region': 'Land of the Morning Light',
      'methodIds': ['hoe'],
      'priority': 210 + index,
      'worldX': x,
      'worldZ': z,
      'icon': icon,
      'summary': direction,
      'directions': [direction],
      'mapPrecision': 'community area',
      'mapNote': '$direction · BDO Codex community locations',
      'sourceUrls': [source],
      'materials': [
        {
          'itemId': itemId,
          'name': crop,
          'icon': icon,
          'methodIds': ['hoe'],
          'sourceUrls': [source],
        },
      ],
    };
  }
}

Iterable<Map<String, dynamic>> _reviewedGuides(
  List<Map<String, dynamic>> base,
) sync* {
  for (final row in [
    ...base,
    if (_includeGukbapFields) ..._morningLightFields(),
  ]) {
    final id = textOf(row, 'id');
    final clips = _clips(id);
    if (clips.isEmpty) {
      yield row;
      continue;
    }
    final media = objectList(row['media']);
    final sources = strings(row['sourceUrls']);
    for (final clip in clips) {
      final url = 'https://www.youtube.com/watch?v=${clip.id}';
      if (media.any((e) => textOf(e, 'url').contains(clip.id))) continue;
      if (!sources.contains(url)) sources.add(url);
      media.add({
        'type': 'video',
        'url': clip.start == 0 ? url : '$url&t=${clip.start}s',
        'sourceUrl': url,
        'author': clip.author,
        'publishedDate': clip.date,
        'title': clip.title,
        'methodIds': switch (id) {
          'imp-cave-wolves' || 'behr-deer' => ['butcher'],
          'valencia-female-elephant' => ['tanning'],
          _ => row['methodIds'],
        },
      });
    }
    yield {...row, 'media': media, 'sourceUrls': sources};
  }
}
