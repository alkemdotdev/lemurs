import { expect, test } from '@playwright/test';
import { createHash } from 'node:crypto';
import {
  compareInputs,
  exportCsv,
  exportSession,
  importSession,
  pairAt,
  readLink,
  writeLink,
  type PairView,
} from '../src/scripts/nes/compare-plan';
import { readTape, type Recording, type Tape } from '../src/scripts/nes/movie-source';

function movie(id: string, pads: number[], start: number, victory: number): Tape {
  const log = Uint8Array.from(pads);
  const rows = log.length / 2;
  const bytes = new TextEncoder().encode('local input ' + id);
  const sha = createHash('sha256').update(bytes).digest('hex');
  const record = { id, start, victory, rows, sha, title: id, url: 'https://example.org/' + id };
  return { record, log, connected: true, rows, end: rows, bytes, sha, second: 0 };
}

const a = movie('first', [0, 0, 8, 0, 1, 0, 0, 1, 0, 0, 0, 1], 2, 6);
const b = movie('second', [0, 0, 0, 0, 8, 0, 1, 0, 0, 1, 0, 0], 3, 5);
const catalog: Recording[] = [a.record!, b.record!];
const local = { ...b, record: undefined };
const view: PairView = { frame: 4, align: 'manual', offset: -1, watches: [0, 255, 2047] };

test('input differences use both pads, inclusive bounds and signed alignments', () => {
  const same = compareInputs(a, a);
  expect(same).toEqual({ first: 1, last: 6, offset: 0, differences: [], runs: [] });
  expect(compareInputs(a, b)).toEqual({
    first: 1,
    last: 6,
    offset: 0,
    differences: [2, 3, 4, 5, 6],
    runs: [{ first: 2, last: 6 }],
  });
  expect(compareInputs(a, b, 'start')).toEqual({ first: 1, last: 5, offset: 1, differences: [], runs: [] });
  expect(compareInputs(a, b, 'victory')).toEqual(compareInputs(a, b, 'manual', -1));
  expect(compareInputs(a, b, 'manual', -5)).toEqual({
    first: 6,
    last: 6,
    offset: -5,
    differences: [6],
    runs: [{ first: 6, last: 6 }],
  });
  expect(() => compareInputs(a, b, 'manual', 6)).toThrow(/overlap/);
  expect(() => compareInputs(a, b, 'manual', 0.1)).toThrow(/overlap/);
  expect(() => compareInputs(a, local, 'victory')).toThrow(/reviewed/);
  const portTwo = movie('third', [0, 0, 8, 1, 1, 0, 0, 2, 0, 3, 0, 1], 2, 6);
  expect(compareInputs(a, portTwo).runs).toEqual([
    { first: 2, last: 2 },
    { first: 4, last: 5 },
  ]);
});

test('CSV keeps neutral continuation separate from actual input and preserves XOR masks', () => {
  const extended = { ...a, end: 7 };
  const empty = { ...b, connected: false, log: new Uint8Array(12) };
  const csv = exportCsv(extended, empty, compareInputs(extended, empty, 'manual', -1));
  const rows = csv.trimEnd().split('\n');
  expect(rows).toHaveLength(7);
  expect(rows[1]).toEqual('2,1,8,0,0,0,8,0,1,0,1,1');
  expect(rows[5]).toEqual('6,5,0,1,0,0,0,1,1,0,1,1');
  expect(rows[6]).toEqual('7,6,0,0,0,0,0,0,1,0,0,1');
  expect(pairAt(extended, 7)).toEqual([0, 0]);
  expect(() => pairAt(extended, 0)).toThrow(/outside/);
  expect(() => pairAt(extended, 8)).toThrow(/outside/);
});

test('comparison links resolve only known public inputs, valid indices and distinct watches', () => {
  expect(writeLink(a, local, view)).toBeNull();
  expect(readLink('', catalog)).toBeNull();
  expect(readLink(writeLink(a, b, view)!, catalog)).toEqual({ a: a.record, b: b.record, view });
  expect(readLink('?a=second&b=first', catalog)?.view).toEqual({
    align: 'frame',
    offset: 0,
    frame: 1,
    watches: [],
  });
  for (const params of [
    'a=first&b=unknown',
    'a=first&b=first&frame=NaN',
    'a=first&b=second&align=bad',
    'a=first&b=first&watch=0800',
    'a=first&b=first&watch=0010,10',
    'a=first&b=first&watch=0,1,2,3,4,5,6,7,8',
  ]) {
    expect(() => readLink(params, catalog)).toThrow();
  }
});

test('a comparison session reopens local FM2 bytes and pins public inputs by SHA-256', async () => {
  const text = exportSession(a, local, view);
  expect(text).toBe(exportSession(a, local, view));
  expect(text).not.toContain('https://');
  const parsed = JSON.parse(text);
  expect(Object.keys(parsed.a)).toEqual(['id', 'sha256']);
  const result = await importSession(text, catalog);
  expect(result.a).toBe(a.record);
  expect(result.view).toEqual(view);
  expect(result.b).toBeInstanceOf(File);
  expect(new Uint8Array(await (result.b as File).arrayBuffer())).toEqual(local.bytes);
  for (const change of [
    { schema: 'other' },
    { a: { ...parsed.a, sha256: b.sha } },
    { b: { ...parsed.b, fm2: 'AA==' } },
    { a: { url: 'https://example.org/not-a-recording' } },
    { view: { ...view, frame: -1 } },
    { view: { ...view, watches: [null] } },
    { view: { ...view, align: 'manual', offset: '2' } },
  ])
    await expect(importSession(JSON.stringify({ ...parsed, ...change }), catalog)).rejects.toThrow();
});

test('a shared movie hash never picks a different category or invents a score for a local file', async () => {
  const controller = new AbortController();
  const record = {
    ...a.record!,
    id: 'alternate',
    victory: 5,
    url: 'data:application/octet-stream;base64,' + Buffer.from(a.bytes).toString('base64'),
  };
  const options = [a.record!, record];
  // The regular browser tests exercise the real parser. Hold the decoded
  // inputs fixed here so the only variable is the provenance of the bytes.
  const decoder = {
    onmessage: null as null | ((event: unknown) => void),
    postMessage() {
      this.onmessage?.({ data: { type: 'inputs', log: a.log, connected: true, checksum: 'cart' } });
    },
  };
  const source = (file: File | Recording, records: Recording[]) =>
    readTape(file, records, 'cart', controller.signal, decoder as unknown as Worker);
  expect((await source(record, options)).record).toBe(record);
  const file = new File([a.bytes.slice()], 'test.fm2');
  expect((await source(file, options)).record).toBeUndefined();
  expect((await source(file, catalog)).record).toBe(a.record);
  decoder.postMessage = () => controller.abort();
  await expect(source(file, catalog)).rejects.toMatchObject({ name: 'AbortError' });
  expect(decoder.onmessage).toBeNull();
});
