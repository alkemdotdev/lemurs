// Build the seven inputs privately and start a new emulator for each.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { trials } from './experiments.ts';
import runs from '../runs.json' with { type: 'json' };
import splits from '../splits.json' with { type: 'json' };
import cartridge from '../cartridge.json' with { type: 'json' };

process.umask(0o077);
const [image, movie, job] = process.argv.slice(2);
if (!image || !movie || !job || !/^[a-zA-Z0-9-]+$/.test(job))
  throw new Error('Expected ROM, Skim BK2 and a fresh job name');
const sha = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
const input = readFileSync(movie);
assert.equal(
  sha(input),
  runs.runs.find((r) => r.id === 'Skim')!.replay!.inputSha256,
  'expected Skim BK2',
);
assert.equal(sha(readFileSync(image)), cartridge.file_sha256, 'expected NTSC USA');
const parent = '.local/kungfu';
mkdirSync(parent, { recursive: true, mode: 0o700 });
const out = join(parent, job);
mkdirSync(out, { mode: 0o700 });
execFileSync('cargo', ['build', '--locked', '--release', '-p', 'lemurs-nes-kungfu-search', '--bins'], {
  stdio: 'inherit',
});
const { target_directory } = JSON.parse(
  execFileSync('cargo', ['metadata', '--locked', '--no-deps', '--format-version', '1'], {
    encoding: 'utf8',
  }),
);
const bin = (name: string) => join(target_directory, 'release', name);
const rows = execFileSync(bin('decode'), ['bk2'], { input });
assert.equal(rows[0], 2);
const pads = Buffer.alloc(trials.skim.last);
rows.copy(pads, 0, 1);
assert.equal(sha(pads), splits.Skim.padsSha256);
for (const [name, t] of Object.entries(trials)) {
  let source = movie;
  if (t.edits.length) {
    const changed = Buffer.from(pads);
    for (const [f, before, after] of t.edits) {
      assert.equal(changed[f - 1], before, `${name}: unexpected input on row ${f}`);
      changed[f - 1] = after;
    }
    source = join(out, name + '.pads');
    writeFileSync(source, changed, { mode: 0o600, flag: 'wx' });
  }
  execFileSync(bin('capture'), [image, source, job, name, String(t.first), String(t.last)], {
    stdio: 'inherit',
  });
}
execFileSync(process.execPath, [join(import.meta.dirname, 'pack.ts'), job], { stdio: 'inherit' });
