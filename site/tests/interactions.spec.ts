import { expect, test } from '@playwright/test';

const game = '/nes/games/switchback/';

test('the homepage explains Lemurs and links to the games and worked examples', async ({ page }) => {
  await page.goto('/');
  await expect(page.locator('h1')).toContainText('Speedruns you can take apart.');
  await page.getByRole('link', { name: 'How it works' }).click();
  const project = page.getByRole('region', { name: 'How Lemurs works' });
  await expect(project.getByRole('heading', { name: 'How Lemurs works' })).toBeInViewport();
  await expect(project).toContainText('Formal mathematics in Lean');
  await expect(project).toContainText('targeted exhaustive search and reusable tooling');
  await expect(project.getByRole('link', { name: 'See the stair model' }))
    .toHaveAttribute('href', '/nes/games/kungfu/articles/bonus/');
  await expect(project.getByRole('link', { name: 'Compare the two inputs' }))
    .toHaveAttribute('href', '/nes/games/kungfu/articles/first-clear/');
  await page.getByRole('link', { name: 'Explore the games' }).click();
  await expect(page).toHaveURL(/\/games\/$/);
});

test('home comparison and search', async ({ page }) => {
  await page.goto('/');
  await page.getByRole('button', { name: 'Wait 1 tick' }).click();
  await expect(page.locator('[data-readout]')).toHaveText('0 stalls · 337 racing ticks');
  await expect(page.locator('[data-caption]')).toContainText('Past the first hazard');
  await expect(page.getByRole('button', { name: 'Wait 1 tick' })).toHaveAttribute('aria-pressed', 'true');
  await page.getByRole('button', { name: 'Boost now' }).click();
  await expect(page.locator('[data-readout]')).toHaveText('3 stalls · 408 racing ticks');

  await page.getByRole('button', { name: 'Search Lemurs' }).click();
  const dialog = page.getByRole('dialog', { name: 'Search Lemurs' });
  const search = dialog.getByRole('searchbox');
  await expect(search).toBeFocused();
  await search.fill('switchback');
  await expect(dialog.getByRole('link', { name: /Switchback for the NES/ })).toBeVisible();
  await search.fill('no-such-game-xyz');
  await expect(dialog.getByRole('status')).toBeVisible();
  // The first Escape clears a nonempty native search field.
  await search.fill('');
  await page.keyboard.press('Escape');
  await expect(dialog).not.toBeVisible();
  await page.keyboard.press('/');
  await expect(dialog).toBeVisible();
  await search.fill('Switchback for the NES');
  await search.press('Enter');
  await expect(page).toHaveURL(new RegExp(`${game}$`));
});

test('game filters combine and clear', async ({ page }) => {
  await page.goto('/games/');
  await expect(page.getByRole('link', { name: 'Explore NES' })).toHaveAttribute('href', '/nes/');
  // The directory includes shared pages, custom games and links to proofs.
  for (const [href, title] of [
    ['/nes/games/kungfu/', 'Kung Fu'],
    ['/nes/games/smb1/', 'Super Mario Bros.'],
    ['/nes/games/switchback/', 'Switchback'],
    ['/docs/lean/dash/', 'Dash'],
  ]) {
    await expect(page.locator(`main a.game[href="${href}"] h2`)).toHaveText(title);
  }
  const item = page.getByRole('link', { name: /Switchback/ });
  const mario = page.getByRole('link', { name: /Super Mario Bros/ });
  const dash = page.getByRole('link', { name: /Dash/ });
  const query = page.getByRole('searchbox', { name: 'Find a game' });
  await page.getByLabel('Platform').selectOption('nes');
  await expect(mario).toBeVisible();
  await expect(dash).toBeHidden();
  await query.fill('switchback');
  await expect(mario).toBeHidden();
  await expect(item).toBeVisible();
  await query.fill('missing');
  await expect(item).toBeHidden();
  await expect(page.locator('.page [role=status]')).toBeVisible();
  await query.fill('');
  await expect(item).toBeVisible();
  await page.getByLabel('Platform').selectOption('toy');
  await expect(dash).toBeVisible();
  await expect(mario).toBeHidden();
  await expect(item).toBeHidden();
});

