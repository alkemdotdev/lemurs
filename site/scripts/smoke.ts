import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { latch } from './public-output.ts';

export async function checkResponse(route: string, response: Response, type: string | undefined, expected: Buffer) {
  if (response.status !== 200) throw new Error(`/${route} expected HTTP 200, got ${response.status}`);
  const actual = response.headers.get('content-type')?.split(';')[0].trim().toLowerCase();
  if (type && actual !== type) throw new Error(`/${route} expected ${type}, got ${actual ?? 'no Content-Type'}`);
  if (!expected.equals(await response.bytes())) throw new Error(`/${route} differs from the local build`);
}

if (import.meta.main) {
  const origin = process.argv[2];
  if (!origin) throw new Error('Usage: node scripts/smoke.ts <origin>');
  const assets: [string, string?][] = [
    ['replays/switchback/trace.json', 'application/json'],
    ['replays/switchback/delayed-1.webp', 'image/webp'],
  ];
  // Static hosts may assign different download types to .nes files.
  if (existsSync(join('dist', latch))) assets.push([latch]);
  for (const file of readdirSync('dist/_astro')) {
    if (/^[\w.-]+\.wasm$/.test(file)) assets.push([`_astro/${file}`, 'application/wasm']);
  }
  for (const [route, type] of assets) {
    const expected = readFileSync(join('dist', route));
    const response = await fetch(new URL('/' + route, origin), {
      redirect: 'manual', signal: AbortSignal.timeout(10_000),
    });
    await checkResponse(route, response, type, expected);
    console.log(`OK /${route} (${expected.length} bytes)`);
  }
}
