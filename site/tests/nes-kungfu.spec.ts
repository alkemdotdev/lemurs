import { expect, test } from '@playwright/test';

const home = '/games/nes/kungfu/';

test('the first clear uses visible edges and keeps the three tied inputs', async ({ page }) => {
  await page.goto('/games/');
  await page.getByRole('searchbox', { name: 'Find a game' }).fill('kung');
  await page.getByRole('link', { name: /^Kung Fu/ }).click();
  await expect(page).toHaveURL(new RegExp(home + '$'));
  await expect(page.locator('#board tbody data')).toHaveText('3:30.287');
  await page.getByRole('link', { name: 'All 24 runs' }).click();
  const rows = page.locator('#game-a tbody tr');
  await expect(rows).toHaveCount(24);
  await expect(page.locator('#game-a summary').filter({ hasText: 'Starting input' })).toHaveCount(3);
  await expect(page.locator('#M6908')).toContainText('Reference only');
  for (const id of ['Skim', 'Tap', 'LateTurn']) {
    await page.locator('#'+id+' summary').click();
    await expect(page.locator('#'+id+' dd')).toHaveText(['487','13,125','12,638 frames','13,091 frames']);
  }
  await page.locator('#M1358 summary').click();
  await expect(page.locator('#M1358 dd')).toHaveText(['489','13,325','12,836 frames','13,290 frames']);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test('the comparison keeps leg times and cumulative leads separate', async ({ page }) => {
  await page.goto(home+'articles/first-clear/');
  const legs = page.locator('.leg strong');
  await expect(legs).toHaveText(['77f ahead','99f ahead','154f ahead','165f ahead','165f ahead']);
  await expect(page.locator('.bar').last()).toHaveText('Tied');
  const compare = page.getByRole('combobox', { name: 'Compare Skim with' });
  await compare.selectOption('Cross');
  await expect(legs).toHaveText(['Tied','Tied','Tied','Tied','14f ahead']);
  await compare.selectOption('Tap');
  await expect(legs).toHaveText(Array(5).fill('Tied'));
  await compare.selectOption('M1358');
  await expect(legs.last()).toHaveText('198f ahead');
  await expect(page.locator('figure img')).toHaveJSProperty('naturalWidth', 800);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test('the position and bonus diagrams work with the keyboard and no script', async ({ browser }) => {
  const page = await browser.newPage({ javaScriptEnabled:false, viewport:{width:320,height:800} });
  try {
    await page.goto(home+'articles/technique/');
    const prior = page.getByRole('radio', { name:/Frame 1,968/ });
    await expect(prior).toBeChecked();
    await prior.press('ArrowRight');
    await expect(page.locator('.readout:visible')).toContainText('Skim · 8 px · Stairs');
    await expect(page.locator('.readout:visible')).toContainText('Left only · 8 px · Blocked');
    await page.goto(home+'articles/bonus/');
    await expect(page.locator('.selected:visible')).toContainText('frame 8,477');
    await page.getByRole('radio', {name:'192 / 256'}).press('ArrowRight');
    await expect(page.locator('.selected:visible')).toContainText('frame 8,488');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally {
    await page.close();
  }
});