test('NES games use the platform URL and link back to the system', async ({ page }) => {
  for (const slug of ['kungfu', 'smb1', 'switchback']) {
    const path = `/nes/games/${slug}/`;
    await page.goto(path);
    await expect(page.locator('link[rel=canonical]')).toHaveAttribute('href', 'https://lemurs.alkem.dev' + path);
    await expect(page.locator('nav.primary [aria-current]')).toHaveText('Games');
    await expect(page.locator('main header a[href="/nes/"]')).toContainText('NES');
  }
});

test('replay deep link, frame steps and controllers stay synchronized', async ({ page }) => {
  await page.goto(`${game}?frame=11#replay`);
  const player = page.locator('[data-replay]');
  const immediate = player.locator('[data-run=immediate]');
  const delayed = player.locator('[data-run=delayed]');
  await expect(player).toHaveAttribute('data-frame', '11');
  await expect(immediate.locator('.pad')).toHaveAttribute('aria-label', 'Held Start');
  await player.getByRole('button', { name: 'Next frame' }).click();
  await expect(player).toHaveAttribute('data-frame', '12');
  await expect(immediate.locator('.pad')).toHaveAttribute('aria-label', 'Held Right + A');
  await expect(delayed.locator('.pad')).toHaveAttribute('aria-label', 'No buttons held');
  await expect(immediate.locator('canvas')).toHaveAttribute('aria-label', 'Immediate boost, frame 12');
  await expect(delayed.locator('[data-position]')).toHaveText('1 progress unit');
  await player.getByRole('button', { name: 'Previous frame' }).click();
  await expect(delayed.locator('.pad')).toHaveAttribute('aria-label', 'Held Start');
  await player.getByLabel('Replay frame').fill('91');
  await expect(player).toHaveAttribute('data-frame', '91');
  await expect(immediate.locator('[data-state]')).toHaveText('Stall · 24 ticks');
  await expect(delayed.locator('[data-position]')).toHaveText('159 progress units');
  await player.getByRole('button', { name: 'Both finished' }).click();
  await expect(player).toHaveAttribute('data-frame', '419');
  await expect(delayed.locator('.pad')).toHaveAttribute('data-frame', '348');
  await expect(immediate.locator('[data-position]')).toHaveText('Finished at frame 419');
  await expect(player.getByRole('button', { name: 'Next frame' })).toBeDisabled();
  await player.getByRole('button', { name: 'Restart' }).click();
  await expect(player).toHaveAttribute('data-frame', '1');
  await expect(immediate.locator('.pad')).toHaveAttribute('aria-label', 'No controller poll');
  await expect(player.getByRole('button', { name: 'Previous frame' })).toBeDisabled();
  await player.getByLabel('Playback speed').selectOption('0.125');
  await player.getByRole('button', { name: 'Play', exact: true }).click();
  await expect(player.getByRole('button', { name: 'Pause' })).toBeVisible();
  await expect.poll(async () => Number(await player.getAttribute('data-frame'))).toBeGreaterThan(1);
  await player.getByRole('button', { name: 'Pause' }).click();
  await expect(player.getByRole('button', { name: 'Play', exact: true })).toBeVisible();
});

