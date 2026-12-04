from __future__ import annotations

import array
import hashlib
import json
import os
import random
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest import mock

PAYLOAD = Path(os.environ.get("BSL_MASK_TEST_PAYLOAD", Path(__file__).resolve().parents[1] / "assets/fish_companion"))
sys.path.insert(0, str(PAYLOAD))
from backend.data import FishDataRepository
from backend.mask import ZoneMask, ZoneMaskError, extract_zone_lookup


def pack(rows, width=6):
    offsets, ends, values = [0], [], []
    for row in rows:
        for end, value in row:
            ends.append(end)
            values.append(value)
        offsets.append(len(values))
    def little(kind, values):
        result = array.array(kind, values)
        if sys.byteorder != "little":
            result.byteswap()
        return result.tobytes()
    return (struct.pack("<8sHHHHI", b"FSZLKP01", width, len(rows), len(rows) + 1, 0, len(values))
            + little("I", offsets) + little("H", ends) + little("I", values))


def envelope(field, projected, palette=None, **overrides):
    manifest = dict(schemaVersion=1, width=6, height=2,
                    lineageFieldSha256=hashlib.sha256(field).hexdigest(),
                    sourceRgbFieldSha256=hashlib.sha256(projected).hexdigest(),
                    lineages=palette or [{"currentRgb": 0x123456}, {"currentRgb": 0x123456}, {"currentRgb": 0xABCDEF}])
    manifest.update(overrides)
    encoded = json.dumps(manifest).encode()
    return struct.pack("<8sII", b"FSLINE01", len(encoded), len(field)) + encoded + field


