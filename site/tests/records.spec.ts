import { expect, test } from '@playwright/test';
import { clock, formatResult, readRecords } from '../src/lib/records';

const url = 'https://example.org/';
const metric = { id: 'any', category: 'Any', version: 'NTSC', label: 'Movie time',
  rule: 'Finish the game.', direction: 'min', unit: 'ms', clock: 'movie' };
const first = { id: 'r1', date: '2026-02-04', metric: 'any', authors: ['Example'],
  movieFrames: 60, movieMs: 1000, url, reason: 'Private recording' };
const snapshot = { asOf: '2026-02-05', review: url, metrics: [metric], runs: [first] };
const replay = { inputSha256: 'a'.repeat(64), emulator: 'Test core', movieRows: 60, start: 5, finishes: [64, 64] };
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
  const elapsed = { ...meta, elapsedMs: movieMs, elapsedFrames: movieFrames, replay, reason: undefined };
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
  const run = { ...meta, reason: undefined, elapsedFrames: movieFrames - 1, elapsedMs: movieMs - 17, replay };
  const input = { ...snapshot, metrics: [{ ...metric, clock: 'edges' }], sources: sources('r1') };
  expect(readRecords({ ...input, runs: [run] }).records[0].seeds[0].frames).toBe(59);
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
