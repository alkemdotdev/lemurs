import { expect, test } from '@playwright/test';
import { readFileSync } from 'node:fs';
import data from '../src/lib/dash-docs.json' with { type: 'json' };

const folder = 'Lemurs/Toy/Games/Dash';
const base = 'https://github.com/alkemdotdev/lemurs/blob/a3bf47fbec5ff19fd5f1c864878d75ff8a923252';
const files = ['Model', 'TraceExample'];
function source(file: string) {
  return readFileSync(`../${folder}/${file}.lean`, 'utf8').replaceAll('\r\n', '\n');
}

test('the first screen shows Lean and both complete files are readable without JavaScript', async ({ browser }) => {
  const page = await browser.newPage({ javaScriptEnabled: false, viewport: { width: 360, height: 760 } });
  await page.goto('/docs/lean/');
  await expect(page.locator('article details, article table, article input')).toHaveCount(0);
  await expect(page.locator('#State')).toBeInViewport();
  await expect(page.locator('#tick')).toBeInViewport();
  await expect(page.locator('article button:visible')).toHaveCount(0);
  for (const file of files) {
    const panel = page.locator('section#' + file);
    await expect(panel.locator('pre')).toBeVisible();
    expect(await panel.locator('pre code').textContent()).toBe(source(file));
    await expect(panel.locator('.toolbar a')).toHaveAttribute('href', `${base}/${folder}/${file}.lean`);
  }
  await page.getByRole('link', { name: 'Jump to the proof' }).click();
  await expect(page.locator('#withoutIRQ')).toBeInViewport();
  await page.close();
});

test('names point to the real definitions and each declaration links to its exact GitHub lines', async ({ page }) => {
  await page.goto('/docs/lean/');
  expect(data.declarations).toHaveLength(14);
  await expect(page.locator('code .block[id]')).toHaveCount(data.declarations.length);
  for (const d of data.declarations) {
    const block = page.locator('code #' + d.name);
    const expected = source(d.file).split('\n').slice(d.line - 1, d.end).join('\n') + '\n';
    expect(await block.textContent()).toBe(expected);
    await expect(block.getByRole('link', { name: d.name, exact: true })).toHaveAttribute(
      'href', `${base}/${folder}/${d.file}.lean#L${d.line}-L${d.end}`);
    for (const jump of await block.locator('a[href^="#"]').all()) {
      const name = (await jump.textContent())!;
      expect(d.uses).toContain(name);
      await expect(jump).toHaveAttribute('href', '#' + name);
    }
  }
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(1);
});

test('follow a reference across files and return to the proof with the keyboard', async ({ page }) => {
  await page.goto('/docs/lean/#noIRQ');
  const proof = page.locator('#noIRQ');
  await expect(proof).toBeInViewport();
  await proof.getByRole('link', { name: 'full', exact: true }).first().press('Enter');
  await expect(page.locator('#full')).toBeFocused();
  await page.locator('#full').getByRole('link', { name: 'tick', exact: true }).press('Enter');
  await expect(page).toHaveURL(/#tick$/);
  await expect(page.locator('#tick')).toBeFocused();
  await expect(page.locator('#tick')).toBeInViewport();
  await page.goBack();
  await expect(page).toHaveURL(/#full$/);
  await page.goBack();
  await expect(page).toHaveURL(/#noIRQ$/);
  await expect(proof).toBeInViewport();
});

test('the Rust example links to the failing input and the safe case in Lean', async ({ page }) => {
  for (const [name, target] of [
    ['two-move counterexample', 'counterexample'],
    ['proof for disabled interrupts', 'withoutIRQ'],
  ]) {
    await page.goto('/docs/rust/');
    await page.getByRole('link', { name }).click();
    await expect(page.locator('code .block:target')).toHaveAttribute('id', target);
    await expect(page.locator('code .block:target')).toBeInViewport();
  }
});

test('copy returns valid source without the line number gutter', async ({ page, context }) => {
  await context.grantPermissions(['clipboard-write', 'clipboard-read']);
  await page.goto('/docs/lean/');
  for (const file of files) {
    const button = page.locator('section#' + file + ' button');
    await button.click();
    await expect(button).toHaveText('Copied');
    expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(source(file));
  }
});
