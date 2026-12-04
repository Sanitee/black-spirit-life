"""Run the shipped service twice against synthetic storage, without a desktop profile."""
import json
import os
import socket
import subprocess
import tempfile
import time
import unittest
from datetime import datetime, timezone, timedelta
from pathlib import Path
from urllib.request import Request, urlopen

PAYLOAD = Path(__file__).resolve().parents[1] / 'assets/fish_companion'
TOKEN = 'synthetic-fishing-session-contract-20261112'

class CompiledActivityTest(unittest.TestCase):
    def test_restart_edit_and_atomic_save(self):
        if os.name != 'nt': self.skipTest('Windows service')
        with tempfile.TemporaryDirectory(prefix='bsl-activity-compiled-') as folder:
            scratch=Path(folder)
            def launch():
                with socket.socket() as listener:
                    listener.bind(('127.0.0.1',0));port=listener.getsockname()[1]
                process=subprocess.Popen([str(PAYLOAD/'runtime/fish_companion_service.exe'),
                    '--root',str(PAYLOAD),'--personal-data-root',str(scratch/'personal'),
                    '--reference-cache-root',str(scratch/'cache'),'--port',str(port),
                    '--parent-pid',str(os.getpid()),'--api-token',TOKEN],creationflags=subprocess.CREATE_NO_WINDOW)
                def api(path, method='GET', body=None):
                    req=Request(f'http://127.0.0.1:{port}/api/{path}',method=method,
                        headers={'X-BSL-API-Token':TOKEN,'Content-Type':'application/json'},
                        data=json.dumps(body).encode() if body is not None else None)
                    with urlopen(req,timeout=10) as reply:return json.load(reply)
                for _ in range(100):
                    try:api('fishing-activity');break
                    except OSError:
                        if process.poll() is not None:raise RuntimeError('Service stopped')
                        time.sleep(.1)
                return process,api
            process,api=launch()
            try:
                initial=api('fishing-activity');self.assertIsNone(initial['session'])
                started=api('fishing-activity','PUT',{'revision':0,'action':'start'})
                paused=api('fishing-activity','PUT',{'revision':started['revision'],'action':'pause'})
            finally:process.terminate();process.wait(timeout=10)
            process,api=launch()
            try:
                self.assertEqual(api('fishing-activity'),paused)
                resumed=api('fishing-activity','PUT',{'revision':paused['revision'],'action':'resume'})
                stopped=api('fishing-activity','PUT',{'revision':resumed['revision'],'action':'stop'})
                record=stopped['session'];end=datetime.fromisoformat(record['endedAt'].replace('Z','+00:00'))
                iso=lambda t:t.isoformat().replace('+00:00','Z')
                record['startedAt']=iso(end-timedelta(hours=3))
                record['breaks']=[{'startedAt':iso(end-timedelta(hours=2)),'endedAt':iso(end-timedelta(minutes=90))}]
                revised=api('fishing-activity','PUT',{'revision':stopped['revision'],'action':'edit','session':record})
                body={'activityRevision':revised['revision'],'activityId':record['id'],
                    'method':'rod','style':'afk','zoneName':'Synthetic water',
                    'catches':[{'itemId':8203,'name':'Synthetic fish','count':2,'price':100}]}
                saved=api('sessions','POST',body)
                self.assertEqual(saved['durationMinutes'],150)
                self.assertEqual(saved['excludedMinutes'],30)
                self.assertIsNone(api('fishing-activity')['session'])
                self.assertEqual(api('sessions/'+saved['id'])['activity'],revised['session'])
                self.assertEqual(api('sessions','POST',body)['id'],saved['id'])
                self.assertEqual(len(api('sessions')['sessions']),1)
            finally:process.terminate();process.wait(timeout=10)

if __name__=='__main__':unittest.main()
