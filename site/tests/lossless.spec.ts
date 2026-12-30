import { expect, test } from '@playwright/test';
import { readdir, readFile } from 'node:fs/promises';
import { join, relative, sep } from 'node:path';

// Inspect every output file by signature, including Astro's generated variants.
test('every raster asset in the production build is a lossless WebP', async ({request}) => {
  async function files(dir: string): Promise<string[]> {
    const entries = await readdir(dir, { withFileTypes: true });
    return (await Promise.all(entries.map(entry => {
      const path = join(dir, entry.name);
      return entry.isDirectory() ? files(path) : [path];
    }))).flat();
  }
  const original = await readFile('src/assets/cartridge.webp');
  let nativeMascots = 0;
  let webps = 0;
  for (const path of await files('dist')) {
    const bytes = await readFile(path);
    const webp = bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP';
    expect(bytes.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff])), path).toBe(false);
    expect(bytes.toString('ascii', 4, 12), path).not.toMatch(/^ftypavi[fs]$/);
    expect(bytes.toString('hex',0,8), path).not.toBe('89504e470d0a1a0a');
    expect(bytes.toString('ascii',0,6), path).not.toMatch(/^GIF8[79]a$/);
    expect(path).not.toMatch(/\.(png|apng|jpe?g|gif|avif|bmp|jxl|tiff?|heic|ico)$/i);
    expect(webp, path).toBe(path.toLowerCase().endsWith('.webp'));
    if (!webp) continue;
    expect(bytes.readUInt32LE(4) + 8, path).toBe(bytes.length);
    const url = '/' + relative('dist', path).split(sep).map(encodeURIComponent).join('/');
    const served = await request.get(url);
    expect(served.status(), url).toBe(200);
    expect(served.headers()['content-type'], url).toMatch(/^image\/webp\b/);
    expect((await served.body()).equals(bytes), url).toBe(true);
    webps++;
    const chunks: string[] = [];
    for (let offset = 12; offset + 8 <= bytes.length;) {
      const type = bytes.toString('ascii', offset, offset + 4);
      const size = bytes.readUInt32LE(offset + 4);
      expect(offset + 8 + size, path).toBeLessThanOrEqual(bytes.length);
      // The manual uses the native sticker directly. Re-encoding it can
      // change RGB under zero alpha, even when the output is lossless.
      if (type === 'VP8L' && path.includes('cartridge.')) {
        const width = 1 + (bytes.readUInt16LE(offset + 9) & 0x3fff);
        if (width === 1254) {
          nativeMascots++;
          expect(bytes.equals(original), path).toBe(true);
        }
      }
      chunks.push(type);
      offset += 8 + size + (size % 2);
    }
    expect(chunks.filter(c => c === 'VP8L'), path).toHaveLength(1);
    expect(chunks, path).not.toContain('VP8 ');
    expect(chunks, path).not.toContain('ANIM');
  }
  expect(nativeMascots).toBe(1);
  expect(webps).toBeGreaterThanOrEqual(20);
});
