// From the repository root, run export-images.ts JOB [--check] after capture.ts.
// Only WebP pixels, credit and sheet names leave the private capture directory.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import {
  closeSync,
  existsSync,
  fstatSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readFileSync,
  readdirSync,
  readSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { chapters, ending } from './chapters.ts';
import { proof } from './checks.ts';
import { trials, fields, clock, type Trace } from './experiments.ts';
import cartridge from '../cartridge.json' with { type: 'json' };
import splits from '../splits.json' with { type: 'json' };

const [job, flag, ...extra] = process.argv.slice(2);
assert(
  /^[a-zA-Z0-9-]+$/.test(job ?? '') && (!flag || flag === '--check') && !extra.length,
  'usage: node Lemurs/NES/Games/KungFu/film/export-images.ts JOB [--check]',
);
const check = flag === '--check';
const raw = join('.local/kungfu', job, 'raw');
const output = join(import.meta.dirname, '..', 'frames');
assert(check || !existsSync(output), 'frames already exists. Use --check to verify it.');
const side = 8;
const count = side * side;
const stride = 256 * 4;
const frameSize = stride * 240;
const stills = new Set([
  ...chapters.flatMap((c) => [c.poster, ...c.stills.map(([frame]) => frame)]),
  ...ending.map(([frame]) => frame),
  486,
  487,
  1771,
  4312,
  7343,
  9893,
  12961,
  12964,
  12966,
]);
type Name = keyof typeof trials;
const sha = (b: Buffer) => createHash('sha256').update(b).digest('hex');
const files = new Map<string, Buffer>();
const names = new Map<string, string>();
const records: string[] = [];
const scratch = mkdtempSync(join(tmpdir(), 'kungfu-webp-'));

function picture(name: string, pixels: Buffer, width: number, height: number) {
  const digest = sha(pixels);
  const prior = names.get(digest);
  const file = prior ?? name;
  const header = Buffer.from(
    `P7\nWIDTH ${width}\nHEIGHT ${height}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`,
  );
  let webp = files.get(file);
  if (!webp) {
    if (check) {
      webp = readFileSync(join(output, file));
    } else {
      const pam = join(scratch, 'in.pam');
      writeFileSync(pam, Buffer.concat([header, pixels]), { mode: 0o600 });
      webp = execFileSync(
        'cwebp',
        ['-quiet', '-lossless', '-exact', '-m', '4', '-metadata', 'none', pam, '-o', '-'],
        { maxBuffer: 32 * 1024 * 1024 },
      );
    }
    // A single VP8L chunk leaves no room for metadata or additional frames.
    assert.equal(webp.toString('ascii', 8, 16), 'WEBPVP8L', file);
    const length = webp.readUInt32LE(16);
    assert.equal(webp.length, 20 + length + (length % 2), file);
    records.push(`"${file}" = { width = ${width}, height = ${height}, rgba_sha256 = "${digest}" }`);
    names.set(digest, file);
    files.set(file, webp);
  }
  const decoded = execFileSync('dwebp', ['-quiet', '-pam', '-o', '-', '--', '-'], {
    input: webp,
    maxBuffer: header.length + pixels.length + 1024,
  });
  assert(decoded.subarray(0, header.length).equals(header), file + ' dimensions');
  const actual = decoded.subarray(header.length);
  assert.equal(actual.length, pixels.length, file + ' RGBA size');
  if (!actual.equals(pixels)) {
    const offset = actual.findIndex((byte, i) => byte !== pixels[i]);
    const pixel = Math.floor(offset / 4);
    const location = `x = ${pixel % width} px, y = ${Math.floor(pixel / width)} px`;
    assert.equal(actual[offset], pixels[offset], `${file} ${location} ${'RGBA'[offset % 4]}`);
  }
  return file;
}

