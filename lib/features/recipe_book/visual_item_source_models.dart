/// Reviewed exchange inputs. Provenance is kept in docs/visual-item-sources.json.
class VisualExchangeItem {
  const VisualExchangeItem({
    required this.id,
    required this.name,
    required this.outputCount,
    required this.grade,
    required this.asset,
  });
  final int id;
  final String name;
  final int outputCount;
  final int grade;
  final String asset;
}

class VisualItemVendor {
  const VisualItemVendor(this.id, this.name, this.town, this.region);
  final String id;
  final String name;
  final String town;
  final String region;
}

const mysticalParchmentVendors = [
  VisualItemVendor('npc:40005:1:location:0', 'Sealus', 'Velia', 'Balenos'),
  VisualItemVendor('npc:41024:1:location:0', 'Lebyos', 'Heidel', 'Serendia'),
  VisualItemVendor('npc:42012:1:location:0', 'Lylina', 'Calpheon', 'Calpheon'),
  VisualItemVendor('npc:44005:1:location:0', 'Verosi', 'Altinova', 'Mediah'),
  VisualItemVendor('npc:45038:1:location:0', 'Vatputa', 'Valencia', 'Valencia'),
  VisualItemVendor('npc:45540:1:location:0', 'Talishia', 'Grána', 'Kamasylvia'),
  VisualItemVendor('npc:46022:1:location:0', 'Siemo', 'Duvencrune', 'Drieghan'),
  VisualItemVendor(
    'npc:47002:1:location:0',
    'Kesharu',
    'O’draxxia',
    'O’dyllita',
  ),
  VisualItemVendor(
    'npc:50847:1:location:0',
    'Vatu',
    'Eilton',
    'Mountain of Eternal Winter',
  ),
];

const mysticBeastSourceNote =
    'Exchange eligible stuffed furniture or Breath of Narcion/Omua with Dalishain.';
const mysticalParchmentSourceNote =
    'Purchase from:\nSealus\nLebyos\nLylina\nVerosi\nVatputa\nTalishia\nSiemo\nKesharu\nVatu';

/// Only enrich the reviewed source. User-written and historical notes stay intact.
enum VisualItemSource { mysticBeasts, parchment }

VisualItemSource? visualItemSourceFor(
  String title,
  List<String> notes, {
  bool archived = false,
}) {
  if (archived) return null;
  if (title == 'Remnants of Mystic Beasts' &&
      notes.contains(mysticBeastSourceNote)) {
    return VisualItemSource.mysticBeasts;
  }
  if (title == 'Mystical Parchment' &&
      notes.contains(mysticalParchmentSourceNote)) {
    return VisualItemSource.parchment;
  }
  return null;
}
