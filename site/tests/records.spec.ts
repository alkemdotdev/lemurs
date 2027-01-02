import { expect, test } from '@playwright/test';
import { catalogs, checkGame } from '../scripts/check-records';
import { clock, formatResult, readRecords, withCategories } from '../src/lib/records';

const url = 'https://example.org/';
const metric = { id: 'any', category: 'Any', version: 'NTSC', label: 'Movie time',
  rule: 'Finish the game.', direction: 'min', unit: 'ms', clock: 'movie' };
const first = { id: 'r1', date: '2026-02-04', metric: 'any', authors: ['Example'],
  movieFrames: 60, movieMs: 1000, url, reason: 'Private recording' };
const snapshot = { asOf: '2026-02-05', review: url, metrics: [metric], runs: [first] };
const replay = { inputSha256: 'a'.repeat(64), emulator: 'Test core', movieRows: 60, start: 5, finishes: [55, 55] };
function sources(...leaders: string[]) {
  return [url, 'https://example.net/'].map(url => ({ name: url, url, leaders, note: 'Test source' }));
}

test('keep the fastest report separate from the best reproducible starting inputs', () => {
  const runs = [first,
    { ...first, id: 'r2', movieFrames: 65, movieMs: 1083, replay: {...replay, movieRows: 65}, reason: undefined },
    { ...first, id: 'r3', movieFrames: 66, movieMs: 1100, replay: {...replay, movieRows: 66, inputSha256: 'c'.repeat(64)}, reason: undefined },
    { ...first, id: 'r4', movieFrames: 65, movieMs: 1083, replay: {...replay, movieRows: 65, inputSha256: 'b'.repeat(64)}, reason: undefined },
    { ...first, id: 'history', excluded: true, movieFrames: 50, movieMs: 833, reason: 'Different historical rules' }];
  const input = { ...snapshot, sources: sources('r1','r2','r3','r4'), runs };
  const [m] = readRecords(input).records;
  expect(m.best.id).toBe('r1');
  expect(m.seeds.map(r => r.id)).toEqual(['r2','r4']);
  expect(m.rows).toHaveLength(5);
  expect(readRecords({ ...snapshot, sources: sources('r1') }).records[0].seeds).toEqual([]);
});

test('a single import, a duplicate host or inconsistent finishes cannot promote a seed', () => {
  const input = { ...snapshot, runs: [{ ...first, replay, reason: undefined }] };
  const [one] = sources('r1');
  expect(() => readRecords({ ...input, sources: [] })).toThrow(/missing source review/);
  expect(() => readRecords({ ...input, sources: [one] })).toThrow(/another source/);
  expect(() => readRecords({ ...input, sources: [one, {...one, url: url + 'mirror'}] })).toThrow(/another source/);
  expect(() => readRecords({ ...input, sources: sources('missing') })).toThrow(/Unknown source leader/);
  expect(() => readRecords({ ...input, sources: sources('r1'),
    runs: [{ ...input.runs[0], replay: { ...replay, finishes: [63,64] } }] })).toThrow(/inconsistent finishes/);
});

test('reject omitted contenders, duplicate inputs and clocks that reverse the ranking', () => {
  const a = { ...first, replay, reason: undefined };
  const b = { ...a, id: 'r2' };
  const input = { ...snapshot, sources: sources('r1', 'r2') };
  expect(() => readRecords({ ...input, runs: [a, b] })).toThrow(/duplicate input/);
  expect(() => readRecords({ ...input, runs: [a, { ...b, movieFrames: 59 }] })).toThrow(/movie length/);
  expect(() => readRecords({ ...input, sources: sources('r1'), runs: [first, b] })).toThrow(/missing source/);
  expect(() => readRecords({ ...input, runs: [first, { ...first, id: 'r2', movieFrames: 61, movieMs: 999 }] }))
    .toThrow(/conflicting frame counts/);
});

test('validate the measured interval independently of the movie length', () => {
  const input = { ...snapshot, sources: sources('r1'), metrics: [{ ...metric, clock: 'elapsed' }] };
  expect(() => readRecords(input)).toThrow(/wrong clock/);
  const { movieFrames, movieMs, ...meta } = first;
  const elapsed = { ...meta, elapsedMs: movieMs, elapsedFrames: movieFrames, reason: undefined,
    replay: { ...replay, movieRows: 70, finishes: [64, 64] } };
  expect(readRecords({ ...input, runs: [elapsed] }).records[0].best.frames).toBe(60);
  expect(() => readRecords({ ...input, runs: [{ ...elapsed, elapsedFrames: 59 }] })).toThrow(/elapsed frame count/);
});

