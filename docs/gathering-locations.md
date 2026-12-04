# Gathering locations

Reviewed on 14 November 2026 for PC.

Item information now gives a nearby area for 321 item identities (324 names).
This includes plants, mushrooms, minerals, tree materials, animal products and
starter-seed instructions. A seed location describes getting the seed, not
gathering the finished farming grade.

The shared map lookup also covers 91 more materials. It uses 7,325 recorded
points from 117 target records. Each target has at most 64 real sampled points;
this is useful location coverage, not every spawn in the game. Existing points,
worker nodes, vendors and map areas are retained.

## Sources and upkeep

`packages/bdo_map_core/tool/data/reviewed_gathering_locations.json` records exact
item identities, wording replacements, source links and map additions. Nearby
place names inferred from coordinates are written as “near”, not as worker
production sources. Imported coordinates remain community-reported.

- [Goosefoot locations](https://bdocodex.com/us/gatherable/18511/)
- [Goosefoot item and Dalbeol/ Shimnidae reports](https://bdocodex.com/us/item/820104/)
- [Gathering locations guide](https://www.blackdesertfoundry.com/gathering-guide/)

The map generator reapplies the reviewed additions. Run
`node tool/build_gathering_location_index.mjs` to rebuild the wording index, then
`node tool/build_item_source_index.mjs` to regenerate its separate map-source
index. The latter emits Dart on stdout. Recheck the accepted map checksum when
deliberately changing the dataset.

The dated task audit retains the source snapshots, coordinate checks, coverage
exceptions and remaining research. General bonus drops do not get misleading
unique-location claims. Unknown locations are not guessed. This review does not
certify every spawn or every inherited gathering statement.
