# Gathering locations

## PC NA/EU · 14 December 2026

The Gathering Map has 50 guides. A landmark is a named place to start looking.
Regional guides and moving encounters can be opened from the list without a pin.
For example, the Sensitive Coral Stoneback Crab has an area link under Directions.
The 34 crab points on the Resource Map are for mining ordinary crabs. Some moved
in the [December 10 update](https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10931).

The Resource Map has 21,662 points. The reviewed additions now account for 8,347
points across 133 targets, with at most 64 sampled positions per target. Each of
the following deposits has one set of 64 positions, shared by ore and shard.

| Deposit | Raw item | Melted item |
| --- | --- | --- |
| [Platinum](https://bdocodex.com/us/gatherable/10055/) | 4203 | 4257 |
| [Silver](https://bdocodex.com/us/gatherable/10063/) | 4201 | 4251 |
| [Vanadium](https://bdocodex.com/us/gatherable/10149/) | 4008 | 4078 |
| [Titanium](https://bdocodex.com/us/gatherable/10150/) | 4009 | 4081 |

Check the [gatherable list](https://bdocodex.com/us/gatherables/) for product IDs
and each target page for positions. A product link identifies a possible drop.
For Shellfish, the [February 6 patch](https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=8129)
explicitly adds item 8215 from Shellfish and Clams even though the community
table omits it. The game description of Tigerflower 820107 confirms hand and hoe
gathering. The [Edania table](https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10451)
distinguishes regular Caphras Trees from the spirit-laden sap and essence source.
Both mined material grades and rare drops share the underlying target position.

The [five Donghae caves](https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=7460)
have a shared guide. The 62 Morning Light truffle positions cover multiple
provinces and mark the mushroom itself. Use the guide for cave entrances.
The [new Valencia elephant rewards](https://www.naeu.playblackdesert.com/en-US/News/Detail?groupContentNo=10064)
depend on the activity. The Resource Map hide pins are for tanning. The
Gathering Map lists Broken Ivory under hunting.

## November 2026 baseline

The November review gave a nearby area for 321 item identities (324 names).
This includes plants, mushrooms, minerals, tree materials, animal products and
starter-seed instructions. A seed location describes getting the seed, not
gathering the finished farming grade.

The shared map lookup gained 91 materials from 7,325 recorded
points across 117 targets.

## Sources and upkeep

`packages/bdo_map_core/tool/data/reviewed_gathering_locations.json` records exact
item identities, wording replacements, source links and map additions. Nearby
place names inferred from coordinates are written as “near”, not as worker
production sources. Imported coordinates remain community-reported.

- [Goosefoot locations](https://bdocodex.com/us/gatherable/18511/)
- [Goosefoot item and Dalbeol/ Shimnidae reports](https://bdocodex.com/us/item/820104/)
- [Gathering locations guide](https://www.blackdesertfoundry.com/gathering-guide/)

The map generator reapplies the reviewed additions. Run
`node tool/build_gathering_location_index.mjs` to rebuild the wording index. Format the generated Dart file, then run
`node tool/build_item_source_index.mjs` to regenerate its separate map-source
index. The latter emits Dart on stdout. Recheck the accepted map checksum when
deliberately changing the dataset.

The dated task audit retains the source snapshots, coordinate checks, coverage
exceptions and remaining research. General bonus drops do not get misleading
unique-location claims. Unknown locations are not guessed. This review does not
certify every spawn or every inherited gathering statement.
