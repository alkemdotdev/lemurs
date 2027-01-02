import { expect, test } from '@playwright/test';
import { mkdirSync, readFileSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { checkOutput, latch } from '../scripts/public-output';
import { digest, manifest, writeDebuggerBuild } from '../scripts/debugger-build';
import { checkDebugger, checkResponse } from '../scripts/smoke';

function write(path: string, bytes: string) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, bytes);
}

test('the build accepts public files and rejects links, private artifacts and paths', ({}, info) => {
  const root = info.outputPath('dist');
  write(join(root, 'index.html'), '<a href="/guide/nes-measurements/latch.nes">Latch</a>');
  write(join(root, '_astro/debugger.wasm'), '\0asm');
  write(join(root, '_redirects'), readFileSync('public/_redirects', 'utf8'));
  checkOutput(root);
  symlinkSync(join(root, 'index.html'), join(root, 'alias.html'));
  expect(() => checkOutput(root)).toThrow('regular file');

  const cases = [
    ['game.SAV', 'synthetic', 'file type'],
    ['nested/game.state', 'synthetic', 'file type'],
    ['replays/kungfu/329/other.pads', 'synthetic', 'file type'],
    ['replays/kungfu/329/other.csv', 'synthetic', 'file type'],
    ['replays/kungfu/329/other.py', 'synthetic', 'file type'],
    ['replays/kungfu/329/kung-fu-329.pads', 'synthetic', 'SHA-256'],
    ['replays/kungfu/329/kung-fu-329.csv', 'synthetic', 'SHA-256'],
    ['replays/kungfu/329/quicknes.py', 'synthetic', 'SHA-256'],
    ['nested/copy.nes', 'NES\x1a', 'file type'],
    ['nested/_redirects', '/a /b 301', 'file type'],
    ['_redirects', '/games/nes/* https://example.org/:splat 301', 'Unexpected game redirects'],
    [latch, 'NES\x1a', 'SHA-256'],
    ['renamed.webp', 'NES\x1a', 'iNES'],
    ['.local/data.json', '{}', 'Hidden output'],
    ['source.js', '"file:///synthetic"', 'Local path'],
    ['debug.wasm', '\0asm/Users/example/source.rs', 'Local path'],
    ['_astro/core.wasm', '\0asm/project/.local/cache/source.rs', 'Local path'],
  ];
  for (const [index, [route, contents, reason]] of cases.entries()) {
    const output = info.outputPath(String(index));
    write(join(output, route), contents);
    expect(() => checkOutput(output), route).toThrow(reason);
  }
});

test('a 200 HTML fallback or a stale asset cannot satisfy the release smoke check', async () => {
  const verify = (response: Response) => checkResponse('trace.json', response, 'application/json', Buffer.from('{}'));
  await verify(Response.json({}));
  await expect(verify(new Response('', { status: 404 }))).rejects.toThrow('got 404');
  await expect(verify(new Response('{}', { headers: { 'Content-Type': 'text/html' } }))).rejects.toThrow('text/html');
  await expect(verify(Response.json({ stale: true }))).rejects.toThrow('differs');
});

test('verify the module emitted by the deployment at the requested revision', async () => {
  // Two valid modules can differ by a one-byte custom section name.
  const linux = Uint8Array.of(0, 97, 115, 109, 1, 0, 0, 0, 0, 2, 1, 65);
  const mac = linux.slice();
  mac[11] = 66;
  const revision = 'a'.repeat(40);
  const record = { revision, file: 'debugger_bg-linux.wasm', sha256: digest(linux) };
  function verify(entry = record, bytes = linux) {
    return checkDebugger(async route => {
      if (route === manifest) return Response.json(entry);
      if (route !== '_astro/' + record.file) return new Response(null, { status: 404 });
      return new Response(bytes, { headers: { 'Content-Type': 'application/wasm' } });
    }, revision);
  }
  await expect(verify()).resolves.toBe('_astro/' + record.file);
  await expect(verify({ ...record, revision: 'b'.repeat(40) })).rejects.toThrow('revision');
  await expect(verify({ ...record, file: '../other.wasm' })).rejects.toThrow('Invalid');
  await expect(verify({ ...record, file: 'debugger_bg-missing.wasm' })).rejects.toThrow('404');
  await expect(verify(record, mac)).rejects.toThrow('differs');
  const invalid = Uint8Array.of(1, 2);
  await expect(verify({ ...record, sha256: digest(invalid) }, invalid)).rejects.toThrow('valid WebAssembly');
});

test('reject missing or ambiguous debugger outputs at build time', ({}, info) => {
  const root = info.outputPath('dist');
  mkdirSync(join(root, '_astro'), { recursive: true });
  expect(() => writeDebuggerBuild(root)).toThrow('got 0');
  write(join(root, '_astro/debugger_bg-one.wasm'), 'one');
  write(join(root, '_astro/debugger_bg-two.wasm'), 'two');
  expect(() => writeDebuggerBuild(root)).toThrow('got 2');
});