test('manual controls and navigation', async ({ page }) => {
  await page.goto('/style/');
  await page.locator('[data-delay="1"]').click();
  await expect(page.locator('#position')).toHaveText('159');
  await expect(page.locator('#finish')).toHaveText('337');
  const art = page.locator('#sticker-art');
  await expect.poll(() => art.evaluate(img => [(img as HTMLImageElement).naturalWidth, (img as HTMLImageElement).naturalHeight])).toEqual([1254, 1254]);
  const depth = page.locator('#depth');
  await expect(depth).toBeVisible();
  await depth.fill('500');
  await expect(depth).toHaveAttribute('aria-valuetext', '50% of the way into the label');
  await expect(page.locator('#zoom')).toBeVisible();
  const pixels = await page.locator('#zoom').evaluate(canvas => {
    const data = (canvas as HTMLCanvasElement).getContext('2d')!.getImageData(0, 0, 1040, 1040).data;
    return new Set(Array.from({ length: 100 }, (_, i) => data[(i * 10399) * 4])).size;
  });
  expect(pixels).toBeGreaterThan(1);
  await page.locator('#reset').click();
  await expect(depth).toHaveValue('0');
  await expect(page.locator('#zoom')).toBeHidden();
  await page.getByRole('link', { name: 'One-page reference' }).click();
  await expect(page).toHaveURL(/\/style\/reference\/$/);
  await expect(page.getByRole('link', { name: 'Full manual' })).toHaveAttribute('href', '/style/');
});

test('key pages fit the viewport', async ({ page }) => {
  for (const route of ['/', '/games/', game, game+'boost-timing/', '/blog/', '/blog/inside-the-cartridge/', '/guide/', '/guide/contribute/', '/docs/', '/docs/lean/', '/docs/rust/', '/docs/replay/', '/style/', '/style/reference/']) {
    await page.goto(route);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), route).toBeLessThanOrEqual(1);
  }
});


test('article frame link opens the matching replay', async ({ page }) => {
  await page.goto(`${game}boost-timing/`);
  await page.getByRole('link', { name: 'Compare frame 91' }).click();
  await expect(page).toHaveURL(/\?frame=91#replay$/);
  await expect(page.locator('[data-replay]')).toHaveAttribute('data-frame', '91');
});

test('the frame inspector links the measured sample to the player', async ({ page }) => {
  await page.goto('/docs/replay/');
  await expect(page.locator('#stall')).toHaveText('24 racing ticks');
  await page.locator('#track').selectOption('delayed');
  await expect(page.locator('#stall')).toHaveText('0 racing ticks');
  await page.locator('#frame').fill('12');
  await expect(page.locator('#pad')).toHaveText('Neutral (0)');
  await page.locator('#number').fill('13');
  await page.locator('#number').press('Enter');
  await expect(page.locator('#pad')).toHaveText('A + Right (129)');
  await page.locator('#compare').click();
  await expect(page.locator('[data-replay]')).toHaveAttribute('data-frame', '13');
});

test('the Dash proof and the failing input are visible in the Lean source', async ({ page }) => {
  await page.goto('/docs/lean/dash/');
  await expect(page.locator('#withoutIRQ')).toContainText('induction bs generalizing s');
  await expect(page.locator('#counterexample')).toContainText('[true, true] ≠ positions');
});

test('home art loads a responsive image', async ({ page }) => {
  await page.goto('/');
  const mascot = page.locator('img.mascot');
  await expect.poll(() => mascot.evaluate(img => (img as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
  expect(await mascot.evaluate(img => (img as HTMLImageElement).currentSrc)).toContain('webp');
});

test('Switchback starts when the first animation timestamp predates Play', async ({ page }) => {
  await page.goto(game + '?frame=1#replay');
  const player = page.locator('[data-replay]');
  await expect(player).toHaveAttribute('data-frame', '1');
  await player.getByRole('button', { name: 'Play', exact: true }).evaluate((button: HTMLButtonElement) => {
    // Deliver only the first callback with the timestamp of a slightly earlier paint.
    const original = window.requestAnimationFrame;
    const paint = performance.now() - 1;
    window.requestAnimationFrame = callback => original(() => callback(paint));
    try { button.click(); } finally { window.requestAnimationFrame = original; }
  });
  await expect.poll(async () => Number(await player.getAttribute('data-frame'))).toBeGreaterThan(1);
  await expect(player.getByRole('alert')).toBeHidden();
});