test('rank within a category and version, independent of submission order', () => {
  const metrics = [metric, { ...metric, id: 'pal', version: 'PAL' },
    { ...metric, id: 'coins', label: 'Coins', direction: 'max', unit: 'coins' }];
  const count = { ...first, metric: 'coins', evidence: url };
  const { records, results, version } = readRecords({ ...snapshot, metrics,
    sources: sources('r1','r2','r3','r4','r5','r6'), runs: [
    first, { ...first, id: 'r2', movieFrames: 59, movieMs: 983, date: '2026-02-03' },
    { ...first, id: 'r3', metric: 'pal', movieMs: 900 },
    { ...count, id: 'r4', value: 9, movieFrames: 48, movieMs: 800 },
    { ...count, id: 'r5', value: 10, movieFrames: 120, movieMs: 2000 },
    { ...count, id: 'r6', value: 10, movieFrames: 114, movieMs: 1900, date: '2026-02-05' },
  ] });
  expect(version).toBeUndefined();
  expect(records.map(m => m.best.id)).toEqual(['r2', 'r3', 'r6']);
  expect(results[0].id).toBe('r6');
  expect(results.at(-1)?.id).toBe('r2');
  expect(readRecords({ ...snapshot, runs: [], sources: [] }).records).toEqual([]);
});

test('time between picture edges excludes the stop picture even after the last input', () => {
  const { movieFrames, movieMs, ...meta } = first;
  const run = { ...meta, reason: undefined, elapsedFrames: movieFrames - 1, elapsedMs: movieMs - 17,
    replay: { ...replay, finishes: [64,64], neutralFrames: 4 } };
  const input = { ...snapshot, metrics: [{ ...metric, clock: 'edges' }], sources: sources('r1') };
  expect(readRecords({ ...input, runs: [run] }).records[0].seeds[0].frames).toBe(59);
  for (const neutralFrames of [undefined, 3]) {
    expect(() => readRecords({ ...input, runs: [{ ...run, replay: { ...run.replay, neutralFrames } }] })).toThrow(/inconsistent finishes/);
  }
  expect(() => readRecords({ ...input, metrics: [{ ...metric, clock: 'elapsed' }], runs: [run] })).toThrow(/unexpected neutral/);
  expect(() => readRecords({ ...input, runs: [{ ...run, elapsedFrames: 60 }] })).toThrow(/elapsed frame count/);
  expect(() => readRecords({ ...input, runs: [first] })).toThrow(/wrong clock/);
});

test('reject ambiguous times, duplicate anchors and counts without evidence', () => {
  const check = (...runs: unknown[]) => () => readRecords({ ...snapshot, sources: sources('r1'), runs });
  expect(check(first, first)).toThrow(/Duplicate/);
  expect(check({ ...first, id: metric.id })).toThrow(/Duplicate/);
  expect(check({ ...first, date: '2026-02-06' })).toThrow(/after the snapshot/);
  expect(check({ ...first, metric: 'missing' })).toThrow(/unknown metric/);
  expect(check({ ...first, value: 800 })).toThrow(/duplicate time/);
  expect(() => readRecords({ ...snapshot, sources: sources('r1'), metrics: [{ ...metric, unit: 'coins' }],
    runs: [{ ...first, value: 2 }] })).toThrow(/evidence/);
});

test('display exact recording times, including a carry into the hour', () => {
  expect([0, 83, 59999, 60000, 3600000].map(clock))
    .toEqual(['0:00.000', '0:00.083', '0:59.999', '1:00.000', '1:00:00.000']);
  expect(formatResult(0, 'coins')).toBe('0 coins');
  expect(formatResult(1, 'presses')).toBe('1 press');
  expect(formatResult(1431, 'coins')).toBe('1,431 coins');
});

const cartridge = { file_sha256: '1'.repeat(64), payload_sha256: '2'.repeat(64), mapper: 0 };

function game(row: unknown, rule = metric) {
  return { cartridge, runs: { ...snapshot, sources: sources('r1'), metrics: [rule], runs: [row] } };
}

function movie(frames = 60, finish = 55) {
  return game({ ...first, movieFrames: frames, movieMs: Math.round(frames * 1000 / 60), reason: undefined,
    replay: { ...replay, movieRows: frames, finishes: [finish, finish] } });
}

function elapsed(start: number, frames: number) {
  const { movieFrames, movieMs, ...meta } = first;
  const finish = start + frames - 1;
  return game({ ...meta, elapsedFrames: frames, elapsedMs: Math.round(frames * 1000 / 60), reason: undefined,
    replay: { ...replay, start, movieRows: finish + 10, finishes: [finish, finish] } },
    { ...metric, clock: 'elapsed' });
}

