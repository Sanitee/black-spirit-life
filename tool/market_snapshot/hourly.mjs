import { readFileSync, appendFileSync } from 'node:fs';
import { join } from 'node:path';
import { gunzipSync } from 'node:zlib';
import { pathToFileURL } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';

const minute = 60_000;
const hour = 60 * minute;
const collector = 'market-snapshots.yml';
const workflow = 'actions/workflows/' + collector;
const owner = 'Sanitee/black-spirit-life';

export function slot(at) {
  return Math.floor((at - 15 * minute) / hour) * hour + 15 * minute;
}

export function recoveryDue(parent, now) {
  // A queued timer waking just before quarter past should give cron its turn.
  return Math.max(slot(parent) + hour, slot(now + 3 * minute)) + 2 * minute;
}

export function alreadyChecked(readings, at) {
  return readings.length === 2 && readings.every(ms => Number.isSafeInteger(ms) && ms >= slot(at));
}

async function api(path, body) {
  const response = await fetch('https://api.github.com/repos/' + owner + '/' + path, {
    method: body ? 'POST' : 'GET',
    headers: {
      Authorization: 'Bearer ' + process.env.GH_TOKEN,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'Content-Type': 'application/json',
    },
    body: body && JSON.stringify(body),
    signal: AbortSignal.timeout(20_000),
  });
  if (!response.ok) throw Error(path + ' returned HTTP ' + response.status);
  if (response.status !== 204) return response.json();
}

async function checkSlot(directory) {
  const run = await api('actions/runs/' + process.env.GITHUB_RUN_ID);
  const readings = ['eu', 'na'].map(region => {
    try {
      const file = JSON.parse(gunzipSync(readFileSync(join(directory, region + '.json.gz'))));
      return file.region === region && file.version === 1 && file.coverage?.withListings > 0 ? file.checkedAt : null;
    } catch { return null; }
  });
  const skip = alreadyChecked(readings, Date.parse(run.created_at));
  appendFileSync(process.env.GITHUB_OUTPUT, 'skip=' + skip + '\n');
  if (skip) console.log('Both regional files already cover this hourly check.');
}

async function recover() {
  const parentId = process.env.PARENT_RUN;
  if (!/^\d+$/.test(parentId)) throw Error('Invalid parent run ID');
  const [config, parent, self] = await Promise.all([
    api(workflow), api('actions/runs/' + parentId), api('actions/runs/' + process.env.GITHUB_RUN_ID),
  ]);
  if (config.state !== 'active') return;
  if (parent.workflow_id !== config.id || parent.head_branch !== 'main') throw Error('Wrong parent workflow');
  if (process.env.BOOTSTRAP !== 'true' && Date.now() - Date.parse(self.created_at) < 59 * minute) {
    throw Error('Hourly wait timer was removed or shortened. Backup stopped.');
  }
  const created = Date.parse(parent.created_at);
  const newer = async () => {
    const {workflow_runs: runs} = await api(workflow + '/runs?branch=main&per_page=20');
    return runs.some(run => run.run_number > parent.run_number &&
        (run.status !== 'completed' || run.conclusion === 'success'));
  };
  if (await newer()) { console.log('A newer collection already started.'); return; }
  const delay = recoveryDue(created, Date.now()) - Date.now();
  if (delay > 15 * minute) throw Error('Too early to check this hour.');
  if (delay > 0) await sleep(delay);
  if (await newer() || (await api(workflow)).state !== 'active') return;
  // Respect an intentional schedule change, including removal of the hourly cron.
  const source = await api('contents/.github/workflows/' + collector + '?ref=main');
  if (!/^\s*- cron: '15 \* \* \* \*'\s*$/m.test(Buffer.from(source.content, 'base64').toString('utf8'))) return;
  await api(workflow + '/dispatches', {ref: 'main', inputs: {recovery: 'true'}});
  console.log('Requested the missing hourly market collection.');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.env.GITHUB_REPOSITORY !== owner || process.env.GITHUB_REF !== 'refs/heads/main') throw Error('Unexpected repository or branch');
  if (process.argv[2] === 'slot') await checkSlot(process.argv[3]);
  else if (process.argv[2] === 'recover') await recover();
  else throw Error('Unknown command');
}
