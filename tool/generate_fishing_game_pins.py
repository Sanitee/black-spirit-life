"""Derive interior navigation points from the accepted exact mask, offline."""
import bisect
import hashlib
import heapq
import importlib.util
import json
import math
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAYLOAD = ROOT / 'packages/bdo_fishing_core/assets/fish_companion'
spec = importlib.util.spec_from_file_location('bsl_pin_mask', PAYLOAD / 'backend/mask.py')
module = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = module
spec.loader.exec_module(module)
mask_bytes = (PAYLOAD / 'data/cache/zone_mask.v8.bin').read_bytes()
mask = module.ZoneMask.from_bytes(mask_bytes)
zones = json.loads((PAYLOAD / 'data/cache/derived-index.v1.json').read_text())['payload']['zones']
zones = {int(v['rgb']): v for v in (zones.values() if isinstance(zones, dict) else zones) if v.get('active') and v.get('zoneRole') == 'named-table'}
meta = json.loads((PAYLOAD / 'data/cache/meta.json').read_text())['canonical_map']
candidates = {rgb: [] for rgb in zones}
for y in range(mask.height):
    start = 0
    for span in range(mask._row_offsets[y], mask._row_offsets[y + 1]):
        end, rgb = mask._x_ends[span], mask._rgb_values[span]
        if rgb in candidates and (y % 8 == 0 or end - start <= 8):
            item = (end - start, (start + end - 1) // 2, y)
            heap = candidates[rgb]
            if len(heap) < 64:
                heapq.heappush(heap, item)
            elif item > heap[0]:
                heapq.heapreplace(heap, item)
        start = end

def square_matches(x, y, radius, rgb):
    if min(x-radius, y-radius) < 0 or x+radius >= mask.width or y+radius >= mask.height:
        return False
    for row in range(y-radius, y+radius+1):
        first, last = mask._row_offsets[row], mask._row_offsets[row+1]
        span = bisect.bisect_right(mask._x_ends, x-radius, first, last)
        if mask._rgb_values[span] != rgb or mask._x_ends[span] <= x+radius:
            return False
    return True

def clearance(x, y, rgb):
    if not square_matches(x, y, 0, rgb):
        return -1
    low, high = 0, 128
    while low < high:
        mid = (low+high+1)//2
        if square_matches(x, y, mid, rgb):
            low = mid
        else:
            high = mid-1
    return low

def short_name(name):
    # These are editable navigation labels, not changes to the source names.
    try:
        name = name.encode('latin1').decode('utf8')
    except (UnicodeError, ValueError):
        pass
    name = unicodedata.normalize('NFKD', name).encode('ascii', 'ignore').decode()
    depth = re.fullmatch(r'(.+?)\s*-\s*(?:Junaid )?Depth\s*(\d+)', name)
    if depth:
        area = re.sub(r'\s+(?:Sea|Islands)$', '', depth[1])
        area = {'Altinova': 'Altin.', 'Valencia': 'Valen.',
                'Ulukita / Valencia': 'Junaid'}.get(area, area)
        result = f'{area} D{depth[2]}'
        assert len(result) <= 10, name
        return result
    coasts = {
        'Ahrmo Sea': 'Ahrmo Cst', 'Altinova Sea': 'Altin. Cst',
        'Arsha Sea': 'Arsha Cst', 'Balenos Islands': 'Bal.Is.Cst',
        'Banto Sea': 'Banto Cst', 'Cron Islands': 'Cron Coast',
        'Eltro Sea': 'Eltro Cst', 'Epheria Sea': 'Epher. Cst',
        'Epheria & Peyon Sea': 'EphPey Cst', 'Mediah Sea': 'Mediah Cst',
        'Nox Sea': 'Nox Coast', 'Olvia Sea': 'Olvia Cst',
        'Peyon Sea': 'Peyon Cst', 'Sausan Islands': 'Sausan Cst',
        'Zenato Sea': 'Zenato Cst',
    }
    coast = re.fullmatch(r'(.+?) - Coast(?: \([^)]*\))?', name)
    if coast and coast[1] in coasts:
        return coasts[coast[1]]
    labels = {
        'Altinova (Event Spot)': 'Altin. Evt',
        'Balenos - Altar Imp': 'Altar Imp', 'Balenos - Coast': 'Bal. Coast',
        'Balenos - Coastal Cave': 'Coast Cave', 'Balenos - Coastal Cliff': 'CoastCliff',
        'Balenos - Cron Castle Offshore': 'Cron Offsh', 'Balenos River': 'Bal. River',
        'Balenos River - Demi River Crossing': 'Demi Cross',
        'Beombawi - Center': 'Beombawi C', 'Beombawi - Downstream': 'Beombawi D',
        'Beombawi - Upstream': 'Beombawi U', 'Biraghi Den - Bandit Zone': 'Biraghi',
        'Bloody Monastery': 'Bloody Mon', 'Bukpo Coast': 'Bukpo Cst',
        'Byeolli Forest - Downstream': 'Byeolli D', 'Byeolli Forest - Upstream': 'Byeolli U',
        'Calpheon River - Central': 'Calph. Mid',
        'Calpheon River - Northern Wheat Plantation': 'N. Wheat',
        'Calpheon River - South': 'Calph. S', 'Demi River (Neutral Zone)': 'Demi Neut.',
        'Drieghan - Downstream': 'Drieg.Down', 'Drieghan - Duvencrune': 'Duvencrune',
        'Drieghan - Duvencrune (Event Spot)': 'Duv. Event',
        'Drieghan - Duvencrune Hot Spring': 'Duv. Hot',
        'Drieghan - Highlands': 'Drieg.High', 'Drieghan - Middle River': 'Drieg. Mid',
        'Drieghan - Tshira Ruins': 'Tshira', 'Drieghan - Upstream (Calpheon)': 'Calph. Up',
        'Drieghan - Upstream (Drieghan)': 'Drieg. Up',
        "Edania - Aal's Revelation": 'Aal Revel.', 'Edania - Chisti Coast': 'Chisti Cst',
        'Edania - Chisti Sea': 'Chisti Sea', 'Edania - Coast of Despair': 'Despair',
        'Edania - Freshwater Default': 'Edania Riv', 'Edania - Hakinza Freshwater': 'Hakinza',
        'Edania - Longing Lake': 'Longing Lk', "Edania - Martyr's Ring": 'MartyrRing',
        'Edania - Shore of Ruins': 'RuinsShore', 'Edania - Stillcoral Grove': 'Stillcoral',
        'Edania - Stillmouth Lake': 'Stillmouth', 'Eilton - East (Event Spot)': 'Eilton E',
        'Eilton - West (Event Spot)': 'Eilton W',
        'Epheria Sea Archipelago - Inland & Coast': 'Eph. Isles',
        'Geogugwi Cave': 'Geog. Cave', 'Glish Swamp': 'Glish',
        'Glish Swamp - Extraction Plant': 'Extraction', 'Grandiha - Docks': 'Grandiha',
        'Gyeonghoeru Pavilion': 'Gyeongho.', 'Hanji River - Downstream': 'Hanji Down',
        'Hanji River - Middle': 'Hanji Mid', 'Hanji River - Prize Spot': 'Hanji Spot',
        'Heidel - Demi River (Event Spot)': 'Heidel Evt', 'Hwanghae Coast': 'Hwang. Cst',
        'Hwanghae Sea': 'Hwang. Sea', 'Ibellab Oasis': 'Ibellab',
        'Iliya Island - Docks (Black Eye Crab Spot)': 'Iliya Dock', 'Junaid River': 'Junaid Riv',
        'Kamasylvia - Downstream': 'Kama. Down', 'Kamasylvia - Grana': 'Grana',
        'Kamasylvia - Grana (Event Spot)': 'Grana Evt', 'Kamasylvia - Lake Flondor': 'Flondor',
        'Kamasylvia - Serendia Branch Commission': 'Ser. Comm.',
        'Kamasylvia - Tooth Fairy Cabin': 'ToothFairy', 'Kamasylvia - Upstream': 'Kama. Up',
        'Kamasylvia Islands (Grandiha / Papua Crinea)': 'Kama.Isles',
        'Keplan Ponds': 'Keplan', 'Lake Kaia - South Kaia Pier': 'Kaia Pier',
        'Lake Kaia (Catfishman Swamp)': 'Kaia Swamp', 'Lake Valencia': 'Valen. Lk',
        'Margoria Archipelago': 'Marg.Isles', 'Margoria Central': 'Margoria C',
        'Margoria North': 'Margoria N', 'Margoria North (Ghost Whale Spot)': 'G. Whale',
        'Margoria South': 'Margoria S', 'Marni Ponds': 'Marni', 'Mediah Shore': 'Mediah Sh.',
        'Mountain of Eternal Winter - Downstream': 'Winter Dwn',
        'Mountain of Eternal Winter - Jade River': 'Jade River',
        'Mountain of Eternal Winter - Tori Woods Lake': 'Tori Lake',
        'Mountain of Eternal Winter - Upstream': 'Winter Up',
        'Mountain of Eternal Winter - Upstream Source': 'Winter Src',
        'Mountain of Eternal Winter - Wind Nol Swamp': 'Wind Nol',
        'Nampo Coast': 'Nampo Cst', 'Nampo Coast (Event Spot)': 'Nampo Evt',
        'Nopsae Coast': 'Nopsae Cst', 'Nopsae River': 'Nopsae Riv',
        'Nopsae River (Koi Spot)': 'Nopsae Koi', 'North Kaia Lake / Kaia River': 'Kaia North',
        "O'draxxia (Leaf Spot)": 'Odrax Leaf', "O'dyllita Waters": 'Odyllita',
        'Other Regions - Coast: Surfperch Default': 'Surf. Cst', 'Papua Crinea': 'Papua',
        'Papua Crinea - Waterfalls': 'Papua Fall', 'Port Epheria - Docks': 'Eph. Dock',
        'Serendia - Southern Mountains Valley': 'S. Valley',
        'Shakatu / Valencia Farmland (Valencia Inland)': 'Shakatu',
        'Slippery Scallywags Wharf (Black Eye Crab Spot)': 'Scal.Wharf',
        'Southern Junaid River': 'S. Junaid', 'Starry Midnight Port - Dock': 'StarryPort',
        'Surfperch Dominion (Archipelago)': 'Surf.Isles',
        'Terrmian Water Festival - Beach': 'Terr. Bch', 'Terrmian Water Festival - Offshore': 'Terr. Off',
        'Vadabin Sea': 'Vadabin',
        'Valencia City (Event Spot)': 'Valen. Evt', 'Velia Beach (Event Spot)': 'VeliaBeach',
        'Velia Warehouse': 'Velia Whse',
    }
    result = labels.get(name, name)
    assert 0 < len(result) <= 10, name
    return result

points, omitted = {}, []
for rgb, zone in sorted(zones.items()):
    center = zone.get('center') or {}
    cx, cy = int(center.get('x', 0)), int(center.get('y', 0))
    positions = {(x, y) for _, x, y in candidates[rgb]} | {(cx, cy)}
    # Keep local, broad alternatives too when the mathematical centroid is near
    # a hole. This is generation work only, never UI or startup work.
    for dy in range(-64, 65, 8):
        for dx in range(-64, 65, 8):
            if 0 <= cx+dx < mask.width and 0 <= cy+dy < mask.height and mask.lookup_u32(cx+dx, cy+dy) == rgb:
                positions.add((cx+dx, cy+dy))
    ranked = [(clearance(x, y, rgb), -(x-cx)**2-(y-cy)**2, x, y) for x, y in positions]
    margin, _, x, y = max(ranked)
    if margin < 1:
        omitted.append({'rgb': rgb, 'name': zone['name'], 'reason': 'No point with a one-pixel margin'})
        continue
    world_x = (meta['left'] + (x+.5)*meta['sector_per_pixel']) * meta['world_position_factor']
    world_z = (meta['top'] - (y+.5)*meta['sector_per_pixel']) * meta['world_position_factor']
    # Both truncation directions and whole-game-unit rounding stay in the area.
    for gx in [world_x, round(world_x), math.floor(world_x), math.ceil(world_x)]:
        for gz in [world_z, round(world_z), math.floor(world_z), math.ceil(world_z)]:
            px = (gx/meta['world_position_factor']-meta['left'])/meta['sector_per_pixel']
            py = (meta['top']-gz/meta['world_position_factor'])/meta['sector_per_pixel']
            for ix in {math.floor(px), math.ceil(px), round(px)}:
                for iy in {math.floor(py), math.ceil(py), round(py)}:
                    assert mask.lookup_u32(ix, iy) == rgb
    assert square_matches(x, y, margin, rgb)
    points[str(rgb)] = {'rgb': rgb, 'name': zone['name'], 'shortName': short_name(zone['name']), 'pixelX': x+.5, 'pixelY': y+.5, 'x': world_x, 'z': world_z, 'clearancePixels': margin}

result = {'schemaVersion': 1, 'maskRevision': hashlib.sha256(mask_bytes).hexdigest()[:16], 'source': 'Interior points derived from the bundled FishyStuff exact zone mask; not imported community waypoint sets.', 'points': points, 'omitted': omitted}
assert len({p['shortName'].casefold() for p in points.values()}) == len(points)
assert all(0 < len(p['shortName']) <= 10 for p in points.values())
(PAYLOAD / 'static/game-pin-points.json').write_text(json.dumps(result, separators=(',', ':'))+'\n', encoding='utf8')
print(json.dumps({'points': len(points), 'omitted': omitted, 'maskRevision': result['maskRevision']}))