test('replay observations must fall inside the recorded input', () => {
  expect(() => checkGame(undefined, elapsed(0, 60))).toThrow(/start outside/);
  expect(() => checkGame(undefined, movie(60, 61))).toThrow(/inconsistent finishes/);
  expect(() => checkGame(undefined, movie(60, 4))).toThrow(/inconsistent finishes/);
  expect(() => checkGame(undefined, movie(60, 60))).not.toThrow();
});

test('protect movie length and victory even when a shorter input finishes later', () => {
  const before = movie();
  expect(() => checkGame(before, movie(59, 54))).not.toThrow();
  expect(() => checkGame(before, movie())).not.toThrow();
  expect(() => checkGame(before, movie(61, 54))).toThrow(/ranks below/);
  expect(() => checkGame(before, movie(59, 56))).toThrow(/victory moved from frame 55 to frame 56/);
  const shorter = { ...first, id: 'shorter', reason: undefined, movieFrames: 59, movieMs: 983,
    replay: { ...replay, movieRows: 59, inputSha256: 'b'.repeat(64), finishes: [56, 56] } };
  const runs = { ...before.runs, runs: [...before.runs.runs, shorter], sources: sources('r1', 'shorter') };
  expect(() => checkGame(before, { cartridge, runs })).toThrow(/victory moved/);
});

test('a slower victory cannot replace the earliest of two tied leaders', () => {
  const a = { ...first, reason: undefined, replay };
  const b = { ...a, id: 'r2', replay: { ...replay, inputSha256: 'b'.repeat(64), finishes: [53, 53] } };
  const tied = { cartridge, runs: { ...snapshot, sources: sources('r1', 'r2'), runs: [a, b] } };
  expect(() => checkGame(tied, movie(60, 53))).not.toThrow();
  expect(() => checkGame(tied, movie(60, 54))).toThrow(/victory moved from frame 53/);
  expect(() => checkGame(tied, { ...tied, runs: { ...tied.runs, runs: [b, a] } })).not.toThrow();
});

test('elapsed rankings use only the inclusive interval, even when setup takes longer', () => {
  const before = elapsed(5, 60);
  expect(() => checkGame(before, elapsed(20, 60))).not.toThrow();
  expect(() => checkGame(before, elapsed(20, 59))).not.toThrow();
  expect(() => checkGame(before, elapsed(1, 61))).toThrow(/ranks below/);
});

test('new categories can coexist with private reports and reviewed inputs', () => {
  const publicRun = { ...first, reason: undefined, replay };
  const privateRun = { ...first, id: 'private', movieFrames: 59, movieMs: 983 };
  const before = { cartridge, runs: { ...snapshot, sources: sources('r1', 'private'), runs: [privateRun, publicRun] } };
  const extra = { ...publicRun, id: 'r2', metric: 'pal' };
  const after = { cartridge, runs: { ...snapshot, metrics: [metric, { ...metric, id: 'pal', version: 'PAL' }],
    sources: sources('r1', 'r2'), runs: [publicRun, extra] } };
  expect(() => checkGame(undefined, before)).not.toThrow();
  expect(() => checkGame(before, after)).not.toThrow();
  expect(() => checkGame(before, undefined)).toThrow(/missing reviewed replay/);
  expect(() => checkGame(before, game(first))).toThrow(/missing reviewed replay/);
  expect(() => checkGame(after, before)).toThrow(/pal: missing reviewed replay/);
});

test('an accepted category keeps the same rules and cartridge', () => {
  const before = movie();
  const run = { ...first, reason: undefined, replay };
  expect(() => checkGame(before, elapsed(1, 60))).toThrow(/changed clock/);
  for (const [field, value] of Object.entries({ rule: 'Another finish', category: 'Warpless', version: 'PAL', direction: 'max' })) {
    expect(() => checkGame(before, game(run, { ...metric, [field]: value }))).toThrow('changed ' + field);
  }
  const coins = (value: number) => game({ ...run, value, evidence: url }, { ...metric, unit: 'coins', direction: 'max' });
  expect(() => checkGame(before, coins(1))).toThrow(/changed unit/);
  expect(() => checkGame(coins(1), coins(2))).not.toThrow();
  expect(() => checkGame(coins(2), coins(1))).toThrow(/ranks below/);
  for (const field of ['file_sha256', 'payload_sha256', 'mapper']) {
    const changed = { ...cartridge, [field]: field === 'mapper' ? 4 : 'f'.repeat(64) };
    expect(() => checkGame(before, { ...before, cartridge: changed })).toThrow('Cartridge changed ' + field);
  }
});

