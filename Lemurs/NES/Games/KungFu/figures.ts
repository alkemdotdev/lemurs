// Rebuild both SVGs with --write. The default check never changes a file.
import { readFileSync, writeFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import splits from './splits.json' with { type: 'json' };
import catalog from './runs.json' with { type: 'json' };
import cartridge from './cartridge.json' with { type: 'json' };

const format = (value: number) => value.toLocaleString('en-US');
const args = process.argv.slice(2);
const write = args.length === 1 && args[0] === '--write';
const propose = args[0] === '--propose-splits';
const here = (name: string) => new URL(name, import.meta.url);
const baseline = splits.M6908;
const skim = splits.Skim;

// The chart, archive and in-game events must describe the same measurements.
assert.deepEqual(Object.keys(splits).sort(), catalog.runs.map(r => r.id).sort());
type Split = typeof splits.M1358 & { startupPictures?: number };
function checkSplit(id: string, row: Split) {
  for (const values of [row.ready, row.boss, row.stairs, row.health, row.loads, [row.finish, row.rescue]]) {
    assert(Array.isArray(values) && values.every(n => Number.isSafeInteger(n) && n >= 0), id + ': invalid sample');
  }
  if (row.startupPictures !== undefined) assert([0, 2].includes(row.startupPictures), id);
  assert.equal(row.ready.length, 5, id);
  assert.equal(row.stairs.length, 5, id);
  assert.equal(row.boss.length, 5, id);
  assert.equal(row.health.length, 5, id);
  assert.equal(row.loads.length, 4, id);
  row.ready.forEach((start, i) => {
    assert(start < row.boss[i] && row.boss[i] < row.stairs[i], id + ': floor ' + (i + 1));
    if (i < 4) assert(row.stairs[i] < row.loads[i] && row.loads[i] < row.ready[i+1], id + ': load ' + (i + 2));
  });
  assert.equal(row.stairs[4] + 2, row.finish, id);
  assert(row.finish < row.rescue, id);
}
const seen = new Set<string>();
for (const [id, row] of Object.entries(splits)) {
  const run = catalog.runs.find(r => r.id === id)!;
  assert.equal(run.metric, 'game-a', id);
  checkSplit(id, row);
  assert.equal(row.finish - row.ready[0], run.elapsedFrames, id);
  assert.equal(Math.round(run.elapsedFrames * 59_561_000 / 3_579_546), run.elapsedMs, id);
  if (run.replay) {
    assert.equal(run.replay.start, row.ready[0], id);
    // The judge observes 41 consecutive rescue pictures, including the first.
    assert.equal(run.replay.neutralFrames ?? 0, Math.max(0, row.rescue + 40 - run.replay.movieRows), id);
    assert.deepEqual(run.replay.finishes, [row.finish, row.finish], id);
  } else {
    assert(run.excluded && run.reason, id);
  }
  if ('padsSha256' in row) {
    assert.match(row.ramSha256, /^[a-f0-9]{64}$/);
    assert.match(row.padsSha256, /^[a-f0-9]{64}$/);
    assert(!seen.has(row.padsSha256), id + ': duplicate padded input');
    seen.add(row.padsSha256);
  }
}

// A private replay can be checked against the public table without copying
// the input, the ROM or a memory dump into the build.
if (!write && !propose) for (const file of args) {
  const receipt = JSON.parse(readFileSync(file, 'utf8'));
  const run = catalog.runs.find(r => r.replay && r.replay.inputSha256 === receipt.input_sha256);
  assert(run?.replay, 'unreviewed recording');
  const row: Split = splits[run.id as keyof typeof splits];
  for (const [key, value] of Object.entries({
    game_sha256: cartridge.file_sha256, movie_rows: run.replay.movieRows,
    startup_pictures: row.startupPictures ?? (run.id === 'M1358' ? 0 : 2),
    ready: row.ready, boss_defeats: row.boss,
    stairs: row.stairs, health_at_stairs: row.health, floor_loads: row.loads,
    finish: row.finish, rescue: row.rescue, elapsed_frames: run.elapsedFrames, elapsed_ms: run.elapsedMs,
  })) assert.deepEqual(receipt[key], value, run.id + ': ' + key);
  console.log(run.id, run.elapsedFrames, 'frames confirmed');
}

const ink = '#32221b', paper = '#fff2d6', rust = '#a32d1a', gold = '#f3b343';
function render(file: string, height: number, title: string, subtitle: string, body: string) {
  const image = `<svg xmlns="http://www.w3.org/2000/svg" width="800" height="${height}" viewBox="0 0 800 ${height}" role="img" aria-labelledby="title desc">
<title id="title">${title}</title><desc id="desc">${subtitle}</desc>
<rect width="800" height="${height}" fill="${paper}"/>
<path d="M0 0H800V9H0Z" fill="${rust}"/>
<g fill="${ink}" font-family="Arial, sans-serif" font-size="20">
<text x="30" y="55" font-size="31" font-weight="700">${title}</text>
<text x="30" y="88">${subtitle}</text>
${body}
</g>
</svg>
`;
  if (write) writeFileSync(here(file), image);
  else assert.equal(readFileSync(here(file), 'utf8'), image, file + ' needs regeneration');
}

const stops = (r: typeof skim) => [...r.ready, r.finish];
const lead = stops(skim).map((time, i) => stops(baseline)[i] - baseline.ready[0] - (time - skim.ready[0]));
const gain = lead.slice(1).map((total, i) => total - lead[i]);
const gainRows = gain.map((delta, i) => {
  const y = 166 + i*54;
  const width = delta * 4;
  return `<g transform="translate(0 ${y})">
<text x="30" y="6" font-weight="700">Floor ${i+1}</text>
<path d="M126 0H452" stroke="#e7d6b6" stroke-width="24"/>
${width ? `<rect x="126" y="-12" width="${width}" height="24" fill="${i%2 ? ink : rust}"/>` : `<circle cx="126" r="6" fill="${ink}"/>`}
<text x="590" y="6" text-anchor="end">${delta ? format(delta)+' frames' : 'Tied'}</text>
<text x="765" y="6" text-anchor="end" font-weight="700">${format(lead[i+1])} frames</text>
</g>`;
});
render('gains.svg', 425, 'Kung Fu · Time saved by floor',
  'NTSC Game A · 3:30.287 run against TASVideos 6908M',
  `<path d="M30 144H770M630 108V404" stroke="${ink}" opacity=".35"/>
<text x="126" y="130">Frames saved on this floor</text>
<text x="765" y="130" text-anchor="end">Total lead</text>
${gainRows.join('\n')}`);

// Native QuickNES picture measurements. See README for the sampling rectangle.
const window = [
  [83, 2, 680], [81, 2, 680], [80, 2, 642], [80, 3, 645],
  [80, 3, 720], [80, 3, 0], [80, 3, 0], [80, 3, 0],
];
const start = 13120;
assert.equal(start + window.findIndex(([, mode]) => mode === 3), skim.stairs[4]);
assert.equal(start + window.findIndex(([, , pixels]) => pixels === 0), skim.finish);
const columns = window.map(([x, mode, pixels], i) => {
  const frame = i + start, center = 184 + 78 * i;
  const h = Math.round(pixels * 0.14);
  return `<g transform="translate(${center} 0)" text-anchor="middle" font-size="18">
${frame === skim.finish ? `<rect x="-39" y="108" width="78" height="256" fill="${gold}"/>` : ''}
<text y="139" font-weight="700">${format(frame)}</text>
<text y="178">${x} px</text>
<rect x="-38" y="193" width="76" height="34" fill="${mode === 3 ? rust : ink}"/>
<text y="216" fill="${paper}">${mode === 3 ? 'Stairs' : 'Play'}</text>
<rect x="-17" y="${352-h}" width="34" height="${h}" fill="${rust}" opacity=".92"/>
<text y="${344-h}" font-weight="700">${pixels}</text>
</g>`;
});
render('exit.svg', 404, 'Kung Fu · When the last enemies disappear',
  'NTSC Game A · 3:30.287 run · One column per picture after Mr. X falls',
  `<text x="28" y="139">Frame</text><text x="28" y="178">Thomas’s X</text>
<text x="28" y="216">Mode</text><text x="28" y="302">Foreground</text><text x="28" y="326">pixels</text>
${columns.join('\n')}
<path d="M145 352H769" stroke="${ink}"/>
<text x="30" y="387">Stairs start on frame ${format(skim.stairs[4])}. The visible timer stops on frame ${format(skim.finish)}.</text>`);

// The shared ledger holds scores. Export only the game's measured split
// counters beside it, without reserializing earlier rows or copying inputs.
if (propose) {
  assert.equal(args.length, 4, 'expected --propose-splits GRADE.json PROPOSAL.json NEW-SPLITS.json');
  const grade = JSON.parse(readFileSync(args[1], 'utf8'));
  const {status, run, verification: v} = JSON.parse(readFileSync(args[2], 'utf8'));
  assert(status === 'proposal' && grade.status === 'candidate', 'expected grade and submit JSON');
  assert(v.game === 'nes/kungfu' && v.category === 'game-a' && v.game_sha256 === cartridge.file_sha256);
  const id = run.id;
  assert(typeof id === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9_-]*$/.test(id) && !Object.hasOwn(splits, id),
    'expected a new run ID');
  for (const key of ['game', 'category', 'input_sha256', 'game_sha256', 'input_frames', 'start_row',
    'finish_frame', 'confirmation_row', 'neutral_frames', 'value', 'score_ms', 'profile', 'revision', 'rule_version']) {
    assert(grade[key] !== undefined && grade[key] === v[key], 'proposal disagrees with grade on ' + key);
  }
  const row: Split = {
    ready: grade.ready, boss: grade.boss_defeats, stairs: grade.stairs, health: grade.health_at_stairs,
    loads: grade.floor_loads, finish: grade.finish, rescue: grade.rescue, startupPictures: grade.startup_pictures,
  };
  assert(row.startupPictures !== undefined);
  checkSplit(id, row);
  assert.equal(run.replay.inputSha256, v.input_sha256);
  assert.equal(row.ready[0], v.start_row);
  assert.equal(row.finish, v.finish_frame);
  assert.equal(row.rescue + 40, v.confirmation_row);
  assert.equal(row.finish - row.ready[0], run.elapsedFrames);
  const existing = readFileSync(here('splits.json'), 'utf8').trimEnd();
  assert(existing.endsWith('}'));
  const next = existing.slice(0, -1).trimEnd() + ',\n  ' + JSON.stringify(id) + ': ' + JSON.stringify(row) + '\n}\n';
  writeFileSync(args[3], next, {flag: 'wx'});
}
