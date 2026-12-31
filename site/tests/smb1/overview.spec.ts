import { expect, test } from '@playwright/test';

const home = '/games/nes/smb1/';

test('show records, recent results and articles on the game home', async ({ page }) => {
  await page.goto(home);
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', {level: 1})).toHaveText('Super Mario Bros.');
  await expect(main.locator('input[type=range], figure')).toHaveCount(0);
  await expect(main).not.toContainText('HappyLee');
  await expect(main.locator('header p')).toHaveCount(1);
  const records = main.getByRole('table', { name: 'Records' });
  await expect(records.locator('tbody a')).toHaveText(['Any%', 'Warpless', 'Any%']);
  await expect(records.locator('tbody data:visible')).toHaveText(['4:57.310', '18:36.777', '4:55.159']);
  await expect(records.getByRole('columnheader', { name: 'Best movie time' })).toBeVisible();
  await expect(main.getByRole('link', { name: 'All 4 runs' })).toBeVisible();
  await expect(main.locator('[data-expand]')).toHaveCount(0);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
  const recent = main.getByRole('table', { name: 'Recent results' });
  await expect(recent.locator('tbody a')).toHaveText(['M6622', 'M3728', 'M1715', 'M663']);
  await expect(main.getByRole('region', { name: 'Articles' }).getByRole('link')).toHaveCount(5);
});

test('Any% keeps NTSC and PAL separate and credits each run', async ({ page }) => {
  await page.goto(home);
  await page.getByRole('link', { name: 'Any% · NTSC' }).click();
  await expect(page).toHaveURL(/\/runs\/#warps$/);
  await expect(page.locator('main section h2')).toHaveText(['Any% · NTSC', 'Warpless · NTSC', 'Any% · PAL']);
  await expect(page.locator('main tbody tr')).toHaveCount(4);
  await expect(page.locator('#warps tbody a')).toHaveText(['M1715', 'M663']);
  const best = page.locator('#M1715');
  await expect(best).toContainText('HappyLee');
  await expect(best).toContainText('17,868 frames');
  await expect(best).toContainText('4:57.310');
  await page.goBack();
  await page.getByRole('link', { name: 'M6622' }).click();
  await expect(page.locator('#pal-warps tr:target')).toContainText('4:55.159');
  await expect(page.getByRole('link', { name: 'M6622' })).toHaveAttribute('href', 'https://toolassisted.run/runs/M6622/');
});

test('old bookmarks and movement steps open the intended replay frame', async ({ page }) => {
  await page.goto(home + '?frame=306#comparison');
  await expect(page).toHaveURL(/\/articles\/first-step\/\?frame=306#comparison$/);
  await expect(page.getByLabel('Comparison frame')).toHaveValue('306');
  await page.goto(home);
  await page.getByRole('link', { name: 'Movement and subpixels' }).click();
  await page.getByRole('link', { name: /Frame 344/ }).click();
  await expect(page.getByLabel('Comparison frame')).toHaveValue('344');
  await expect(page.locator('[data-run=right] [data-x]')).toHaveText('X 78 px');
});

test.describe('read the game and compare mechanics without scripts', () => {
  test.use({ javaScriptEnabled: false });
  test('all categories, Warp Zones, enemy thresholds and timing remain available', async ({ page }) => {
    await page.goto(home);
    await expect(page.locator('#board tbody tr:visible')).toHaveCount(3);
    await page.getByRole('link', { name: 'Worlds and Warp Zones' }).click();
    await page.getByLabel('4-2 vine').check();
    await expect(page.locator('figure strong:visible')).toHaveText('From 4-2 vine to 6-1 / 7-1 / 8-1');
    await page.getByLabel('4-2 ceiling').check();
    await expect(page.locator('figure strong:visible')).toHaveText('From 4-2 ceiling to 5-1');
    await page.goBack();
    await page.getByRole('link', { name: 'Enemy spawning' }).click();
    await expect(page.locator('figure p:visible')).toContainText('In range.');
    await page.getByLabel('48 px').check();
    await expect(page.locator('figure p:visible')).toContainText('Out of range.');
    await page.goBack();
    await page.getByRole('link', { name: 'The 21-frame rule' }).click();
    await expect(page.locator('tbody tr td:last-child')).toHaveText(['Frame 21','Frame 21','Frame 42']);
  });
});