const category = {
  display_name: 'Any', timing: 'NTSC', rule_version: 1, revision: 'world', grader: 'finish',
  label: 'Movie time', clock: 'movie', unit: 'ms', score_unit: 'frames', direction: 'min', rule: 'Finish the game.',
};
const { metrics: _legacyMetrics, ...ledger } = movie().runs;

test('category order affects display only and must contain each slug once', () => {
  const categories = { warpless: { ...category, display_name: 'Warpless' }, any: category };
  const reorder = (category_order?: string[]) => withCategories(ledger, { categories, site: { category_order } });
  expect(reorder().metrics.map(m => m.id)).toEqual(['any', 'warpless']);
  expect(reorder(['warpless', 'any']).metrics.map(m => m.id)).toEqual(['warpless', 'any']);
  for (const order of [['warpless'], ['any', 'any'], ['any', 'unknown']]) {
    expect(() => reorder(order)).toThrow(/category_order/);
  }
  expect(() => withCategories(movie().runs, { categories })).toThrow(/metrics/);
});

const folder = 'Lemurs/Test/Games/Example';
function registered() {
  return new Map([
    ['Lemurs/platforms.toml', '[platforms.test]\nmanifest = "Test/platform.toml"'],
    ['Lemurs/Test/platform.toml', '[games.example]\nmanifest = "Games/Example/game.toml"'],
    [folder + '/game.toml', '[revisions]\nworld = "cart.json"\nother = "cart.json"\n[categories.any]\n'
      + Object.entries(category).map(([key, value]) => key + ' = ' + JSON.stringify(value)).join('\n')],
    [folder + '/runs.json', JSON.stringify(ledger)],
    [folder + '/cart.json', JSON.stringify(cartridge)],
  ]);
}

function load(files: Map<string, string>) {
  return catalogs(new Map(Array.from(files, ([path, content]) => [path, () => content]))).get(folder);
}

test('migrate a reviewed ledger and protect its rules even with identical runs.json', () => {
  const legacy = load(new Map([
    [folder + '/cartridge.json', JSON.stringify(cartridge)],
    [folder + '/runs.json', JSON.stringify(movie().runs)],
  ]));
  const before = load(registered());
  expect(before?.id).toBe('test/example');
  expect(() => checkGame(legacy, before)).not.toThrow();
  for (const [from, to, message] of [
    ['Finish the game.', 'Finish one stage.', 'changed rule'],
    ['clock = "movie"', 'clock = "elapsed"', 'wrong clock'],
    ['rule_version = 1', 'rule_version = 2', 'changed rule_version'],
    ['revision = "world"', 'revision = "other"', 'changed revision'],
    ['grader = "finish"', 'grader = "partial"', 'changed grader'],
    ['score_unit = "frames"', 'score_unit = "ms"', 'changed score_unit'],
    ['categories.any', 'categories.other', 'unknown metric'],
  ]) {
    const files = registered();
    const path = folder + '/game.toml';
    files.set(path, files.get(path)!.replace(from, to));
    expect(() => checkGame(before, load(files))).toThrow(message);
  }
  const ungraded = registered();
  const file = folder + '/game.toml';
  ungraded.set(file, ungraded.get(file)!.replace('grader = "finish"', '').replace('score_unit = "frames"', ''));
  expect(() => checkGame(load(ungraded), before)).not.toThrow();
  const swapped = registered();
  swapped.set(folder + '/cart.json', JSON.stringify({ ...cartridge, file_sha256: 'b'.repeat(64) }));
  expect(() => checkGame(before, load(swapped))).toThrow('Cartridge changed file_sha256');
});

test('a platform or game rename cannot silently transfer a reviewed record', () => {
  const before = load(registered());
  for (const [path, slug] of [['Lemurs/platforms.toml', 'platforms.test'], ['Lemurs/Test/platform.toml', 'games.example']]) {
    const files = registered();
    files.set(path, files.get(path)!.replace(slug, slug + '-other'));
    expect(() => checkGame(before, load(files))).toThrow(/Reassigned game test\/example/);
  }
  expect(() => load(registered().set('Lemurs/Test/platform.toml', ''))).toThrow(/Unregistered/);
  const removed = registered();
  removed.delete(folder + '/runs.json');
  expect(() => checkGame(before, load(removed))).toThrow(/missing reviewed replay/);
});
