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

test('the Switchback illustration reconstructs every pixel of frame 92’s crop', async ({ page }) => {
  await page.goto('/games/nes/switchback/boost-timing/');
  const result = await page.locator('.diagram .crop img').evaluateAll(async images => {
    const layers = await Promise.all(images.map(async node => {
      const image = node as HTMLImageElement;
      await image.decode();
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 32;
      const ctx = canvas.getContext('2d')!;
      ctx.drawImage(image, 152, 168, 32, 32, 0, 0, 32, 32);
      return ctx.getImageData(0, 0, 32, 32).data;
    }));
    const [track, glider, original] = layers;
    let mismatches = 0, coveredRed = 0, gliderPixels = 0;
    for (let i = 0; i < original.length; i += 4) {
      const background = glider[i] === 3 && glider[i + 1] === 3 && glider[i + 2] === 3;
      const layer = background ? track : glider;
      if (!background) {
        gliderPixels++;
        if (track[i] === 174 && track[i + 1] === 43 && track[i + 2] === 28) coveredRed++;
      }
      if (!layer.subarray(i, i + 4).every((value, channel) => value === original[i + channel])) {
        mismatches++;
      }
    }
    return { mismatches, coveredRed, gliderPixels };
  });
  expect(result).toEqual({ mismatches: 0, coveredRed: 5, gliderPixels: 109 });
});