class ZoneMaskContractTest(unittest.TestCase):
    def setUp(self):
        self.field = pack([[(1, 1), (3, 2), (6, 3)], [(3, 2), (6, 1)]])
        self.rgb = pack([[(3, 0x123456), (6, 0xABCDEF)], [(6, 0x123456)]])

    def test_lineage_ids_project_to_exact_rgb_field_and_merge_equal_neighbors(self):
        self.assertEqual(extract_zone_lookup(envelope(self.field, self.rgb)), self.rgb)

    def test_projected_lookup_bounds_and_centers_round_trip(self):
        with tempfile.TemporaryDirectory() as temp:
            file = Path(temp) / "map.bin"
            file.write_bytes(extract_zone_lookup(envelope(self.field, self.rgb)))
            mask = ZoneMask(file)
            self.assertEqual(mask.lookup_u32(0, 0), 0x123456)
            self.assertEqual(mask.lookup_u32(5, 0), 0xABCDEF)
            self.assertEqual(mask.lookup_u32(5, 1), 0x123456)
            self.assertEqual(mask.bounds([0xABCDEF])[0xABCDEF], dict(left=3, top=0, right=6, bottom=1))
            centers = mask.representative_points([0x123456, 0xABCDEF])
            self.assertEqual(len(centers), 2)
            for rgb, point in centers.items():
                self.assertEqual(mask.lookup_u32(point.x, point.y), rgb)

    def test_legacy_bare_rgb_lookup_stays_byte_identical(self):
        self.assertEqual(extract_zone_lookup(self.rgb), self.rgb)

    def test_rgba_tiles_match_exact_pixels_at_every_sampling_scale(self):
        rng = random.Random(20261123)
        colors = [0, 0x123456, 0xABCDEF, 0xF0F0F0, 0xFF64FF]
        rows = []
        for _ in range(31):
            row, end = [], 0
            while end < 53:
                end = min(53, end + rng.randint(1, 9))
                row.append((end, rng.choice(colors)))
            rows.append(row)
        mask = ZoneMask.from_bytes(pack(rows, width=53))
        transparent = {0, 0xF0F0F0}
        tint = (228, 154, 58, 255)
        for step in [1, 2, 4, 8, 16]:
            for left, top in [(0, 0), (3, 7), (42, 23), (52, 30), (54, 32)]:
                for highlight in [None, 0x123456, 0xF0F0F0, 0x999999]:
                    expected = bytearray(16 * 16 * 4)
                    for y in range(16):
                        for x in range(16):
                            sx, sy = left + x * step, top + y * step
                            if sx >= mask.width or sy >= mask.height:
                                continue
                            rgb = mask.lookup_u32(sx, sy)
                            if highlight is not None:
                                pixel = bytes(tint) if rgb == highlight else bytes(4)
                            else:
                                pixel = bytes(4) if rgb in transparent else bytes(((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255, 255))
                            index = (y * 16 + x) * 4
                            expected[index:index + 4] = pixel
                    with self.subTest(step=step, left=left, top=top, highlight=highlight):
                        self.assertEqual(mask.rgba_tile(left, top, 16, step,
                            highlight_rgb=highlight, highlight_rgba=tint,
                            transparent_rgb=transparent), expected)

    def test_rgba_tile_rejects_invalid_geometry(self):
        mask = ZoneMask.from_bytes(self.rgb)
        for geometry in [(-1, 0, 16, 1), (0, -1, 16, 1), (0, 0, 0, 1), (0, 0, 16, 0)]:
            with self.subTest(geometry=geometry), self.assertRaises(ValueError):
                mask.rgba_tile(*geometry)

    def test_both_source_digests_must_verify(self):
        for key in ["lineageFieldSha256", "sourceRgbFieldSha256"]:
            with self.subTest(key=key), self.assertRaises(ZoneMaskError):
                extract_zone_lookup(envelope(self.field, self.rgb, **{key: "0" * 64}))

    def test_invalid_palette_id_dimensions_or_spans_are_rejected(self):
        unknown = pack([[(6, 4)], [(6, 1)]])
        bad_spans = pack([[(0, 1), (6, 2)], [(6, 1)]])
        cases = [
            envelope(self.field, self.rgb, palette=[{"currentRgb": True}]),
            envelope(self.field, self.rgb, palette=[{"currentRgb": 0x1000000}]),
            envelope(self.field, self.rgb, lineages=[]),
            envelope(self.field, self.rgb, width=7),
            envelope(unknown, self.rgb),
            envelope(bad_spans, self.rgb),
            envelope(self.field, self.rgb)[:-1],
        ]
        for index, value in enumerate(cases):
            with self.subTest(case=index), self.assertRaises(ZoneMaskError):
                extract_zone_lookup(value)

    def test_old_cached_lineage_ids_recover_from_packaged_rgb_without_network(self):
        with tempfile.TemporaryDirectory() as temp:
            app, cache = Path(temp) / "app", Path(temp) / "cache"
            snapshot = app / "data/cache"
            snapshot.mkdir(parents=True)
            cache.mkdir()
            (snapshot / "zone_mask.v8.bin").write_bytes(self.rgb)
            (cache / "zone_mask.v8.bin").write_bytes(self.field)
            (snapshot / "zones.json").write_text(json.dumps({"zones": [
                {"rgb_u32": 0x123456, "name": "Coast", "active": True},
                {"rgb_u32": 0xABCDEF, "name": "Sea", "active": True},
            ]}))
            (snapshot / "fish.json").write_text('{"fish": []}')
            with mock.patch.object(FishDataRepository, "_rebuild_indexes"), mock.patch.object(FishDataRepository, "_fetch_bytes", side_effect=AssertionError("No network needed")):
                repository = FishDataRepository(app, cache)
            self.assertEqual(repository.mask.lookup_u32(5, 0), 0xABCDEF)
            self.assertEqual((cache / "zone_mask.v8.bin").read_bytes(), self.rgb)
            self.assertEqual((snapshot / "zone_mask.v8.bin").read_bytes(), self.rgb)

    def test_dense_small_rgb_values_are_valid_when_catalog_identifies_them(self):
        with tempfile.TemporaryDirectory() as temp:
            file = Path(temp) / "map.bin"
            file.write_bytes(self.field)
            mask = ZoneMask(file)
            self.assertFalse(mask.contains_unresolved_lineage_ids([1, 2, 3]))
            self.assertTrue(mask.contains_unresolved_lineage_ids([0x123456, 0xABCDEF]))


if __name__ == "__main__":
    unittest.main()
