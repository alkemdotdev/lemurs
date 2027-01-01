import { expect, test } from '@playwright/test';
import { readdir } from 'node:fs/promises';
import type { MovieCommand, MovieReply } from '../src/scripts/nes/movie-protocol';

// Original NROM-256 program. Poll A on both ports once per vblank and
// change the backdrop when the first controller holds A.
function cartridge() {
  const rom = new Uint8Array(16 + 32768 + 8192);
  rom.set([0x4e,0x45,0x53,0x1a,2,1]);
  const prg = rom.subarray(16);
  prg.set([
    0x78, 0x2c,2,0x20,0x10,0xfb, 0x2c,2,0x20,0x10,0xfb, // wait two vblanks
    0xa9,0x80,0x8d,0,0x20, 0x4c,0x10,0x80,              // enable NMI and idle
  ]);
  prg.set([
    0xa9,1,0x8d,0x16,0x40,                              // hold strobe high
    0xad,0x16,0x40,0x29,1,0x85,0,                       // $00 = first A
    0xad,0x17,0x40,0x29,1,0x85,1,                       // $01 = second A
    0xe6,2, 0xa9,0x3f,0x8d,6,0x20,0xa9,0,0x8d,6,0x20,  // count vblanks and address $3f00
    0xa5,0,0x0a,0x0a,0x0a,0x0a,0x0a,0x09,1,0x8d,7,0x20, // write $01 or $21
    0xa9,0,0x8d,6,0x20,0x8d,6,0x20,0x40,               // restore address and return
  ], 0x20);
  prg.set([0x20,0x80,0,0x80,0,0x80], 0x7ffa);
  return rom;
}

test('the movie worker seeks both pads, cancels work and uses neutral input after the last row', async ({ page }) => {
  const scripts = (await readdir('dist/_astro')).filter(name => /^movie-worker-[\w-]+\.js$/.test(name));
  expect(scripts).toHaveLength(1);
  await page.goto('/games/nes/smb1/');
  const result = await page.evaluate(async ({ url, bytes }) => {
    const worker = new Worker(url, { type: 'module' });
    const rom = Uint8Array.from(bytes);
    const idle = '|0|........|........||\n';
    const header = `version 3
emuVersion 20700
romFilename synthetic
romChecksum base64:AAAAAAAAAAAAAAAAAAAAAA==
guid 00000000-0000-4000-8000-000000000001
port0 1
port1 1
port2 0
`;
    const inputs = idle.repeat(60) + '|0|.......A|........||\n|0|........|.......A||\n|0|.......A|.......A||\n';
    const movie = (rows: number) => new TextEncoder().encode(header + inputs + idle.repeat(rows - 63));

    let id = 0;
    type Command<C = MovieCommand> = C extends MovieCommand ? Omit<C, 'id'> : never;
    function send(command: Command, progress = false) {
      return new Promise<MovieReply>((resolve, reject) => {
        worker.onerror = event => reject(new Error(event.message));
        worker.onmessage = ({ data }: MessageEvent<MovieReply>) => {
          if (data.id === id && (progress || data.type !== 'progress')) resolve(data);
        };
        worker.postMessage({ ...command, id: ++id });
      });
    }
    async function frame(command: Command) {
      const reply = await send(command);
      if (reply.type !== 'frame') throw new Error(JSON.stringify(reply));
      return reply;
    }
    const seek = (row: number) => frame({ type: 'seek', row });
    const load = (rows: number, row: number) => frame({ type: 'load', rom, movie: movie(rows), row });
    const first = await load(63, 61);
    const second = await seek(62);
    const both = await seek(63);
    const tail = await seek(64);
    const error = await send({ type: 'seek', row: 964 });
    const restored = await seek(61);
    const fresh = await load(67_117, 1);
    const resumed = await seek(61);
    const progress = await send({ type: 'seek', row: 67_117 }, true);
    const pause = await frame({ type: 'pause' });
    await send({ type: 'seek', row: 67_117 }, true);
    const cancelled = await seek(1);
    await send({ type: 'seek', row: 67_117 }, true);
    const replaced = await load(63, 62);
    const badMovie = await send({ type: 'load', rom, movie: new Uint8Array(), row: 1 });
    const afterFailure = await send({ type: 'seek', row: 62 });
    worker.terminate();

    type Snapshot = typeof first;
    const equal = (a: Snapshot, b: Snapshot) => a.row === b.row &&
      a.ram.every((v, i) => b.ram[i] === v) && a.screen.every((v, i) => b.screen[i] === v);
    return {
      bytes: [first.screen.length, first.ram.length],
      ports: [first, second, both, tail].map(f => [f.row, f.ram[0], f.ram[1]]),
      changed: first.screen.some((v, i) => second.screen[i] !== v),
      error: error.type === 'error' && error.message,
      checkpoint: equal(first, restored), cold: equal(first, resumed),
      paused: progress.type === 'progress' && progress.target === 67_117 && progress.row > 61 &&
        pause.row >= progress.row && pause.row < progress.target,
      cancelled: equal(fresh, cancelled), replaced: equal(second, replaced),
      cleared: badMovie.type === 'error' && afterFailure.type === 'error',
    };
  }, { url: '/_astro/' + scripts[0], bytes: Array.from(cartridge()) });
  expect(result).toEqual({
    bytes: [256 * 240 * 4, 2048],
    ports: [[61,1,0], [62,0,1], [63,1,1], [64,0,0]],
    changed: true, error: expect.stringContaining('963'),
    checkpoint: true, cold: true, paused: true, cancelled: true, replaced: true, cleared: true,
  });
});
