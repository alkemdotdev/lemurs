// Run from the repository root. Losslessly encode vertical strips, decode
// each strip independently and compare all RGBA bytes before accepting it.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import {
  openSync,
  closeSync,
  readSync,
  readFileSync,
  fstatSync,
  writeFileSync,
  unlinkSync,
} from 'node:fs';
import assert from 'node:assert/strict';
import { proof } from './checks.ts';
import { trials, sheets, fields, clock } from './experiments.ts';
import type { Trace, Track } from './experiments.ts';
import splits from '../splits.json' with { type: 'json' };
import cartridge from '../cartridge.json' with { type: 'json' };

const job = process.argv[2];
assert(/^[a-zA-Z0-9-]+$/.test(job ?? ''), 'expected the local capture job name');
const root = '.local/kungfu/' + job;
const size = 256 * 240 * 4;
const hash = (input: Buffer) => createHash('sha256').update(input).digest('hex');

function codec(cmd: string, flags: string[], input: Buffer) {
  // Give the encoder a seekable input. A synchronous write of a multi-MiB
  // sheet to stdin can stall the pipeline while the parent reads stdout.
  const path = root + '/sheet-' + process.pid + (cmd === 'cwebp' ? '.pam' : '.webp');
  writeFileSync(path, input, { flag: 'wx', mode: 0o600 });
  try {
    const r = spawnSync(cmd, ['-quiet', ...flags, path, '-o', '-'], {
      timeout: 30000,
      maxBuffer: 8 * 1024 * 1024,
    });
    if (r.status !== 0)
      throw new Error(cmd + ' failed: ' + (r.error?.message || r.stderr?.toString() || r.signal));
    return r.stdout;
  } finally {
    unlinkSync(path);
  }
}
function encode(bytes: Buffer) {
  const height = (240 * bytes.length) / size;
  const header = Buffer.from(
    `P7\nWIDTH 256\nHEIGHT ${height}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`,
  );
  const compressed = codec('cwebp', ['-lossless', '-exact', '-m', '2'], Buffer.concat([header, bytes]));
  const check = codec('dwebp', ['-pam'], compressed);
  assert(
    check.subarray(0, header.length).equals(header) && check.subarray(header.length).equals(bytes),
    'decoded RGBA or geometry differs',
  );
  return compressed.toString('base64');
}

function trace(name: keyof typeof trials): Trace {
  const src: Trace = JSON.parse(readFileSync(`${root}/raw/${name}/trace.json`, 'utf8'));
  const { first, last } = trials[name];
  assert.deepEqual(
    [src.version, src.first, src.last, src.width, src.height, src.startup, src.gameSha256],
    [1, first, last, 256, 240, 2, cartridge.file_sha256],
    name,
  );
  assert.deepEqual(src.fields, fields);
  assert.equal(src.rgbaSha256, proof[name], name + ' reference pixels');
  assert.deepEqual(src.rate, clock);
  assert.equal(src.rows.length, last - first + 1);
  assert(src.rows.every((r) => r.length === fields.length));
  return src;
}

function pack(name: keyof typeof trials, original: Trace): Track {
  const src = trace(name);
  const pads = Buffer.from(original.rows.slice(0, src.last).map((r) => r[0]));
  for (const [f, old, next] of trials[name].edits) {
    assert.equal(pads[f - 1], old, `${name} frame ${f}`);
    pads[f - 1] = next;
  }
  assert.equal(hash(pads), src.padsThroughLastSha256, name);
  assert(
    src.rows.every((r, i) => r[0] === pads[src.first + i - 1]),
    name + ' sample alignment',
  );
  const fd = openSync(`${root}/raw/${name}/frames.rgba`, 'r');
  const images: string[] = [];
  const digest = createHash('sha256');
  try {
    assert.equal(fstatSync(fd).size, size * src.rows.length, name + ' frame count');
    for (let i = 0; i < src.rows.length; i += sheets) {
      const bytes = Buffer.allocUnsafe(size * Math.min(sheets, src.rows.length - i));
      let offset = 0;
      while (offset < bytes.length) {
        const n = readSync(fd, bytes, offset, bytes.length - offset, null);
        assert(n > 0, `${name} short frame at ${src.first + i}`);
        offset += n;
      }
      digest.update(bytes);
      images.push(encode(bytes));
    }
  } finally {
    closeSync(fd);
  }
  assert.equal(digest.digest('hex'), src.rgbaSha256, name + ' RGBA stream');
  console.log(name, src.rows.length, 'frames,', images.length, 'checked sheets');
  return { ...src, images };
}
const original = trace('skim');
assert.equal(original.padsThroughLastSha256, splits.Skim.padsSha256);
for (const [i, frame] of splits.Skim.stairs.entries()) {
  const row = original.rows[frame - 1];
  assert.deepEqual([row[1], row[2], row[4]], [i, 3, splits.Skim.health[i]], 'stairs ' + (i + 1));
}
const tracks = Object.fromEntries(
  (Object.keys(trials) as (keyof typeof trials)[]).map((k) => [k, pack(k, original)]),
);
writeFileSync(root + '/frames.json', JSON.stringify(tracks), { mode: 0o600, flag: 'wx' });
