import 'package:bdo_map_core/bdo_map_core.dart';

import '../../data/catalog/gukbap_lab_catalog.dart';
import '../../domain/gukbap_lab.dart';

// The PC patch lists Big Auntie shops across the Land of the Morning Light.
// Match the existing NPCs (including Ahryung, localized as Big Bad Auntie)
// rather than creating duplicate sellers or assuming every innkeeper applies.
const _aunties = {47207, 47243, 47276, 47550, 47569, 47595};
const _source = 'pearl-abyss-pc-gukbap-2026-12-31';

BdoResourceMapDataset withGukbapVendors(BdoResourceMapDataset data) {
  if (!GukbapLab.enabled) return data;
  final additions = <BdoVendorListing>[];
  for (final entry in gukbapShopPrices.entries) {
    final listed = data
        .vendorListingsForItem(entry.key)
        .map((listing) => listing.vendorId)
        .toSet();
    for (final npc in data.vendorNpcs) {
      if (!_aunties.contains(npc.gameNpcId) || !listed.add(npc.id)) continue;
      additions.add(
        BdoVendorListing(
          itemId: GukbapLab.shopIds[entry.key]!,
          itemName: entry.key,
          vendorId: npc.id,
          priceSilver: entry.value,
          provenanceId: _source,
        ),
      );
    }
  }
  if (additions.isEmpty) return data;
  return BdoResourceMapDataset.withNamedVendorListings(
    data,
    additions: additions,
    provenance: BdoProvenanceRecord(
      id: _source,
      title: 'PC NA/EU · 31 Dec 2026 · Gukbap ingredients',
      url: Uri.parse(
        'https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=11049&countryType=en-US',
      ),
      license: 'Pearl Abyss',
      permittedUse: 'NA/EU PC shop facts for the unofficial fan app',
      attribution: 'Pearl Abyss',
    ),
  );
}
