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

const escape = '/blog/kung-fu-pass/';

test('the full Wizard turn plays from the setup through the climb', async ({page}) => {
  await page.goto(chapter);
  await page.locator('.prose a[href="' + escape + '"]').first().click();
  await expect(page).toHaveURL(/kung-fu-pass\/$/);
  const replay = page.locator('[data-escape="route"]');
  const range = replay.getByRole('slider');
  const pad = replay.locator('[data-pad]');
  await expect(replay.locator('[data-current]')).toHaveText('Frame 11,503');
  await expect(replay.locator('[data-play]')).toHaveText('Play');
  expect(await pixels(replay)).toBe('22cc3beb13b4376c87628ed577cff0f37465bd44feafc296acb6627c67a346c1');
  await range.press('Home');
  await expect(replay.locator('[data-prev]')).toBeDisabled();
  await expect(pad).toHaveText('Left');
  expect(await pixels(replay)).toBe('ae0326cf89b3bf340275804115c98008f7b3774a82fb8c64f6c7b7129881a049');
  await range.fill('11779');
  expect(await pixels(replay)).toBe('6760407089e7633200ea544996db8c14abeecbd043bf1f6b9edaaeccfc4b2a63');
  await range.press('ArrowRight');
  expect(await pixels(replay)).toBe('ac7bc3ed9366655cab4c68a635e4c82517da45d184636cca134e24e83d737cd5');
  await replay.locator('[data-seek="12337"]').click();
  await expect(pad).toHaveText('Right');
  await expect(replay.locator('[data-health]')).toHaveText('37 HP');
  expect(await pixels(replay)).toBe('af7ab0ab68e292834942e0f35295c70ca85ae9d0e77939dcabd16469f8e70a14');
  await replay.locator('[data-next]').click();
  await expect(pad).toHaveText('No buttons');
  await expect(replay.locator('.held')).toHaveCount(0);
  await replay.locator('[data-seek="12603"]').click();
  expect(await pixels(replay)).toBe('b49f645dbc6326e550f8dd43e508d3205010acc497edfc5153458d6900e57b2e');
  await range.press('End');
  await expect(replay.locator('[data-next]')).toBeDisabled();
  await expect(replay.locator('[data-play]')).toHaveText('Replay');
  await replay.getByRole('combobox').selectOption('2');
  await replay.locator('[data-start]').click();
  await expect(replay.locator('[data-play]')).toHaveText('Pause');
  await expect.poll(async () => Number(await range.inputValue())).toBeLessThan(11503);
  await replay.locator('[data-seek="11495"]').click();
  await expect(replay.locator('[data-play]')).toHaveText('Play');
  expect(await pixels(replay)).toBe('f5eea6d3a71346634a64dcef7238ec71b9e2e5415c6bb5f1e6203861e82d0410');
});

test('one extra frame of Left changes the two screen bytes at the edge', async ({page}) => {
  await page.goto(escape);
  const comparison = page.locator('[data-escape="compare"]');
  const pass = comparison.locator('[data-track="pass"]');
  const stay = comparison.locator('[data-track="stay"]');
  const range = comparison.getByRole('slider');
  await expect(comparison.locator('[data-position]')).toHaveText(['Front figure · 256 px','Front figure · 255 px']);
  await expect(comparison.locator('[data-health]')).toHaveText(['Low byte · 0','Low byte · 255']);
  expect(await pixels(pass)).toBe('05e77a988c8dbf5ba55a88f078c713a47b6381fa530d38633848c08b2fa1a6dc');
  expect(await pixels(stay)).toBe('41dbab0f38f0c8033ec6156d41f3cd5a35096d7496b490070e67c5e79f981cd0');
  for (const screen of await comparison.locator('.screen').all()) {
    const top = await screen.evaluate(element => element.getBoundingClientRect().top -
      element.querySelector('.crop')!.getBoundingClientRect().top);
    expect(top).toBe((await screen.boundingBox())!.height === 114 ? 102 : 0);
  }
  await range.press('ArrowRight');
  await expect(comparison.locator('[data-health]')).toHaveText(['Wizard behind','Wizard ahead']);
  await comparison.locator('[data-seek="11798"]').click();
  await expect(comparison.locator('[data-pad]')).toHaveText(['Left','Down']);
  await expect(pass.locator('.held')).toHaveAttribute('data-key','Left');
  await expect(stay.locator('.held')).toHaveAttribute('data-key','Down');
  expect(await pixels(pass)).toBe(await pixels(stay));
  await comparison.locator('[data-next]').click();
  await expect(comparison.locator('[data-pad]')).toHaveText(['Left','Left']);
  await comparison.locator('[data-seek="11880"]').click();
  expect(await pixels(pass)).toBe('dbeef41861ae4d1a93f596c3252b472e71bc09acf2be545d5eb168967d4bc623');
  expect(await pixels(stay)).toBe('e31b4055dd48413385456af54c67b19f6534b8b0b0894e0328352c814072d7b7');
  await range.fill('12231');
  await expect(stay.locator('[data-position]')).toHaveText('Thomas fell');
  await expect(page.locator('[data-escape="route"] [data-current]')).toHaveText('Frame 11,503');
  await page.getByText('Check why 29 steps give different answers in Lean').click();
  await expect(page.locator('details[open] pre')).toContainText('theorem edge_switch');
  await page.locator('details[open] a.original').click();
  await expect(page).toHaveURL(/DoubleExit\/#.*decision$/);
  await expect(page.locator(':target')).toHaveCount(1);
});
