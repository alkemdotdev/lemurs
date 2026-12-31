import { expect, test } from '@playwright/test';
import { demo } from '../src/scripts/nes/demo';
import { MAX_FRAMES, type Command, type Reply, type Snapshot } from '../src/scripts/nes/protocol';

test('the NES worker replays exact boundaries and discards an edited future', async ({ page }) => {
  const opening = page.waitForEvent('worker');
  await page.goto('/docs/nes/');
  const url = (await opening).url();
  const result = await page.evaluate(async ({ url, image, limit }) => {
    const worker = new Worker(url, { type: 'module' });
    let id = 0;
    const send = (command: Command, wait = (s: Snapshot) => !s.seeking) =>
      new Promise<Snapshot>((resolve, reject) => {
        worker.onerror = event => reject(new Error(event.message));
        worker.onmessage = ({ data }: MessageEvent<Reply>) => {
          if (data.id !== id) return;
          if (data.type === 'error') reject(new Error(data.message));
          else if (wait(data)) resolve(data);
        };
        worker.postMessage({ ...command, id: ++id });
      });
    const seek = (frame: number) => send({ type: 'seek', frame });
    function difference(expected: Snapshot, actual: Snapshot) {
      for (const key of ['cycles', 'pc', 'a', 'x', 'y', 'p', 'sp', 'frame', 'dot', 'scanline',
        'ctrl', 'mask', 'status', 'pad', 'pad2', 'instruction'] as const) {
        if (expected[key] !== actual[key]) return { key, expected: expected[key], actual: actual[key] };
      }
      for (const key of ['ram', 'screen'] as const) {
        const a = expected[key], b = actual[key];
        if (a.length !== b.length) return { key, expected: a.length, actual: b.length };
        const offset = a.findIndex((value, i) => value !== b[i]);
        if (offset !== -1) return { key, offset, expected: a[offset], actual: b[offset] };
      }
      return null;
    }

    // The one-frame press affects the ship before the checkpoint at frame 60.
    const pads = new Uint8Array(64), pads2 = new Uint8Array(64);
    pads[57] = 0x80;
    pads2[57] = 0x40;
    const power = await send({ type: 'load', bytes: Uint8Array.from(image), pads, pads2 });
    const cold = await seek(64);
    const press = await seek(58);
    const inside = await send({ type: 'instruction' });
    const rewound = await seek(58);
    const restored = await seek(64);

    // A release after the first instruction can only apply to the next frame.
    await seek(57);
    await send({ type: 'instruction' });
    await send({ type: 'pad', mask: 0 });
    const locked = await send({ type: 'frame' });
    const released = await send({ type: 'frame' });
    await seek(57);
    await send({ type: 'pad', mask: 0 });
    const edit = await send({ type: 'frame' });
    const branch = await seek(64);

    await send({ type: 'seek', frame: limit }, s => s.seeking);
    const cancelled = await seek(0);
    const invalid = await seek(limit + 1).then(() => '', error => error.message);
    await send({ type: 'breakpoints', pc: [0x8001], ram: [] });
    const hit = await send({ type: 'play', speed: 2 }, s => !s.running);
    await send({ type: 'breakpoints', pc: [], ram: [0] });
    const changed = await send({ type: 'play', speed: 2 }, s => !s.running);
    const reset = await send({ type: 'reset' });
    worker.terminate();
    return {
      bytes: [cold.screen.length, cold.ram.length],
      controllers: [press.pad, press.pad2, released.pad, released.pad2],
      advanced: inside.cycles > press.cycles && inside.frame === press.frame,
      rewind: difference(press, rewound), checkpoint: difference(cold, restored), locked: difference(press, locked),
      editedLength: edit.length, delta: cold.ram[1] - branch.ram[1],
      pixelsChanged: cold.screen.some((v, i) => v !== branch.screen[i]),
      cancel: difference(power, cancelled), invalid,
      pc: hit.pc, reason: changed.reason, reset: difference(power, reset), resetLength: reset.length,
    };
  }, { url, image: Array.from(demo()), limit: MAX_FRAMES });
  expect(result).toEqual({
    bytes: [256 * 240 * 4, 2048],
    controllers: [0x80, 0x40, 0, 0],
    advanced: true, rewind: null, checkpoint: null, locked: null,
    editedLength: 58, delta: 1, pixelsChanged: true, cancel: null,
    invalid: expect.stringContaining(String(MAX_FRAMES)),
    pc: 0x8001, reason: expect.stringContaining('$0000'), reset: null, resetLength: 0,
  });
});
