import { expect, test } from '@playwright/test';
import { readdir, readFile } from 'node:fs/promises';

test('the debugger asset omits the build host and rustup toolchain alias', async () => {
  const assets = (await readdir('dist/_astro')).filter(name => /^debugger_bg[.-].*\.wasm$/.test(name));
  expect(assets).toHaveLength(1);
  const bytes = await readFile('dist/_astro/' + assets[0]);
  // A toolchain directory in a panic location changes the asset hash between
  // machines, so a release smoke test would request the wrong URL.
  const host = /\/rustup\/toolchains\/|(?:stable|\d+\.\d+\.\d+)-(?:aarch64|x86_64)-/;
  expect(host.test(bytes.toString('latin1'))).toBe(false);
});
