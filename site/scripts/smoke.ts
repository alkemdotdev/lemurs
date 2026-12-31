import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { digest, manifest, readDebuggerBuild, revision } from './debugger-build.ts';
import { latch } from './public-output.ts';

function checkStatus(route: string, response: Response, type?: string) {
  if (response.status !== 200) throw new Error(`/${route} expected HTTP 200, got ${response.status}`);
  const actual = response.headers.get('content-type')?.split(';')[0].trim().toLowerCase();
  if (type && actual !== type) throw new Error(`/${route} expected ${type}, got ${actual ?? 'no Content-Type'}`);
}

export async function checkResponse(route: string, response: Response, type: string | undefined, expected: Buffer) {
  checkStatus(route, response, type);
  if (!expected.equals(await response.bytes())) throw new Error(`/${route} differs from the local build`);
}

export async function checkDebugger(get: (route: string) => Promise<Response>, expected: string) {
  const record = await get(manifest);
  checkStatus(manifest, record, 'application/json');
  const { route, sha256 } = readDebuggerBuild(await record.text(), expected);
  const response = await get(route);
  checkStatus(route, response, 'application/wasm');
  const bytes = await response.bytes();
  if (digest(bytes) !== sha256) throw new Error(`/${route} differs from the deployed build record`);
  if (!WebAssembly.validate(bytes)) throw new Error(`/${route} is not a valid WebAssembly module`);
  return route;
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
  const get = (route: string) => fetch(new URL('/' + route, origin), {
    redirect: 'manual', signal: AbortSignal.timeout(10_000),
  });
  for (const [route, type] of assets) {
    const expected = readFileSync(join('dist', route));
    await checkResponse(route, await get(route), type, expected);
    console.log(`OK /${route} (${expected.length} bytes)`);
  }
  const sha = revision();
  const route = await checkDebugger(get, sha);
  console.log(`OK /${route} (revision ${sha}, verified deployed SHA-256)`);
}
