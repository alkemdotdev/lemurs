import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { readProfile, render } from './profile_charts.ts';
import { figures } from '../benchmarks/replay/render.ts';

const batches = [
  { first: 1, last: 2, advance_ns: 1_500_000, judge_ns: 500_000 },
  { first: 3, last: 3, advance_ns: 3_000_000, judge_ns: 0 },
];
const fixture = { version: 1, engine: 'native', recording: 'demo', pictures: 3, batch_size: 2, batches };

test('weight the shorter last batch by picture count and preserve measured intervals', () => {
  const { timeline, breakdown, trace } = render(fixture);
  assert.match(render({ ...fixture, headless: true }).timeline, /Lemurs native · Headless/);
  assert.match(timeline, /600 frames\/s/);
  assert.match(timeline, /1 of 2 intervals reached 10×/);
  assert.match(timeline, /Slowest · Frame 3 · 333 frames\/s/);
  assert.match(breakdown, /90.00%/);
  assert.match(breakdown, /10.00%/);
  const events = trace.traceEvents.filter((e) => e.ph === 'X');
  assert.equal(events.length, 2);
  for (const [i, event] of events.entries()) {
    assert.ok('ts' in event);
    assert.equal(event.ts, [0, 2000][i]);
    assert.equal(event.dur, [2000, 3000][i]);
    assert.equal(event.args.judge_ns, batches[i].judge_ns);
  }
});

test('one tiny interval, a zero component and a fast trace produce valid scales and XML', () => {
  const data = {
    ...fixture,
    pictures: 1,
    batches: [{ first: 1, last: 1, advance_ns: 0, judge_ns: 1234 }],
  };
  const { timeline, breakdown } = render(data);
  assert.doesNotMatch(timeline + breakdown, /NaN|Infinity|undefined/);
  assert.match(breakdown, /&lt;1ms/);
  assert.match(breakdown, />100%<\/text>/);
  assert.deepEqual(render(data), render(data));
});

test('invalid clocks, missing pictures, duplicate ranges and unsafe totals are rejected', () => {
  for (const patch of [
    { version: 2 },
    { engine: 'unknown' },
    { engine: 'constructor' },
    { headless: 'true' },
    { recording: '<script>' },
    { batch_size: 0 },
    { pictures: 2 },
    { batches: [batches[0], batches[0]] },
    { batches: [{ ...batches[0], last: 1 }, batches[1]] },
    { batches: [batches[0], { ...batches[1], advance_ns: 0 }] },
    { batches: [batches[0], { ...batches[1], judge_ns: -1 }] },
    { batches: [batches[0], { ...batches[1], judge_ns: 0.5 }] },
    { batches: [batches[0], { ...batches[1], judge_ns: Number.MAX_SAFE_INTEGER }] },
  ])
    assert.throws(() => readProfile({ ...fixture, ...patch }));
});

test('CLI emits only chart and trace data, without private fields or file paths', () => {
  const root = mkdtempSync(join(tmpdir(), 'lemurs-profile-'));
  try {
    const src = join(root, 'sensitive.json');
    const script = import.meta.dirname + '/profile_charts.ts';
    const launch = () => spawnSync(process.execPath, [script, src, root], { encoding: 'utf8' });
    writeFileSync(
      src,
      JSON.stringify({
        ...fixture,
        private: 'secret',
        batches: batches.map((b) => ({ ...b, input: 'secret' })),
      }),
    );
    const result = launch();
    assert.equal(result.status, 0, result.stderr);
    for (const file of ['timeline.svg', 'breakdown.svg', 'trace.json']) {
      const content = readFileSync(join(root, file), 'utf8');
      assert.doesNotMatch(content, /secret|sensitive/);
      assert.ok(!content.includes(root));
      if (file.endsWith('.json')) assert.deepEqual(JSON.parse(content), render(fixture).trace);
    }
    writeFileSync(src, 'not JSON: secret');
    const bad = launch();
    assert.equal(bad.status, 1);
    assert.doesNotMatch(bad.stderr, /secret|sensitive/);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('each chart names the run, mode and metric in the image itself', () => {
  for (const [recording, name] of [
    ['elian', 'Any%'],
    ['elite', 'Any%'],
    ['elite-plus', 'Any%'],
    ['ratnes', 'Any%'],
    ['M1715', 'Any% (no ACE)'],
    ['M3728', 'Warpless'],
  ]) {
    for (const headless of [true, false]) {
      const profile = render({ ...fixture, recording, headless });
      const context = 'NTSC NES · Lemurs native · ' + (headless ? 'Headless' : 'Full video');
      for (const [metric, svg] of [
        ['time', profile.breakdown],
        ['speed', profile.timeline],
      ]) {
        const heading = 'Super Mario Bros. ' + name + ' replay ' + metric;
        assert.ok(svg.includes('>' + heading + '</text>'));
        assert.ok(svg.includes('>' + context));
        assert.ok(svg.includes('<title id="title">' + heading + ' · ' + context));
      }
    }
  }
});

test('distinguish event-driven timings from Lean comparisons in every output', () => {
  for (const [engine, label] of [
    ['event-driven', 'Lemurs event-driven'],
    ['compare-event-driven', 'Lemurs Lean + event-driven'],
  ]) {
    const { timeline, breakdown, trace } = render({ ...fixture, engine, recording: 'M3728' });
    for (const svg of [timeline, breakdown]) {
      assert.ok(svg.includes('>NTSC NES · ' + label + ' · Full video'));
    }
    assert.deepEqual(trace.traceEvents[0].args, { name: 'M3728 · ' + engine });
  }
});

test('all published figures match the reviewed measurements and credits', () => {
  const read = (name: string) =>
    readFileSync(join(import.meta.dirname, '../benchmarks/replay', name), 'utf8');
  const assets = figures();
  assert.equal(Object.keys(assets).length, 18);
  assert.match(assets['event-driven-any.svg'], />Super Mario Bros. Any% replay time</);
  assert.match(assets['event-driven-any.svg'], /NTSC NES · Full video · Lemurs native = 1.00×/);
  assert.match(assets['event-driven-any-breakdown.svg'], /NTSC NES · Lemurs event-driven/);
  for (const [name, svg] of Object.entries(assets)) {
    assert.equal(svg, read(name), name);
    assert.ok(read('media.toml').includes('"' + name + '"'), name);
  }
  assert.match(assets['slow-run.svg'], /Earlier run under load/);
  assert.match(assets['hotspots.svg'], /Super Mario Bros. Warpless emulator activity/);
  assert.match(assets['speed.svg'], /Full video · Three runs per category/);
});
