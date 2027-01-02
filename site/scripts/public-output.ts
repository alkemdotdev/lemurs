import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { join, posix } from 'node:path';

// Only the original measurement program may ship as a cartridge. Pin the
// public bytes independently of the generator and its measurement schema.
export const latch = 'guide/nes-measurements/latch.nes';
const latchDigest = '581fde7b8a0e310b3b2b0e0b1c6d70f425541168bad6d9d5ca0a6d98753585ed';
const publicFormat = /\.(?:css|html|js|json|svg|txt|wasm|webp|woff2)$/;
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
    if (route !== latch && route !== '_redirects' && !publicFormat.test(route)) {
      throw new Error(`Unexpected public file type at /${route}`);
    }

    const bytes = readFileSync(join(root, route));
    // Preserve byte values, including paths embedded in WebAssembly.
    const data = bytes.toString('latin1');
    if (route === '_redirects') {
      // Keep legacy links on this origin. Never admit arbitrary redirect rules.
      if (data.trim().replaceAll('\r\n', '\n') !== '/games/nes /nes/ 301\n/games/nes/* /nes/:splat 301') {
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
