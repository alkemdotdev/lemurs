import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

export const manifest = 'nes-debugger.json';
const moduleName = /^debugger_bg-[\w-]+\.wasm$/;
export const digest = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

export function revision(): string {
  const sha = process.env.CF_PAGES_COMMIT_SHA || execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
  if (!/^[a-f0-9]{40}$/.test(sha)) throw new Error('Expected a Git commit for the debugger build');
  return sha;
}

// A release must describe the exact module generated on that host.
export function writeDebuggerBuild(root: string) {
  const files = readdirSync(join(root, '_astro')).filter(name => moduleName.test(name));
  if (files.length !== 1) throw new Error(`Expected one debugger module, got ${files.length}`);
  const file = files[0];
  const sha256 = digest(readFileSync(join(root, '_astro', file)));
  writeFileSync(join(root, manifest), JSON.stringify({ revision: revision(), file, sha256 }) + '\n', { flag: 'wx' });
}

export function readDebuggerBuild(text: string, expected: string) {
  const record = JSON.parse(text);
  if (record?.revision !== expected) throw new Error(`Expected debugger revision ${expected}`);
  if (typeof record.file !== 'string' || !moduleName.test(record.file) ||
      typeof record.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(record.sha256)) {
    throw new Error('Invalid debugger build record');
  }
  return { route: '_astro/' + record.file, sha256: record.sha256 as string };
}
