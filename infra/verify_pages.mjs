// Run in site/ after the production build. This never starts or changes a deployment.
import { execFileSync } from 'node:child_process';
import { setTimeout as wait } from 'node:timers/promises';
import { manifest } from '../site/scripts/debugger-build.ts';

const origin = 'https://lemurs.alkem.dev';
const repo = 'https://api.github.com/repos/alkemdotdev/lemurs';

async function read(url) {
  const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(10000) });
  if (!response.ok) throw Error(`${url} returned HTTP ${response.status}`);
  return response.json();
}

function verify(expected) {
  execFileSync(process.execPath, ['scripts/smoke.ts', origin], {
    stdio: 'inherit', timeout: 60000, env: { ...process.env, CF_PAGES_COMMIT_SHA: expected },
  });
}

// The public manifest can lag the GitHub push. Only a different, current
// main commit on the public host can supersede this check.
export async function verifyPages(expected, get = read, smoke = verify, delay = wait) {
  if (!/^[a-f0-9]{40}$/.test(expected)) throw Error('Missing production revision');
  let reason = 'No production manifest';
  for (let attempt = 0; attempt < 18; attempt++) {
    if (attempt) await delay(10000);
    try {
      const { revision } = await get(new URL('/' + manifest, origin));
      if (revision === expected) {
        await smoke(expected);
        return 'verified';
      }
      if (!/^[a-f0-9]{40}$/.test(revision)) throw Error('Invalid live revision');
      if (attempt % 3 === 0 && (await get(repo + '/commits/main')).sha === revision) {
        const comparison = await get(repo + '/compare/' + expected + '...' + revision);
        if (comparison.status === 'ahead') return 'superseded';
      }
      reason = `Still serving ${revision}`;
    } catch (error) {
      reason = error.message;
    }
  }
  throw Error(`Could not verify ${expected}. ${reason}`);
}

if (import.meta.main) {
  const expected = process.env.GITHUB_SHA;
  if (execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim() !== expected) {
    throw Error('Expected a checkout of the exact push revision');
  }
  const state = await verifyPages(expected);
  console.log(state === 'verified' ? 'Verified production assets.' : 'A newer main commit is already live.');
}