function trace(name: Name): Trace {
  const t: Trace = JSON.parse(readFileSync(join(raw, name, 'trace.json'), 'utf8'));
  const { first, last } = trials[name];
  assert.deepEqual(
    [t.version, t.first, t.last, t.width, t.height, t.startup, t.gameSha256],
    [1, first, last, 256, 240, 2, cartridge.file_sha256],
    name,
  );
  assert.deepEqual(t.rate, clock, name);
  assert.deepEqual(t.fields, fields, name);
  assert.equal(t.palette, 'TetaNES 1.0.0 Pixellate', name);
  assert.equal(t.rows.length, last - first + 1, name);
  assert(
    t.rows.every((row) => row.length === fields.length),
    name + ' trace columns',
  );
  assert.equal(t.rgbaSha256, proof[name], name + ' native pixel digest');
  return t;
}

function exportTrack(name: Name, original: Trace): [string, string[]] {
  const t = trace(name);
  const key = name === 'skim' ? 'run' : name;
  const expected = Buffer.from(original.rows.slice(0, t.last).map((row) => row[0]));
  for (const [f, old, next] of trials[name].edits) {
    assert.equal(expected[f - 1], old, `${key} frame ${f}`);
    expected[f - 1] = next;
  }
  assert.equal(sha(expected), t.padsThroughLastSha256, key);
  for (const [i, row] of t.rows.entries()) {
    assert.equal(row[0], expected[t.first + i - 1], `${key} input at frame ${t.first + i}`);
  }
  records.push(
    '[[source]]',
    'credit = "Lemurs gameplay capture · Kung Fu (NTSC NES) · Nintendo / Irem"',
    `origin = "film/export-images.ts · ${key}, frames ${t.first} through ${t.last} · Native RGBA SHA-256 ${proof[name]}"`,
    'rights = "Editorial gameplay captures approved for publication by the project owner. The original rightsholders retain the game artwork."',
    '',
    '[source.images]',
  );
  const fd = openSync(join(raw, name, 'frames.rgba'), 'r');
  const digest = createHash('sha256');
  const index: string[] = [];
  try {
    assert.equal(fstatSync(fd).size, frameSize * t.rows.length, key + ' capture size');
    const frame = Buffer.allocUnsafe(frameSize);
    for (let start = t.first; start <= t.last; start += count) {
      const sheet = Buffer.alloc(frameSize * count); // Incomplete tiles stay transparent black.
      for (let f = start; f <= Math.min(t.last, start + count - 1); f++) {
        for (let offset = 0; offset < frameSize;) {
          const n = readSync(fd, frame, offset, frameSize - offset, null);
          assert(n > 0, `${key} short frame ${f}`);
          offset += n;
        }
        digest.update(frame);
        const tile = f - start;
        const top = (Math.floor(tile / side) * side * 240 + (tile % side)) * stride;
        for (let y = 0; y < 240; y++) {
          frame.copy(sheet, top + y * side * stride, y * stride, (y + 1) * stride);
        }
        if ((name === 'skim' && stills.has(f)) || (name === 'final' && f === 12964)) {
          const id = (name === 'skim' ? 'still-' : 'miss-') + f + '.webp';
          assert.equal(picture(id, frame, 256, 240), id, id + ' duplicates another still');
        }
      }
      const id = key + '-' + String(index.length + 1).padStart(3, '0') + '.webp';
      index.push(picture(id, sheet, side * 256, side * 240));
    }
  } finally {
    closeSync(fd);
  }
  assert.equal(digest.digest('hex'), proof[name], key + ' RGBA bytes');
  records.push('');
  console.log(key, t.rows.length, 'frames,', index.length, 'checked sheets');
  return [key, index];
}

try {
  const original = trace('skim');
  assert.equal(original.padsThroughLastSha256, splits.Skim.padsSha256);
  const index = Object.fromEntries(
    (Object.keys(trials) as Name[]).map((k) => exportTrack(k, original)),
  );
  files.set('index.json', Buffer.from(JSON.stringify(index, null, 2) + '\n'));
  files.set('media.toml', Buffer.from(records.join('\n')));
  if (check) {
    assert.deepEqual(readdirSync(output).sort(), [...files.keys()].sort(), 'unexpected files');
    for (const file of ['index.json', 'media.toml']) {
      assert(readFileSync(join(output, file)).equals(files.get(file)!), file + ' differs');
    }
  } else {
    mkdirSync(output);
    for (const [file, bytes] of files) writeFileSync(join(output, file), bytes, { flag: 'wx' });
  }
} finally {
  rmSync(scratch, { recursive: true });
}
