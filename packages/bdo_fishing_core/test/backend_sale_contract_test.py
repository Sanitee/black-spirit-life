"""Synthetic-only checks for journal facts, estimates and recorded sales."""
from __future__ import annotations

import sys
import tempfile
import unittest
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "assets/fish_companion"))
from backend.store import (  # noqa: E402
    SessionStore, SessionValidationError, _auto_fishing_delay,
    _auto_fishing_reduction_from_delay, _bargain_bonus_percent,
)


def payload(**changes):
    value = {"zoneRgb": "1,2,3", "zoneName": "Synthetic test water",
             "locationName": "Synthetic town", "method": "rod", "style": "afk",
             "mastery": 1682, "catches": [{"itemId": 1, "count": 2}]}
    value.update(changes)
    return value


def lookup(item_id):
    return {"name": "Synthetic fish", "grade": "Rare", "price": 1000} if item_id == 1 else None


class SaleContractTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory(prefix="bsl-sale-contract-")
        self.store = SessionStore(Path(self.scratch.name) / "journal.sqlite3")

    def tearDown(self):
        self.scratch.cleanup()

    def test_incomplete_trading_level_has_no_invented_bonus(self):
        for rank, level in [(None, None), ("Guru", None), (None, 100)]:
            with self.subTest(rank=rank, level=level):
                self.assertEqual(_bargain_bonus_percent(rank, level), 0)
                if (rank is None) != (level is None):
                    with self.assertRaisesRegex(SessionValidationError, "must be saved together"):
                        self.store.create(payload(tradingRank=rank, tradingLevel=level), lookup)
                else:
                    saved = self.store.create(payload(tradingRank=rank, tradingLevel=level), lookup)
                    self.assertEqual(saved["bargainBonusPercent"], 0)
                    self.assertEqual(self.store.get(saved["id"])["bargainBonusPercent"], 0)

    def test_existing_rank_boundaries_match_the_ui_contract(self):
        for rank, level, bonus in [("Beginner", 1, 5.5), ("Apprentice", 10, 15),
                                   ("Skilled", 10, 20), ("Professional", 1, 20.5),
                                   ("Artisan", 10, 30), ("Master", 30, 45),
                                   ("Guru", 1, 45.5), ("Guru", 100, 95)]:
            with self.subTest(rank=rank, level=level):
                self.assertEqual(_bargain_bonus_percent(rank, level), bonus)

    def test_timer_is_wait_after_bite_not_a_full_cycle_prediction(self):
        self.assertIsNone(_auto_fishing_delay(None))
        for reduction, delay in [(0, 180), (30, 126), (66.67, 60)]:
            with self.subTest(reduction=reduction):
                self.assertEqual(_auto_fishing_delay(reduction), delay)
                self.assertAlmostEqual(_auto_fishing_reduction_from_delay(delay), reduction, places=2)

    def test_actual_sale_survives_profile_and_haul_edits(self):
        created = self.store.create(payload(tradingRank="Master", tradingLevel=1), lookup)
        for bonus in [0, 12.5, 50]:
            self.store.record_sale(created["id"], {
                "destination": "Historical custom trader", "finalAmount": 4321,
                "bargainBonusPercent": bonus, "distanceBonusPercent": 123.4,
                "marketPercent": 90, "soldAt": "2026-11-01T12:00:00Z",
            })
            self.store.update(created["id"], payload(tradingRank="Guru", tradingLevel=100), lookup)
            saved = self.store.get(created["id"])
            self.assertEqual(saved["bargainBonusPercent"], 95)
            self.assertEqual(saved["sale"]["bargainBonusPercent"], bonus)
            self.assertEqual(saved["sale"]["destination"], "Historical custom trader")
            self.assertEqual(saved["sale"]["finalAmount"], 4321)
            self.assertEqual(saved["totalValue"], 2000)

    def test_estimate_is_never_recorded_as_actual_without_input(self):
        created = self.store.create(payload(), lookup)
        for value in [None, 0, -1]:
            with self.subTest(value=value), self.assertRaises(SessionValidationError):
                self.store.record_sale(created["id"], {"destination": "Test", "finalAmount": value})
        self.assertIsNone(self.store.get(created["id"])["sale"])

    def test_quote_observations_remember_latest_and_keep_the_previous_readings(self):
        haul = self.store.create(payload(), lookup)
        another_haul = self.store.create(payload(), lookup)
        mediah = {"region":"EU", "group":"Mediah", "channel":4}
        original = {"id":str(uuid.uuid4()),"channel":mediah,"trader":"Bukpo","itemId":1,"percentage":123.65}
        first = self.store.record_sale_quote(haul["id"], original)
        self.assertEqual(self.store.record_sale_quote(haul["id"], original), first)
        for channel, percentage in [
            (mediah,120.1), ({**mediah,"channel":5},117),
            ({**mediah,"region":"NA"},130),
            ({**mediah,"group":"Balenos"},125),
        ]:
            self.store.record_sale_quote(haul["id"], {**original,"id":str(uuid.uuid4()),
                                                     "channel":channel,"percentage":percentage})
        reopened = SessionStore(self.store.path)
        self.assertEqual(reopened.sale_quotes(another_haul["id"], "EU", "mediah"), [])
        quotes = reopened.sale_quotes(haul["id"], "EU", "mediah")
        self.assertEqual([(row["channel"],row["percentage"]) for row in quotes], [(4,120.1),(5,117)])
        self.assertTrue(all(row["observedAt"].endswith("Z") for row in quotes))
        self.assertEqual(reopened.sale_quotes(haul["id"], "NA", "Mediah")[0]["percentage"],130)
        self.assertIsNone(reopened.get(haul["id"])["sale"])
        with reopened._connection() as connection:
            rows = connection.execute("SELECT percentage FROM sale_quote_observations ORDER BY sequence").fetchall()
        self.assertEqual([row[0] for row in rows], [123.65,120.1,117,130,125])
        for changes in [{"itemId":999},{"channel":{**mediah,"group":"Edania"}},{"percentage":True},{"percentage":131}]:
            with self.subTest(changes=changes), self.assertRaises(SessionValidationError):
                reopened.record_sale_quote(haul["id"], {**original,"id":str(uuid.uuid4()),**changes})

    def test_quote_clear_survives_reopen_and_sale_resets_only_active_round(self):
        haul = self.store.create(payload(), lookup)
        channel = {"region":"EU","group":"Serendia","channel":2}
        original = {"id":str(uuid.uuid4()),"channel":channel,"trader":"Bukpo","itemId":1,"percentage":100}
        self.store.record_sale_quote(haul["id"],original)
        self.store.record_sale_quote(haul["id"],{**original,"id":str(uuid.uuid4()),"percentage":None})
        reopened = SessionStore(self.store.path)
        self.assertIsNone(reopened.sale_quotes(haul["id"],"EU","Serendia")[0]["percentage"])
        self.store.record_sale_quote(haul["id"],{**original,"id":str(uuid.uuid4()),"percentage":117})
        self.store.record_sale(haul["id"],{"destination":"Bukpo","finalAmount":4000})
        self.assertEqual(reopened.sale_quotes(haul["id"],"EU","Serendia"),[])
        # Idempotent retries from the completed round do not resurrect prices.
        reopened.record_sale_quote(haul["id"],original)
        self.assertEqual(reopened.sale_quotes(haul["id"],"EU","Serendia"),[])
        with reopened._connection() as connection:
            self.assertEqual([row[0] for row in connection.execute("SELECT percentage FROM sale_quote_observations ORDER BY sequence")],[100,117])
        reopened.record_sale_quote(haul["id"],{**original,"id":str(uuid.uuid4()),"percentage":120})
        self.assertEqual(reopened.sale_quotes(haul["id"],"EU","Serendia")[0]["percentage"],120)

    def test_routes_preserve_each_fish_channel_and_explicit_hundred(self):
        haul = self.store.create(payload(catches=[{"itemId":1,"count":2},{"itemId":2,"name":"Second fish","count":3,"unitPrice":500}]),lookup)
        channel = {"region":"EU","group":"Serendia","channel":1}
        details = {"kind":"actual","picks":{"1":0,"2":-1},
            "traders":[{"name":"Bukpo","distance":130,"quotes":{"1":100}}],
            "routes":{"1":{"trader":"Bukpo","distance":130,"percentage":100,"channel":channel},
                      "2":{"trader":"Unjongga Street","distance":129,"percentage":125,"channel":{**channel,"channel":3}}}}
        self.store.record_sale(haul["id"],{"destination":"Multiple traders","finalAmount":6000,"details":details})
        reopened = SessionStore(self.store.path)
        self.assertEqual(reopened.get(haul["id"])["sale"]["details"],details)
        for change in [None,True,131]:
            invalid = {**details,"routes":{**details["routes"],"1":{**details["routes"]["1"],"percentage":change}}}
            with self.subTest(value=change), self.assertRaises(SessionValidationError):
                self.store.record_sale(haul["id"],{"destination":"Multiple traders","finalAmount":6000,"details":invalid})
        with self.assertRaises(SessionValidationError):
            self.store.record_sale(haul["id"],{"destination":"Multiple traders","finalAmount":6000,
                "details":{**details,"kind":"estimated","routes":{"1":details["routes"]["1"]}}})

    def test_old_observation_history_does_not_prefill_new_rounds(self):
        haul = self.store.create(payload(),lookup)
        with self.store._connection() as connection:
            connection.execute("INSERT INTO sale_quote_observations(observation_id,region,server_group,channel,trader,item_id,percentage,observed_at) VALUES (?,?,?,?,?,?,?,?)",
                (str(uuid.uuid4()),"EU","Serendia",1,"Bukpo",1,125,"2026-11-22T10:00:00Z"))
        self.assertEqual(SessionStore(self.store.path).sale_quotes(haul["id"],"EU","Serendia"),[])

    def test_unknown_route_distance_does_not_become_zero_in_sale_details(self):
        haul = self.store.create(payload(),lookup)
        details = {"kind":"actual","picks":{"1":0},
            "traders":[{"name":"Unmapped trader","distance":0,"quotes":{"1":120}}],
            "routes":{"1":{"trader":"Unmapped trader","distance":None,"percentage":120}}}
        self.store.record_sale(haul["id"],{"destination":"Unmapped trader","finalAmount":2000,"details":details})
        self.assertIsNone(SessionStore(self.store.path).get(haul["id"])["sale"]["details"]["routes"]["1"]["distance"])

    def test_channel_settings_preserve_region_and_group_pins(self):
        mediah = {"region":"EU","group":"mediah","channel":6}
        result = self.store.update_sale_channels({"selection":mediah})
        self.assertEqual(result["selection"], {**mediah,"group":"Mediah"})
        for channel in [4,5,6,6]:
            self.store.update_sale_channels({"channel":{**mediah,"channel":channel},"pinned":True})
        with self.assertRaises(SessionValidationError):
            self.store.update_sale_channels({"channel":{**mediah,"channel":1},"pinned":True})
        self.store.update_sale_channels({"channel":{**mediah,"region":"NA"},"pinned":True})
        result = self.store.update_sale_channels({"channel":mediah,"pinned":False})
        self.assertEqual([(pin["region"],pin["channel"]) for pin in result["pins"]], [("EU",4),("EU",5),("NA",6)])
        self.assertEqual(SessionStore(self.store.path).sale_channels(), result)

    def test_recorded_sale_preserves_its_channel_snapshot(self):
        created = self.store.create(payload(), lookup)
        channel = {"region":"EU","group":"Mediah","channel":4}
        details = {"channel":channel,"kind":"actual","picks":{"1":0},
                   "traders":[{"name":"Bukpo","distance":132.9,"quotes":{"1":123.6}}]}
        self.store.record_sale(created["id"],{"destination":"Bukpo","finalAmount":4321,"details":details})
        self.store.update_sale_channels({"selection":{**channel,"channel":5}})
        self.assertEqual(self.store.get(created["id"])["sale"]["details"],details)
        self.store.record_sale(created["id"],{"destination":"Bukpo","finalAmount":4331})
        self.assertEqual(self.store.get(created["id"])["sale"]["details"],details)

    def test_unknown_duration_does_not_dilute_or_inflate_hourly_rates(self):
        self.store.create(payload(durationMinutes=60), lookup)
        self.store.create(payload(catches=[{"itemId": 1, "count": 100}]), lookup)
        stats = self.store.stats({})["totals"]
        self.assertEqual(stats["fish"], 102)
        self.assertEqual(stats["durationSessions"], 1)
        self.assertEqual(stats["fishPerHour"], 2)
        self.assertEqual(stats["valuePerHour"], 2000)

    def test_unknown_price_never_becomes_a_complete_value(self):
        for price in [None, 0]:
            with self.subTest(price=price):
                catches = [{"itemId": 1, "count": 2},
                           {"itemId": 2, "name": "Unknown test fish", "count": 3,
                            "unitPrice": price}]
                saved = self.store.create(payload(catches=catches, durationMinutes=60), lookup)
                for result in [saved, self.store.get(saved["id"]), self.store.list({})[0]]:
                    self.assertEqual(result["totalValue"], 2000)  # Original storage contract.
                    self.assertEqual(result["knownValue"], 2000)
                    self.assertEqual(result["unknownPriceFish"], 3)
                    self.assertFalse(result["valueComplete"])
                    self.assertIsNone(result["baseValue"])
                self.store.record_sale(saved["id"], {"destination": "Actual trader",
                                       "finalAmount": 4321, "bargainBonusPercent": 0})
                self.assertEqual(self.store.get(saved["id"])["sale"]["finalAmount"], 4321)
                stats = self.store.stats({})
                self.assertIsNone(stats["totals"]["value"])
                self.assertIsNone(stats["totals"]["valuePerHour"])
                self.assertEqual(stats["totals"]["fishPerHour"], 5)
                spot = stats["spots"][0]
                self.assertIsNone(spot["totalValue"])
                self.assertIsNone(spot["averageValuePer100"])
                self.assertIsNone(spot["valuePerHour"])
                self.assertEqual(spot["fishPerHour"], 5)
                self.assertEqual(sum(i["count"] for i in spot["items"]), stats["totals"]["fish"])

    def test_untimed_unknown_prices_do_not_poison_known_timed_values(self):
        self.store.create(payload(durationMinutes=60), lookup)
        self.store.create(payload(catches=[{"itemId": 2, "name": "Unknown fish",
                                           "count": 3, "price": 0}]), lookup)
        stats = self.store.stats({})
        self.assertIsNone(stats["totals"]["value"])
        self.assertEqual(stats["totals"]["knownValue"], 2000)
        self.assertEqual(stats["totals"]["unknownPriceFish"], 3)
        self.assertEqual(stats["totals"]["valuePerHour"], 2000)
        self.assertEqual(stats["spots"][0]["valuePerHour"], 2000)

    def test_read_only_value_projection_does_not_rewrite_saved_history(self):
        saved = self.store.create(payload(catches=[{"itemId": 2, "name": "Unknown fish",
                                                   "count": 3, "price": 0}]), lookup)
        self.store.record_sale(saved["id"], {"destination": "Actual trader", "finalAmount": 99})
        database = Path(self.scratch.name) / "journal.sqlite3"
        before = database.read_bytes()
        self.store.get(saved["id"])
        self.store.list({})
        self.store.stats({})
        self.assertEqual(database.read_bytes(), before)

    def test_empty_stats_remain_zero_and_known_hauls_keep_exact_values(self):
        empty = self.store.stats({})["totals"]
        self.assertEqual(empty["value"], 0)
        self.assertEqual(empty["unknownPriceFish"], 0)
        saved = self.store.create(payload(durationMinutes=60), lookup)
        self.assertTrue(saved["valueComplete"])
        self.assertEqual(saved["baseValue"], 2000)
        self.assertEqual(self.store.stats({})["spots"][0]["averageValuePer100"], 100000)


if __name__ == "__main__":
    unittest.main()
