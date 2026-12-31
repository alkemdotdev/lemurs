import { expect, test } from '@playwright/test';
import { mkdirSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { checkOutput, latch } from '../scripts/public-output';
import { checkResponse } from '../scripts/smoke';

function write(path: string, bytes: string) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, bytes);
}

test('the build accepts public files and rejects links, private artifacts and paths', ({}, info) => {
  const root = info.outputPath('dist');
  write(join(root, 'index.html'), '<a href="/guide/nes-measurements/latch.nes">Latch</a>');
  write(join(root, '_astro/debugger.wasm'), '\0asm');
  checkOutput(root);
  symlinkSync(join(root, 'index.html'), join(root, 'alias.html'));
  expect(() => checkOutput(root)).toThrow('regular file');

  const cases = [
    ['game.SAV', 'synthetic', 'file type'],
    ['nested/game.state', 'synthetic', 'file type'],
    ['nested/copy.nes', 'NES\x1a', 'file type'],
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
