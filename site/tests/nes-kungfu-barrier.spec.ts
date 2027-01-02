import { expect, test, type Locator } from '@playwright/test';

const chapter = '/blog/kung-fu-barrier/';

// Hash the rectangle the reader sees. The expected values come from the raw
// 256 × 240 capture, before packing pictures into sheets or running Astro.
async function pixels(scene: Locator) {
  return scene.locator('img').evaluate(async (image: HTMLImageElement) => {
    await image.decode();
    const frame = image.parentElement!.getBoundingClientRect();
    const sheet = image.getBoundingClientRect();
    const zoom = frame.width / 256;
    if (![1, 2].includes(zoom) || frame.height !== 240 * zoom ||
        sheet.width !== 2048 * zoom || sheet.height !== 1920 * zoom)
      throw new Error('Expected a native picture or an exact 2× enlargement');
    const canvas = document.createElement('canvas');
    canvas.width = 256;
    canvas.height = 240;
    const ctx = canvas.getContext('2d')!;
    ctx.drawImage(image, (frame.left-sheet.left)/zoom, (frame.top-sheet.top)/zoom,
      256, 240, 0, 0, 256, 240);
    const digest = await crypto.subtle.digest('SHA-256', ctx.getImageData(0, 0, 256, 240).data);
    return Array.from(new Uint8Array(digest), x => x.toString(16).padStart(2, '0')).join('');
  });
}

test('step through the Wizard swap across a sheet boundary', async ({ page }) => {
  await page.goto(chapter);
  const swap = page.locator('[data-gate="swap"]');
  const frame = swap.locator('[data-frame]');
  const range = swap.getByRole('slider');
  await expect(frame).toHaveText('Frame 11,562');
  expect(await pixels(swap)).toBe('c03a8af2228551d4f66e93e7b4b953f041f8850e26ab360976a2ded951349307');
  await range.fill('11593');
  expect(await pixels(swap)).toBe('a1f6d71063485f28f91837b7f55334f91dc719c26fc20f3b7eb5fac45429420f');
  await range.press('ArrowRight');
  await expect(frame).toHaveText('Frame 11,594');
  expect(await pixels(swap)).toBe('f5b2ede3d49560dc5428d422c723232ad8f702c629bb6f55cbbde6716d0cbee9');
  await swap.locator('[data-stop="12000"]').click();
  await expect(swap.locator('.readings p')).toContainText('13 px');
  expect(await pixels(swap)).toBe('738c8d53351e19685ada30ab1884e59c92154bf31f455272822e37f0c5039da1');
  await swap.getByRole('button', { name: 'Play' }).click();
  await expect(frame).not.toHaveText('Frame 12,000');
  await swap.locator('[data-stop="12134"]').click();
  await expect(swap.locator('[data-play]')).toHaveText('Play');
  await expect(frame).toHaveText('Frame 12,134');
  await range.press('End');
  await expect(swap.getByRole('button', { name: 'Next frame' })).toBeDisabled();
  await expect(frame).toHaveText('Frame 12,190');
  await swap.getByRole('button', { name: 'Restart' }).click();
  await expect(frame).toHaveText('Frame 11,530');
  await expect(swap.getByRole('button', { name: 'Previous frame' })).toBeDisabled();
  await expect(page.locator('[data-gate="contact"] [data-frame]')).toHaveText('Frame 7,568');
});

test('the lethal contact stays synchronized with the pad and the CPU proof', async ({ page }) => {
  await page.goto(chapter);
  const clip = page.locator('[data-gate="contact"]');
  await expect(clip.locator('[data-pad]')).toHaveText('Left');
  expect(await pixels(clip)).toBe('ba4f08eea0620a82c2171a65f20b9c9e2f3e1d006bba95ed081a9c512a16f8d8');
  await clip.getByRole('button', { name: 'Next frame' }).click();
  await expect(clip.locator('[data-pad]')).toHaveText('No buttons');
  expect(await pixels(clip)).toBe('757edc6a05b522046005a4ae1eb5dd44c0ab5862b49820af686a9f18eaab107a');
  await clip.getByRole('slider').press('End');
  await expect(clip.locator('[data-play]')).toHaveText('Replay');
  await clip.locator('[data-play]').click();
  await expect(clip.locator('[data-frame]')).not.toHaveText('Frame 7,599');
  await clip.locator('[data-reset]').click();
  await expect(clip.locator('[data-frame]')).toHaveText('Frame 7,566');
  const proof = page.getByText('Check which routes the time bound excludes');
  await proof.click();
  const section = page.locator('details').filter({has:proof});
  await expect(section.locator('pre')).toContainText('theorem no_fast_live_entry');
  await section.getByRole('link').click();
  await expect(page).toHaveURL(/WizardClock\/#.*fourth_load$/);
  await expect(page.locator(':target')).toHaveCount(1);
});
