import { expect, test } from '@playwright/test';
import { readdir, readFile } from 'node:fs/promises';
import { join, relative, sep } from 'node:path';

async function files(dir: string): Promise<string[]> {
  const entries = await readdir(dir, { withFileTypes: true });
  return (await Promise.all(entries.map(entry => {
    const path = join(dir, entry.name);
    return entry.isDirectory() ? files(path) : [path];
  }))).flat();
}

function imageChunk(bytes: Buffer, path: string) {
  expect(bytes.readUInt32LE(4) + 8, path).toBe(bytes.length);
  const chunks: string[] = [];
  for (let offset = 12; offset < bytes.length;) {
    expect(offset + 8, path).toBeLessThanOrEqual(bytes.length);
    const size = bytes.readUInt32LE(offset + 4);
    chunks.push(bytes.toString('ascii', offset, offset + 4));
    offset += 8 + size + (size % 2);
    expect(offset, path).toBeLessThanOrEqual(bytes.length);
  }
  expect(chunks, path).not.toContain('ANIM');
  expect(chunks, path).not.toContain('ANMF');
  const frames = chunks.filter(c => c === 'VP8L' || c === 'VP8 ');
  expect(frames, path).toHaveLength(1);
  return frames[0];
}

test('serve public WebPs unchanged and compress only generated illustrations', async ({ page, request }) => {
  const output = await files('dist');
  const pages = await Promise.all(output.filter(f => f.endsWith('.html')).map(f => readFile(f, 'utf8')));
  // Inspect the actual src and srcset URLs. Astro also puts the original in /_astro/.
  const { art, sticker } = await page.evaluate(html => {
    const art = new Set<string>();
    const parser = new DOMParser();
    let sticker: string | null = null;
    for (const text of html) {
      const doc = parser.parseFromString(text, 'text/html');
      sticker ??= doc.querySelector('#sticker-art')?.getAttribute('src') ?? null;
      // A game may place its printed label inside a vector cartridge shell.
      for (const image of doc.querySelectorAll('svg image[data-artwork]')) {
        art.add(image.getAttribute('href')!);
      }
      for (const img of doc.querySelectorAll<HTMLImageElement>('img[data-artwork]')) {
        art.add(img.getAttribute('src')!);
        for (const source of img.srcset.split(',')) {
          if (source.trim()) art.add(source.trim().split(/\s+/)[0]);
        }
      }
    }
    return { art: [...art], sticker };
  }, pages);

  expect(sticker).toBeTruthy();
  expect(art).not.toContain(sticker);
  const original = await readFile('src/assets/cartridge.webp');
  // The media catalog determines which sources may be lossy. Astro must
  // pass every public file through unchanged, including one-off pictures.
  const native = new Map((await files('public'))
    .filter(path => path.toLowerCase().endsWith('.webp'))
    .map(path => ['/' + relative('public', path).split(sep).map(encodeURIComponent).join('/'), path]));
  let masterChecked = false;
  const pending = new Set(art);
  for (const path of output) {
    const bytes = await readFile(path);
    const webp = bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP';
    expect(bytes.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff])), path).toBe(false);
    expect(bytes.toString('ascii', 4, 12), path).not.toMatch(/^ftypavi[fs]$/);
    expect(bytes.toString('hex', 0, 8), path).not.toBe('89504e470d0a1a0a');
    expect(bytes.toString('ascii', 0, 6), path).not.toMatch(/^GIF8[79]a$/);
    expect(path).not.toMatch(/\.(png|apng|jpe?g|gif|avif|bmp|jxl|tiff?|heic|ico)$/i);
    expect(webp, path).toBe(path.toLowerCase().endsWith('.webp'));
    if (!webp) continue;

    const url = '/' + relative('dist', path).split(sep).map(encodeURIComponent).join('/');
    const served = await request.get(url);
    expect(served.status(), url).toBe(200);
    expect(served.headers()['content-type'], url).toMatch(/^image\/webp\b/);
    expect((await served.body()).equals(bytes), url).toBe(true);
    const chunk = imageChunk(bytes, path);
    const source = native.get(url);
    if (source) {
      expect(bytes.equals(await readFile(source)), url).toBe(true);
      native.delete(url);
    } else if (pending.delete(url)) {
      expect(url).toMatch(/^\/_astro\//);
      expect(chunk, url).toBe('VP8 ');
    } else {
      expect(chunk, url).toBe('VP8L');
    }
    if (url === sticker) {
      expect(bytes.equals(original), 'full-size sticker changed').toBe(true);
      masterChecked = true;
    }
  }
  expect(masterChecked).toBe(true);
  expect([...native.keys()], 'missing native images').toEqual([]);
  expect(pending.size, 'missing artwork variants: ' + [...pending].join(', ')).toBe(0);
});

test.use({ deviceScaleFactor: 1 });

for (const [width, height, budgetKiB] of [[390, 844, 48], [1280, 900, 96]]) {
  test(`Leaner fits the ${budgetKiB}KiB budget at ${width}px and 1×`, async ({ page, request }) => {
    await page.setViewportSize({ width, height });
    await page.goto('/');
    const url = await page.locator('img.mascot[data-artwork]').evaluate(async (img: HTMLImageElement) => {
      await img.decode();
      return img.currentSrc;
    });
    const bytes = await (await request.get(url)).body();
    expect(imageChunk(bytes, url)).toBe('VP8 ');
    expect(bytes.length).toBeLessThanOrEqual(budgetKiB * 1024);
  });
}
