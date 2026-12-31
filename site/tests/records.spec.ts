import { expect, test } from '@playwright/test';
import { clock, formatResult, readRecords } from '../src/lib/records';

const url = 'https://example.org/';
const metric = { id: 'any', category: 'Any', version: 'NTSC', label: 'Movie time',
  rule: 'Finish the game.', direction: 'min', unit: 'ms' };
const first = { id: 'r1', submitted: '2026-02-04', metric: 'any', authors: ['Example'],
  movieFrames: 60, movieMs: 1000, url };
const snapshot = { asOf: '2026-02-05', source: url, archive: url, metrics: [metric], runs: [first] };

test('rank within a category and version, independent of submission order', () => {
  const metrics = [metric, { ...metric, id: 'pal', version: 'PAL' },
    { ...metric, id: 'coins', label: 'Coins', direction: 'max', unit: 'coins' }];
  const count = { ...first, metric: 'coins', evidence: url };
  const { records, results } = readRecords({ ...snapshot, metrics, runs: [
    first, { ...first, id: 'r2', movieMs: 999, submitted: '2026-02-03' },
    { ...first, id: 'r3', metric: 'pal', movieMs: 900 },
    { ...count, id: 'r4', value: 9, movieMs: 800 },
    { ...count, id: 'r5', value: 10, movieMs: 2000 },
    { ...count, id: 'r6', value: 10, movieMs: 1900, submitted: '2026-02-05' },
  ] });
  expect(records.map(m => m.best.id)).toEqual(['r2', 'r3', 'r6']);
  expect(results[0].id).toBe('r6');
  expect(results.at(-1)?.id).toBe('r2');
  expect(readRecords({ ...snapshot, runs: [] }).records).toEqual([]);
});

test('reject ambiguous times, duplicate anchors and counts without evidence', () => {
  const check = (...runs: unknown[]) => () => readRecords({ ...snapshot, runs });
  expect(check(first, first)).toThrow(/Duplicate/);
  expect(check({ ...first, id: metric.id })).toThrow(/Duplicate/);
  expect(check({ ...first, submitted: '2026-02-06' })).toThrow(/after the snapshot/);
  expect(check({ ...first, metric: 'missing' })).toThrow(/unknown metric/);
  expect(check({ ...first, value: 800 })).toThrow(/movieMs/);
  expect(() => readRecords({ ...snapshot, metrics: [{ ...metric, unit: 'coins' }],
    runs: [{ ...first, value: 2 }] })).toThrow(/evidence/);
});

test('display exact recording times, including a carry into the hour', () => {
  expect([0, 83, 59999, 60000, 3600000].map(clock))
    .toEqual(['0:00.000', '0:00.083', '0:59.999', '1:00.000', '1:00:00.000']);
  expect(formatResult(0, 'coins')).toBe('0 coins');
  expect(formatResult(1, 'presses')).toBe('1 press');
  expect(formatResult(1431, 'coins')).toBe('1,431 coins');
});
