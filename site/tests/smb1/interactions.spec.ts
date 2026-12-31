import { expect, test } from '@playwright/test';
import { readFileSync } from 'node:fs';

const home = '/games/nes/smb1/';
const route = home + 'articles/first-step/';

test('find Super Mario Bros. by its game ID in both searches', async ({ page }) => {
  await page.goto('/games/');
  const field = page.getByRole('searchbox', { name: 'Find a game' });
  const game = page.locator('a.game[href="' + home + '"]');
  await field.fill('Super Mario Bros.');
  await expect(game).toBeVisible();
  await field.fill('  SMB1  ');
  await expect(game).toBeVisible({ timeout: 2000 });
  await expect(page.locator('a.game:visible')).toHaveCount(1);
  await page.getByLabel('Platform').selectOption('toy');
  await expect(game).toBeHidden();
  await page.getByRole('button', { name: 'Search Lemurs' }).click();
  const search = page.getByRole('dialog').getByRole('searchbox');
  await search.fill('smb1 1-1');
  await search.press('Enter');
  await expect(page).toHaveURL(new RegExp(route + '$'));
});

test('open the World 1-1 comparison and inspect the first changes', async ({ page }) => {
  await page.goto('/games/');
  await page.getByRole('link', { name: /Super Mario Bros/ }).click();
  await expect(page).toHaveURL(new RegExp(home + '$'));
  await page.getByRole('link', { name: 'World 1-1 frame comparison' }).click();
  await expect(page).toHaveURL(new RegExp(route + '$'));
  const slider = page.getByLabel('Comparison frame');
  const counters = page.locator('.values span');
  await expect(slider).toHaveValue('301');
  await expect(counters).toHaveText(['17 B', '110 px', '0 px']);
  await page.getByRole('button', { name: 'Previous frame' }).click();
  await expect(counters).toHaveText(['16 B', '0 px', '0 px']);
  await slider.press('ArrowLeft');
  await expect(counters).toHaveText(['0 B', '0 px', '0 px']);
  await expect(page.locator('.pad .held')).toHaveCount(0);

  await page.locator('.event').getByText('Frame 306').click();
  await expect(page).toHaveURL(/\?frame=306#comparison$/);
  await expect(counters).toHaveText(['32 B', '58 px', '1 px']);
  await expect(page.locator('[data-x]')).toHaveText(['X 40 px', 'X 41 px']);
  await expect(page.locator('[data-run=right] .held')).toHaveAttribute('data-key', 'Right');
  await expect(page.locator('[data-run=neutral] .pad')).toHaveAttribute('aria-label', 'No buttons held');
  await slider.press('ArrowLeft');
  await expect(counters).toHaveText(['17 B', '58 px', '0 px']);
  await page.reload();
  await expect(slider).toHaveValue('306');
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test('keyboard frame links move focus to the visible comparison slider', async ({ page }) => {
  await page.goto(route);
  const slider = page.getByLabel('Comparison frame');
  await page.getByRole('table').getByRole('link', { name: 'Frame 365' }).press('Enter');
  await expect(slider).toHaveValue('365');
  await expect(slider).toBeFocused();
  await expect(slider).toBeInViewport({ ratio: 1 });
  await page.keyboard.press('ArrowLeft');
  await expect(slider).toHaveValue('364');
  await page.keyboard.press('Tab');
  await expect(page.getByRole('button', { name: 'Play', exact: true })).toBeFocused();
});

test('scrubbing pauses playback and keeps the one-frame Start press', async ({ page }) => {
  await page.goto(route + '?frame=365#comparison');
  const slider = page.getByLabel('Comparison frame');
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  await expect(button('Next frame')).toBeDisabled();
  await expect(page.locator('.values span')).toHaveText(['41 B', '7,301 px', '69 px']);
  await page.getByLabel('Playback speed').selectOption('15');
  await button('Replay').click();
  await expect(button('Pause')).toBeVisible();
  await expect.poll(async () => Number(await slider.inputValue())).toBeGreaterThan(1);
  await slider.fill('119');
  await expect(button('Play')).toBeVisible();
  await expect(page.locator('.pad .held')).toHaveCount(0);
  await button('Next frame').click();
  await expect(page.getByRole('img', { name: 'Held Start' })).toHaveCount(2);
  await button('Next frame').click();
  await expect(page.locator('.pad .held')).toHaveCount(0);
  await button('Restart').click();
  await expect(slider).toHaveValue('1');
  await expect(button('Previous frame')).toBeDisabled();
});

test('every displayed controller and difference matches its CSV row', async ({ page }) => {
  const csv = (file: string) => readFileSync('../Lemurs/NES/Games/SMB1/opening-' + file + '.csv', 'utf8')
    .trim().split('\n').slice(1).map(line => line.split(',').map(Number));
  const inputs = csv('inputs');
  const observations = csv('comparison');
  await page.goto(route);
  const actual = await page.getByLabel('Comparison frame').evaluate((slider: HTMLInputElement) => {
    return Array.from({ length: Number(slider.max) }, (_, i) => {
      slider.valueAsNumber = i + 1;
      slider.dispatchEvent(new Event('input'));
      const text = (selector: string) => [...document.querySelectorAll(selector)].map(el => el.textContent);
      const selected = document.querySelector('.sample[data-selected]')!;
      return {
        frame: Number(selected.querySelector('span')!.textContent),
        keys: text('[data-held]'),
        positions: text('[data-x]'),
        counts: text('.values span'),
        marks: [...selected.querySelectorAll('i')].map(cell => cell.hasAttribute('data-different')),
      };
    });
  });
  const keys: Record<number, string> = { 0: 'Released', 8: 'Start', 128: 'Right' };
  expect(actual).toHaveLength(365);
  observations.forEach(([frame, neutral, right, pixels, ram], i) => {
    expect(actual[i], 'frame ' + frame).toEqual({
      frame,
      keys: inputs[i].slice(1, 3).map(mask => keys[mask]),
      positions: [neutral, right].map(x => `X ${x} px`),
      counts: [ram + ' B', pixels.toLocaleString('en-US') + ' px', Math.abs(right - neutral) + ' px'],
      marks: [ram !== 0, pixels !== 0, neutral !== right],
    });
  });
});

test.describe('static comparison', () => {
  test.use({ javaScriptEnabled: false });
  test('the still, measurements and linked sources survive without scripts', async ({ page }) => {
    await page.goto(route);
    await expect(page.locator('.controls')).toBeHidden();
    await expect(page.locator('.sample[data-selected] span')).toHaveText('301');
    await expect(page.locator('.values span')).toHaveText(['17 B', '110 px', '0 px']);
    await expect(page.locator('.pad .held')).toHaveAttribute('data-key', 'Right');
    await expect(page.getByRole('link', { name: 'Lean check' })).toHaveAttribute('href', /\/blob\/[a-f0-9]{40}\/.*Opening\.lean#L41-L50$/);
  });
});
