import { expect, test, type Locator } from '@playwright/test';

const article = '/nes/games/kungfu/articles/air-stairs/';

// Native hashes are from individual capture frames before packing, independent
// of the web viewer, its frame mapping, the WebPs and their manifest.
async function picture(panel: Locator) {
  return panel.locator('.screen img').evaluate(async (image: HTMLImageElement) => {
    await image.decode();
    const mask = image.parentElement!.getBoundingClientRect();
    const sheet = image.getBoundingClientRect();
    if (mask.width !== 256 || mask.height !== 240 ||
        sheet.width !== 2048 || sheet.height !== 1920)
      throw new Error('Expected a native 256 px × 240 px frame');
    const out = document.createElement('canvas');
    out.width = 256;
    out.height = 240;
    const ctx = out.getContext('2d')!;
    ctx.drawImage(image, mask.left-sheet.left, mask.top-sheet.top, 256, 240, 0, 0, 256, 240);
    const hash = await crypto.subtle.digest('SHA-256', ctx.getImageData(0, 0, 256, 240).data);
    return Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
  });
}

test('compare both floor 3 stair entries on one clock', async ({ page }) => {
  await page.goto(article);
  const clip = page.locator('[data-air=third]');
  const walk = clip.locator('[data-lane=original]');
  const jump = clip.locator('[data-lane=jump]');
  const range = clip.getByRole('slider');
  await expect(range).toHaveValue('7551');
  expect(await picture(walk)).toBe('8914bbd1d5e56ffec5c93bfde586d05982b7728cf679d874a1dd65199dfec6ec');
  expect(await picture(jump)).toBe('0d86acdb20e7f08edb375a50f0c5fe0185008a4acb93344037838465e9431ec1');
  await clip.locator('[data-stop="7454"]').click();
  await expect(walk.locator('[data-held]')).toHaveText('Left');
  await expect(jump.locator('[data-held]')).toHaveText('No buttons');
  await clip.locator('[data-stop="7533"]').click();
  await expect(jump.locator('[data-held]')).toHaveText('Left + Up');
  await expect(jump.locator('[data-key].held')).toHaveCount(2);
  expect(await picture(jump)).toBe('452fcd794613eb3142e4d9a4236aa2b3007a3dee20a1f564a486d7c9f130b279');
  await range.press('ArrowRight');
  await expect(jump.locator('[data-held]')).toHaveText('Left + Up');
  await range.press('ArrowRight');
  await expect(jump.locator('[data-held]')).toHaveText('Left');
  await range.fill('7559');
  const prior = await jump.locator('.screen img').getAttribute('src');
  await range.press('ArrowRight');
  await expect(jump.locator('.screen img')).not.toHaveAttribute('src',prior!);
  expect(await picture(jump)).toBe('d32e8a97fa559001804f402b8410b4c5c1f45458de491355ced3b1f08d91aab4');
  await range.fill('7877');
  await expect(walk.locator('[data-stage]')).toHaveText('Rise 8 of 9');
  await expect(jump.locator('[data-stage]')).toHaveText('Rise 7 of 7');
  await clip.locator('[data-stop="8422"]').click();
  await expect(jump.locator('[data-stage]')).toHaveText('Floor 4 loaded');
  await expect(walk.locator('[data-stage]')).toHaveText('Bonus');
  await range.press('End');
  await expect(clip.locator('[data-next]')).toBeDisabled();
  expect(await picture(jump)).toBe('65b5f1ec1406cb587f11da21dfc32ff1ab09b78dd2fdf6417b9b923512f19f9e');
  await clip.getByRole('button',{name:'Replay',exact:true}).click();
  await expect(range).not.toHaveValue('8465');
  await clip.locator('[data-reset]').click();
  await expect(range).toHaveValue('7432');
  await expect(clip.locator('[data-back]')).toBeDisabled();
  await expect(page.locator('[data-air=first] [data-frame]')).toHaveText('Frame 1,996');
});

test('the floor 1 replay and instructions work without scripts', async ({browser}) => {
  const page = await browser.newPage({javaScriptEnabled:false,viewport:{width:320,height:740}});
  try {
    await page.goto(article);
    const clip = page.locator('[data-air=first]');
    await expect(clip.locator('[data-controls]')).toBeHidden();
    await expect(clip.locator('[data-frame]')).toHaveText('Frame 1,996');
    expect(await picture(clip.locator('[data-lane=original]'))).toBe('54a6fa388fdf9a1dbe2ec396fc92fc208a4c31961948378353e38f53b790125d');
    expect(await picture(clip.locator('[data-lane=jump]'))).toBe('82a6493cb8b9b0ab51770aa8a6dccd66a530d27901f5186cc1073640e869f383');
    await expect(page.getByText('The second jump now starts on frame 7,522.')).toHaveCount(1);
    await expect(page.locator('main a[download$=".csv"]')).toHaveCount(2);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
  } finally { await page.close(); }
});
