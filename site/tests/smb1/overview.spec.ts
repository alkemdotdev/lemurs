import { expect, test } from '@playwright/test';

const home = '/games/nes/smb1/';

test('show records, recent results and articles on the game home', async ({ page }) => {
  await page.goto(home);
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', {level: 1})).toHaveText('Super Mario Bros.');
  await expect(main.locator('input[type=range], figure')).toHaveCount(0);
  await expect(main).not.toContainText('HappyLee');
  await expect(main.locator('header p')).toHaveCount(1);
  const records = main.getByRole('table', {name:'Records'});
  await expect(records.locator('tbody tr:visible')).toHaveCount(5);
  await expect(records).toContainText('4:57.310');
  await expect(records).toContainText('18:36.777');
  await expect(records).toContainText('62 presses');
  await expect(records).toContainText('1,431 coins');
  await main.getByRole('button', {name:'Show all 9 categories'}).click();
  await expect(records.locator('tbody tr:visible')).toHaveCount(9);
  await main.getByRole('button', { name: 'Show fewer categories' }).click();
  await expect(records.locator('tbody tr:visible')).toHaveCount(5);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
  await expect(main.getByRole('table', {name:'Recent results'}).locator('tbody tr').first()).toContainText('M6972');
  await expect(main.getByRole('region', {name: 'Articles'}).getByRole('link')).toHaveCount(5);
});

test('category and recent links point to credited runs, with separate clocks', async ({ page }) => {
  await page.goto(home);
  await page.getByRole('link', { name: 'Maximum coins' }).click();
  await expect(page).toHaveURL(/\/runs\/#maximum-coins$/);
  await expect(page.locator('main tbody tr')).toHaveCount(11);
  const coins = page.locator('#M2977');
  await expect(coins).toContainText('TEHH_083');
  await expect(coins).toContainText('94,370 frames');
  await expect(coins).toContainText('26:10.247');
  await expect(coins.getByRole('link', {name:'1,431 coins'})).toHaveAttribute('href', /^https:/);
  await page.goBack();
  await page.getByRole('link', { name: 'M6972' }).click();
  await expect(page.locator('tr:target')).toContainText('Mars608, HappyLee');
  await expect(page.getByRole('link', {name:'M6972'})).toHaveAttribute('href', 'https://toolassisted.run/runs/M6972/');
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
    await expect(page.locator('#board tbody tr:visible')).toHaveCount(9);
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
