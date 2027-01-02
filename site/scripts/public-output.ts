import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { join, posix } from 'node:path';

// Only the original measurement program may ship as a cartridge. Pin the
// public bytes independently of the generator and its measurement schema.
export const latch = 'guide/nes-measurements/latch.nes';
const latchDigest = '581fde7b8a0e310b3b2b0e0b1c6d70f425541168bad6d9d5ca0a6d98753585ed';
const redirects = [
  '/blog/kung-fu-329/ /nes/games/kungfu/articles/kungfu-tas-gamea-3m29s372ms/ 301',
  '/games/nes /nes/ 301',
  '/games/nes/ /nes/ 301',
  '/nes/games /nes/ 301',
  '/nes/games/ /nes/ 301',
  '/nes/kungfu /nes/games/kungfu/ 301',
  '/nes/smb1 /nes/games/smb1/ 301',
  '/nes/switchback /nes/games/switchback/ 301',
  '/docs/nes-benchmarks /nes/perf/emulators/ 301',
  // Delete these two when /nes/perf/ gets a page. Cloudflare follows a rule even if a page exists.
  '/nes/perf /nes/perf/emulators/ 302',
  '/nes/perf/ /nes/perf/emulators/ 302',
  '/games/nes/* /nes/games/:splat 301',
  '/nes/kungfu/* /nes/games/kungfu/:splat 301',
  '/nes/smb1/* /nes/games/smb1/:splat 301',
  '/nes/switchback/* /nes/games/switchback/:splat 301',
  '/docs/nes-benchmarks/* /nes/perf/emulators/:splat 301',
].join('\n');
const publicFormat = /\.(?:css|html|js|json|svg|txt|wasm|webp|woff2)$/;
// Only this reviewed Game A recording and its checker can use these extensions.
const downloads = new Map([
  ['replays/kungfu/329/kung-fu-329.pads', 'e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49'],
  ['replays/kungfu/329/kung-fu-329.csv', 'f0f0dd5dd91067bef6e861a9c32e7abdd8a45afe6146c8bbf9cf1ac10eb8843c'],
  ['replays/kungfu/329/quicknes.py', 'ff52b4cb47bbbf9c3e8edb08532029f0f2afd43ddeb006798c1436e4ceb00b4f'],
]);
const localPath = /file:\/\/\/|[/\\](?:Users|home)[/\\]+|\.local[/\\]+/i;

export function checkOutput(root: string, directory = '') {
  for (const entry of readdirSync(join(root, directory), { withFileTypes: true })) {
    const route = posix.join(directory, entry.name);
    if (entry.name.startsWith('.')) throw new Error(`Hidden output in /${directory}`);
    if (entry.isDirectory()) {
      checkOutput(root, route);
      continue;
    }
    if (!entry.isFile()) throw new Error(`Expected a regular file at /${route}`);
    const expected = downloads.get(route);
    if (!expected && route !== latch && route !== '_redirects' && !publicFormat.test(route)) {
      throw new Error(`Unexpected public file type at /${route}`);
    }

    const bytes = readFileSync(join(root, route));
    if (expected && createHash('sha256').update(bytes).digest('hex') !== expected) {
      throw new Error(`Unexpected replay download SHA-256 at /${route}`);
    }
    // Preserve byte values, including paths embedded in WebAssembly.
    const data = bytes.toString('latin1');
    if (route === '_redirects') {
      // Keep legacy links on this origin. Never admit arbitrary redirect rules.
      if (data.trim().replaceAll('\r\n', '\n') !== redirects) {
        throw new Error('Unexpected game redirects');
      }
    } else if (route === latch) {
      if (createHash('sha256').update(bytes).digest('hex') !== latchDigest) {
        throw new Error(`Unexpected cartridge SHA-256 at /${route}`);
      }
    } else if (data.startsWith('NES\x1a')) {
      throw new Error(`Unexpected iNES cartridge at /${route}`);
    }
    if (localPath.test(data)) throw new Error(`Local path in /${route}`);
  }
}
