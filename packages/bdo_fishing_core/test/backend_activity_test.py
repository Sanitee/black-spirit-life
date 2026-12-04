"""Session persistence and journal integration, using disposable synthetic databases."""
import copy
import sys
import tempfile
import unittest
from datetime import datetime, timezone, timedelta
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'assets/fish_companion'))
from backend import activity
from backend.store import SessionStore

BASE = datetime(2026, 11, 1, 10, tzinfo=timezone.utc)
def at(minutes): return BASE + timedelta(minutes=minutes)
def record():
    return {'id': 'synthetic-activity', 'startedAt': activity.iso(at(0)), 'endedAt': activity.iso(at(180)),
            'breaks': [{'startedAt': activity.iso(at(60)), 'endedAt': activity.iso(at(90))}]}
def haul(**extra):
    return {'zoneName': 'Synthetic water', 'method': 'rod', 'style': 'afk',
            'catches': [{'itemId': 1, 'name': 'Synthetic fish', 'count': 2, 'price': 100}], **extra}

class ActivityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='bsl-session-test-')
        self.path = Path(self.temp.name) / 'journal.sqlite3'
        self.store = SessionStore(self.path)
    def tearDown(self): self.temp.cleanup()
    def change(self, action, minute, **extra):
        real = activity.transition
        with patch.object(activity, 'transition', side_effect=lambda cur, act, **kw: real(cur, act, now=at(minute), **kw)):
            return self.store.change_fishing_activity({'revision': self.store.fishing_activity()['revision'], 'action': action, **extra})
    def stopped(self):
        self.change('start', 0);self.change('pause',60);self.change('resume',90)
        return self.change('stop',180)

    def test_reopen_running_and_paused_without_background_process(self):
        started=self.change('start',0)
        self.assertEqual(SessionStore(self.path).fishing_activity(),started)
        paused=self.change('pause',60)
        self.assertEqual(SessionStore(self.path).fishing_activity(),paused)
        self.change('resume',90)
        stopped=self.change('stop',180)
        self.assertEqual(activity.timing(stopped['session'])['durationMinutes'],150)

    def test_stop_closes_open_break(self):
        self.change('start',0);self.change('pause',60)
        result=self.change('stop',180)
        self.assertEqual(activity.timing(result['session'])['durationMinutes'],60)
        self.assertEqual(result['session']['breaks'][0]['endedAt'],activity.iso(at(180)))

    def test_stopped_session_is_preserved_until_saved(self):
        stopped=self.stopped()
        with self.assertRaisesRegex(ValueError,'Save this haul'):
            self.change('start',200)
        self.assertEqual(SessionStore(self.path).fishing_activity(),stopped)

    def test_forgotten_break_after_stop_updates_haul_and_history(self):
        stopped=self.stopped(); revised=copy.deepcopy(stopped['session'])
        revised['breaks'].append({'startedAt':activity.iso(at(120)), 'endedAt':activity.iso(at(135))})
        edited=self.change('edit',200,session=revised)
        saved=self.store.create(haul(activityRevision=edited['revision'],activityId=edited['session']['id']),lambda _:None)
        self.assertEqual(saved['durationMinutes'],135)
        self.assertEqual(saved['excludedMinutes'],45)
        self.assertEqual(self.store.get(saved['id'])['activity'],revised)
        self.assertIsNone(self.store.fishing_activity()['session'])

    def test_failed_haul_save_does_not_consume_session(self):
        stopped=self.stopped()
        with self.assertRaises(ValueError):
            self.store.create({'activityRevision':stopped['revision'],'activityId':stopped['session']['id']},lambda _:None)
        self.assertEqual(self.store.fishing_activity(),stopped)

    def test_lost_save_response_can_retry_without_duplicate(self):
        stopped=self.stopped(); payload=haul(activityRevision=stopped['revision'],activityId=stopped['session']['id'])
        first=self.store.create(payload,lambda _:None)
        again=self.store.create(payload,lambda _:None)
        self.assertEqual(first['id'],again['id']);self.assertEqual(len(self.store.list({})),1)

    def test_stale_actions_and_saves_do_not_overwrite(self):
        stopped=self.stopped();revised=copy.deepcopy(stopped['session']);revised['startedAt']=activity.iso(at(-30))
        self.change('edit',200,session=revised)
        with self.assertRaisesRegex(ValueError,'changed'):
            self.store.change_fishing_activity({'revision':stopped['revision'],'action':'discard'})
        with self.assertRaisesRegex(ValueError,'changed'):
            self.store.create(haul(activityRevision=stopped['revision'],activityId=stopped['session']['id']),lambda _:None)
        self.assertEqual(len(self.store.list({})),0)

    def test_older_haul_edit_preserves_separate_running_session_and_sale(self):
        saved=self.store.create(haul(activity=record()),lambda _:None)
        active=self.change('start',200)
        self.store.record_sale(saved['id'],{'finalAmount':500,'destination':'Synthetic trader'})
        updated=record();updated['endedAt']=activity.iso(at(200))
        self.store.update(saved['id'],haul(activity=updated,activityOriginal=record()),lambda _:None)
        self.assertEqual(self.store.get(saved['id'])['durationMinutes'],170)
        self.assertEqual(self.store.get(saved['id'])['sale']['finalAmount'],500)
        self.assertEqual(self.store.fishing_activity(),active)
        with self.assertRaisesRegex(ValueError,'changed'):
            self.store.update(saved['id'],haul(activity=record(),activityOriginal=record()),lambda _:None)

    def test_manual_haul_and_old_database_remain_supported(self):
        saved=self.store.create(haul(durationMinutes=120),lambda _:None)
        self.assertIsNone(saved['activity']);self.assertEqual(saved['durationMinutes'],120)
        with self.store._connection() as db: db.execute('ALTER TABLE sessions DROP COLUMN session_activity')
        self.assertEqual(SessionStore(self.path).get(saved['id'])['durationMinutes'],120)

    def test_overlap_outside_future_and_open_breaks_are_rejected(self):
        for breaks in [
            [{'startedAt':activity.iso(at(50)),'endedAt':activity.iso(at(90))},{'startedAt':activity.iso(at(80)),'endedAt':activity.iso(at(100))}],
            [{'startedAt':activity.iso(at(-1)),'endedAt':activity.iso(at(90))}],
            [{'startedAt':activity.iso(at(50)),'endedAt':activity.iso(at(181))}],
            [{'startedAt':activity.iso(at(50)),'endedAt':None}],
            [{'startedAt':activity.iso(at(90)),'endedAt':activity.iso(at(50))}],
        ]:
            with self.subTest(breaks=breaks), self.assertRaises(ValueError): activity.normalize({**record(),'breaks':breaks},now=at(200))
        with self.assertRaises(ValueError): activity.normalize(record(),now=at(100))

    def test_dst_offsets_use_elapsed_time_not_wall_clock(self):
        r={'id':'dst','startedAt':'2026-10-25T02:15:00+02:00','endedAt':'2026-10-25T02:45:00+01:00','breaks':[]}
        self.assertEqual(activity.timing(activity.normalize(r))['durationMinutes'],90)

    def test_short_session_rounding_keeps_real_timestamps(self):
        r=record();r['breaks']=[];r['endedAt']=activity.iso(BASE+timedelta(seconds=10))
        saved=self.store.create(haul(activity=r),lambda _:None)
        self.assertEqual(saved['durationMinutes'],1);self.assertEqual(saved['activity']['endedAt'],r['endedAt'])

    def test_half_minute_rounding_uses_net_time_once(self):
        r=record();r['endedAt']=activity.iso(BASE+timedelta(seconds=150))
        r['breaks']=[{'startedAt':activity.iso(BASE+timedelta(seconds=60)),
                      'endedAt':activity.iso(BASE+timedelta(seconds=90))}]
        saved=self.store.create(haul(activity=r),lambda _:None)
        self.assertEqual(saved['durationMinutes'],2)
        self.assertEqual(saved['excludedMinutes'],1)

    def test_discard_is_explicit_and_does_not_delete_hauls(self):
        self.store.create(haul(durationMinutes=10),lambda _:None)
        self.change('start',0);self.change('discard',10)
        self.assertEqual(len(self.store.list({})),1);self.assertIsNone(self.store.fishing_activity()['session'])

if __name__ == '__main__': unittest.main()
