import { expect, test } from '@playwright/test';
import recording from '../../Lemurs/NES/Games/Switchback/trace.json' with { type: 'json' };

test('all Switchback frame pixels and input bytes match the original captures', async ({ page }) => {
  await page.goto('/');
  const results = await page.evaluate(async () => {
    const trace: typeof recording = await (await fetch('/replays/switchback/trace.json')).json();
    const { width, height, columns, rows } = trace;
    async function digest(bytes: Uint8Array<ArrayBuffer>) {
      const hash = await crypto.subtle.digest('SHA-256', bytes);
      return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2,'0')).join('');
    }
    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    const ctx = canvas.getContext('2d',{willReadFrequently:true})!;
    const results = [];
    for (const run of Object.values(trace.runs)) {
      const length = width * height * 4;
      const pixels = new Uint8Array(run.frames.length * length);
      let frame = 0;
      for (const src of run.sheets) {
        const img = new Image();
        img.src = src;
        await img.decode();
        for (let i=0; i<columns*rows && frame<run.frames.length; i++) {
          ctx.drawImage(img,i%columns*width, Math.floor(i/columns)*height,width,height,0,0,width,height);
          pixels.set(ctx.getImageData(0,0,width,height).data, frame++*length);
        }
      }
      results.push([frame, await digest(pixels), await digest(Uint8Array.from(run.frames,f=>f.pad))]);
    }
    return results;
  });
  expect(results).toEqual(Object.values(recording.runs).map(run=>[run.finishFrame,run.rgbaSha256,run.inputSha256]));
});
