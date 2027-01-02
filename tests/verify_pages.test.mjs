import { test } from 'node:test';
import assert from 'node:assert/strict';
import { verifyPages } from '../infra/verify_pages.mjs';

const expected = 'a'.repeat(40);
const other = 'b'.repeat(40);
const instant = async () => {};

test('wait for the exact revision and retry a transient smoke failure', async () => {
  let attempts = 0, checks = 0;
  const get = async url => {
    if (url instanceof URL) {
      assert.equal(String(url), 'https://lemurs.alkem.dev/nes-debugger.json');
      attempts++;
      if (attempts === 1) return { revision: other };
      if (attempts === 2) throw Error('timed out');
      return { revision: expected };
    }
    return { sha: expected };
  };
  const smoke = revision => {
    assert.equal(revision, expected);
    if (++checks === 1) throw Error('stale module');
  };
  assert.equal(await verifyPages(expected, get, smoke, instant), 'verified');
  assert.equal(attempts, 4);
  assert.equal(checks, 2);
});

test('only a later main deployment supersedes the live check', async () => {
  let state = 'behind';
  const get = async url => {
    if (url instanceof URL) return { revision: other };
    if (url.endsWith('/commits/main')) return { sha: other };
    assert.ok(url.endsWith('/compare/' + expected + '...' + other));
    return { status: state };
  };
  let checks = 0;
  const smoke = () => { checks++; };
  await assert.rejects(verifyPages(expected, get, smoke, instant), /Still serving/);
  state = 'ahead';
  assert.equal(await verifyPages(expected, get, smoke, instant), 'superseded');
  assert.equal(checks, 0);
});

test('reject stale, invalid and missing revisions and persistent asset failures', async () => {
  await assert.rejects(verifyPages('', instant, instant, instant), /Missing production revision/);
  await assert.rejects(verifyPages(expected, async () => ({}), instant, instant), /Invalid live revision/);
  await assert.rejects(verifyPages(expected, async () => ({ revision: expected }),
    () => { throw Error('wrong pixels'); }, instant), /wrong pixels/);
});
