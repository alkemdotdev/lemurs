// Only the on-screen readings and controller cues around the six edits.
// Never serialize the input recording, the trace, or RAM into the site.
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
import { fields, trials, type Trace } from './experiments.ts';
import { proof } from './checks.ts';
import splits from '../splits.json' with { type: 'json' };

const job = process.argv[2];
assert(job && /^[a-zA-Z0-9-]+$/.test(job), 'Expected a capture job name');
const read = (name: keyof typeof trials): Trace => {
  const src = JSON.parse(readFileSync(`.local/kungfu/${job}/raw/${name}/trace.json`, 'utf8'));
  const spec = trials[name];
  assert.deepEqual(
    [src.fields, src.first, src.last, src.rows.length, src.rgbaSha256],
    [fields, spec.first, spec.last, spec.last - spec.first + 1, proof[name]],
    name,
  );
  return src;
};
const original = read('skim');
const inputs = Buffer.from(original.rows.map((row) => row[0]));
const sha = (data: Buffer) => createHash('sha256').update(data).digest('hex');
assert.equal(sha(inputs), splits.Skim.padsSha256);
const attacks = [
  [1740, 2000],
  [4215, 4320],
  [7285, 7360],
  [9815, 9902],
  [12870, 13125],
];
const keys = ['A', 'B', 'Select', 'Start', 'Up', 'Down', 'Left', 'Right'];
const button = (pad: number) =>
  keys
    .filter((_, i) => pad & (1 << i))
    .reverse()
    .join(' + ') || 'Released';

function track(name: keyof typeof trials) {
  const src = name === 'skim' ? original : read(name);
  const expected = Buffer.from(inputs.subarray(0, src.last));
  for (const [frame, before, after] of trials[name].edits) {
    assert.equal(expected[frame - 1], before);
    expected[frame - 1] = after;
  }
  assert.equal(sha(expected), src.padsThroughLastSha256);
  const changes: unknown[][] = [];
  let previous = '';
  for (const [index, [pad, floor, mode, lives, hp, boss, x]] of src.rows.entries()) {
    const frame = src.first + index;
    assert.equal(pad, expected[frame - 1], name + ' at ' + frame);
    const fight = attacks.some(([a, b]) => frame >= a && frame <= b);
    const state =
      frame < 9
        ? 'Power-on'
        : mode === 6
          ? 'Rescue'
          : mode === 2 && hp > 48
            ? 'Knocked down'
            : mode === 2
              ? 'In play'
              : mode === 1
                ? 'Ready'
                : mode === 3
                  ? 'Stairs'
                  : 'Bonus';
    const reading = [
      frame < 9 ? state : 'Floor ' + (floor + 1) + ' · ' + state,
      fight ? button(pad) : null,
      mode === 2 && hp > 48 ? 'Hit' : (mode === 2 || mode === 3) && hp <= 48 ? hp + ' HP' : null,
      mode === 2 && boss <= 48 ? boss + ' HP' : boss >= 240 && frame > 9 && mode !== 1 ? 'KO' : null,
      fight && (mode === 2 || mode === 3) && x < 4096 ? x.toLocaleString('en-US') + ' px' : null,
      lives < 10 ? lives : null,
    ];
    const key = JSON.stringify(reading);
    if (key !== previous) changes.push([frame, ...reading]);
    previous = key;
  }
  return { first: src.first, last: src.last, changes };
}

const timelines = Object.fromEntries(
  (Object.keys(trials) as (keyof typeof trials)[]).map((id) => [id === 'skim' ? 'run' : id, track(id)]),
);
// Only the displayed samples. X alone cannot distinguish the two carry states.
const frames = [7292, 7312, 7313, ...Array.from({ length: 9 }, (_, i) => 7340 + i)];
const walking = frames.map((frame) => {
  const [, floor, mode, , , , x, fraction] = original.rows[frame - 1];
  assert.deepEqual([floor, mode], [2, 2]);
  return { frame, x, fraction };
});
for (const [name, content] of Object.entries({ events: timelines, walking })) {
  const path = new URL(name + '.json', import.meta.url);
  const bytes = JSON.stringify(content) + '\n';
  if (process.argv[3] === '--check')
    assert.equal(readFileSync(path, 'utf8'), bytes, name + ' readings have changed');
  else writeFileSync(path, bytes);
}
