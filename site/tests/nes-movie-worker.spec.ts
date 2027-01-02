import { expect, test } from '@playwright/test';
import { readdir } from 'node:fs/promises';
import type { Request as PairRequest, Reply as PairReply } from '../src/scripts/nes/compare-protocol';
import type { MovieCommand, MovieReply } from '../src/scripts/nes/movie-protocol';
import { cartridge } from './movie-cartridge';

test('the movie worker seeks both pads, cancels work and uses neutral input after the last row', async ({ page }) => {
  const scripts = (await readdir('dist/_astro')).filter(name => /^movie-worker-[\w-]+\.js$/.test(name));
  expect(scripts).toHaveLength(1);
  await page.goto('/nes/games/smb1/');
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

test('a pair seeks in lockstep, finds transient RAM changes and interrupts long scans', async ({ page }) => {
  const scripts = (await readdir('dist/_astro')).filter(name => /^compare-worker-[\w-]+\.js$/.test(name));
  expect(scripts).toHaveLength(1);
  await page.goto('/nes/games/smb1/');
  const result = await page.evaluate(async ({ url, bytes }) => {
    const worker = new Worker(url, { type: 'module' });
    const rom = Uint8Array.from(bytes);
    const header = [
      'version 3','emuVersion 20700','romFilename synthetic','romChecksum base64:AAAAAAAAAAAAAAAAAAAAAA==',
      'guid 00000000-0000-4000-8000-000000000001','port0 1','port1 1','port2 0','',
    ].join('\n');
    const idle = '|0|........|........||\n';
    const button = '|0|........|.......A||\n';
    const movie = (input: string) => ({
      bytes:new TextEncoder().encode(header + idle.repeat(60) + input + idle.repeat(19_939)), end:20_000,
    });
    worker.postMessage({type:'load',rom,a:movie(idle),b:movie(button)});
    let id = 0;
    function send(op: PairRequest, progress = false) {
      return new Promise<PairReply>((resolve,reject) => {
        worker.onerror = e => reject(Error(e.message));
        worker.onmessage = ({data}: MessageEvent<PairReply>) => {
          if (data.id === id && (progress || data.type !== 'progress')) resolve(data);
        };
        worker.postMessage({...op,id:++id});
      });
    }
    const frame = async (a: number,b: number) => {
      const reply = await send({type:'seek',a,b});
      if (reply.type !== 'frame') throw Error(JSON.stringify(reply));
      return reply.data;
    };
    const scan = async (first: number,last: number,offset: number,address?: number) => {
      const reply = await send({type:'scan',first,last,offset,address});
      if (reply.type !== 'difference') throw Error(JSON.stringify(reply));
      return reply.row;
    };
    const pulse = await scan(1, 94, 0);
    const hit = await frame(61,61);
    const before = await scan(1,60,0,1);
    const aligned = await scan(60,61,1,1);
    const clear = await scan(1,96,0,0);
    const bad = await send({type:'scan',first:1,last:10,offset:-1});
    const badAddress = await send({type:'scan',first:1,last:1,offset:0,address:2048});
    const progress = await send({type:'scan',first:1,last:20_000,offset:0,address:0}, true);
    worker.postMessage({type:'cancel'});
    // A second long seek may also yield before the cancel message is handled.
    await send({type:'seek',a:19000,b:19000}, true);
    const final = await frame(125,126);
    const reversed = await frame(61,61);
    const previous = await frame(60,60);
    const forward = await frame(61,61);
    worker.terminate();
    const matches = (x: typeof hit) => x.a.screen.every((v,i)=>hit.a.screen[i]===v)
      && x.b.screen.every((v,i)=>hit.b.screen[i]===v)
      && x.a.ram.every((v,i)=>hit.a.ram[i]===v) && x.b.ram.every((v,i)=>hit.b.ram[i]===v);
    return { pulse,before,aligned,clear,
      changed:hit.changed, pads:[hit.a.ram[1],hit.b.ram[1]],
      rows:[final.a.row,final.b.row], previous:previous.changed,
      rewind:matches(reversed) && matches(forward),
      bad:bad.type, badAddress:badAddress.type, progress:progress.type };
  }, { url:'/_astro/'+scripts[0], bytes:Array.from(cartridge()) });
  expect(result).toEqual({pulse:61, before:null, aligned:60, clear:null, changed:[1], pads:[0,1],
    rows:[125,126], previous:[], rewind:true, bad:'error', badAddress:'error', progress:'progress'});
});
