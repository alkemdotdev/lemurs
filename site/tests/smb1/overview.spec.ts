import { expect, test } from '@playwright/test';

const home = '/nes/games/smb1/';

test('show records, recent results and articles on the game home', async ({ page }) => {
  await page.goto(home);
  const main = page.getByRole('main');
  await expect(main.getByRole('heading', {level: 1})).toHaveText('Super Mario Bros.');
  await expect(main.locator('input[type=range], figure')).toHaveCount(0);
  await expect(main).not.toContainText('HappyLee');
  await expect(main.locator('header p')).toHaveCount(1);
  await expect(main).not.toContainText('PAL');
  const records = main.getByRole('table', { name: 'NTSC records' });
  await expect(records.locator('tbody th a')).toHaveText(['Any%', 'Any% (no ACE)', 'Warpless']);
  await expect(records.locator('tbody data:visible')).toHaveText(['0:56.390', '4:57.310', '18:36.777']);
  await expect(records.locator('tbody td:last-child a')).toHaveText(['0:56.390', '4:57.310', '18:36.777']);
  await expect(main.getByRole('link', { name: 'All 7 runs' })).toBeVisible();
  await expect(main.locator('[data-expand]')).toHaveCount(0);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
  const recent = main.getByRole('table', { name: 'Recent results' });
  await expect(recent.locator('tbody a')).toHaveText(['elite', 'elite-plus', 'elian', 'ratnes']);
  await expect(main.getByRole('region', { name: 'Articles' }).getByRole('link')).toHaveCount(5);
});

test('open the first public Any% input and inspect all three ties', async ({ page }) => {
  await page.goto(home);
  await page.getByRole('link', { name: '0:56.390' }).click();
  await expect(page).toHaveURL(/\/runs\/#elian$/);
  await expect(page.locator('main')).not.toContainText('PAL');
  await expect(page.locator('tr:target')).toContainText('3,389 frames');
  await expect(page.locator('tr:target')).toContainText('Starting input');
  await expect(page.locator('main summary').filter({hasText: 'Lean NES + FCEUX 2.7.0'})).toHaveCount(6);
  await expect(page.locator('#any summary').filter({hasText: 'Starting input'})).toHaveCount(3);
  await expect(page.locator('#elian')).toContainText('Elián');
  for (const [id, date, rows, hash] of [
    ['elian', '2026-12-26', '4,090', '236912186e5cee7752f69a9ce4c98d16dba39f23a0730ff0f9d7223cbaf26d31'],
    ['elite', '2026-12-28', '5,390', '4b07c269b4b69ccf3dda4af7d5f0cddc16b5e9a5b453be887bc7081c59d29e8a'],
    ['elite-plus', '2026-12-28', '5,390', '6cc9cb0ef6161535c35140c6a170901dc3f6552087aa3e7f0163af6a75e2f752'],
  ]) {
    const run = page.locator('#' + id);
    await expect(run.locator('time')).toHaveAttribute('datetime', date);
    await run.locator('summary').click();
    await expect(run.locator('dd')).toHaveText(['42', '3,430', '3,389 frames', rows + ' frames']);
    await expect(run.locator('code')).toHaveText(hash);
    await expect(run.getByRole('link', { name: 'Open input file' })).toHaveAttribute('href', /\/[a-f0-9]{40}\/.*\.fm2$/);
  }
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
  await page.locator('#ratnes summary').click();
  await expect(page.locator('#ratnes dd')).toHaveText(['42', '3,457', '3,416 frames', '6,057 frames']);
  await page.locator('#M1715 summary').click();
  await expect(page.locator('#M1715 dd')).toHaveText(['42', '17,867', '17,826 frames', '17,868 frames']);
  await expect(page.locator('main section h2')).toHaveText(['Any%', 'Any% (no ACE)', 'Warpless', 'Sources and timing']);
  await expect(page.locator('main tbody tr')).toHaveCount(7);
  await expect(page.locator('#warps tbody th a')).toHaveText(['M1715', 'M663']);
  await expect(page.locator('#M1715')).toContainText('HappyLee');
  await expect(page.locator('#M1715')).toContainText('17,868 frames');
  await expect(page.locator('#M1715')).toContainText('4:57.310');
  await expect(page.locator('#sources')).toContainText('4:54.032');
  await page.goBack();
  await page.getByRole('link', { name: '18:36.777' }).click();
  await expect(page.locator('#warpless tr:target')).toContainText('18:36.777');
  await expect(page.getByRole('link', { name: 'M3728', exact: true })).toHaveAttribute('href', 'https://toolassisted.run/runs/M3728/');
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
    await expect(page.locator('#clocks + p + ul')).toContainText('first Start press');
    await page.getByText('Why the Warpless run can miss an input in World 3-1').click();
    await expect(page.locator('details .result')).toHaveText(['80 → 81', '80 → 80']);
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
  });
});
