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
  await page.goto('/docs/lean/dash/');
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
  await page.goto('/docs/lean/dash/');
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
  await page.goto('/docs/lean/dash/#noIRQ');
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
  await page.goto('/docs/lean/dash/');
  for (const file of files) {
    const button = page.locator('section#' + file + ' button');
    await button.click();
    await expect(button).toHaveText('Copied');
    expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(source(file));
  }
});

test('find a hardware declaration from global search and follow its source links', async ({ page }) => {
  await page.goto('/docs/');
  await page.getByRole('button', { name: 'Search Lemurs' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('searchbox').fill('Console.externalRead');
  await dialog.getByRole('link', { name: /Search the Lean reference/ }).click();
  const search = page.getByRole('searchbox', { name: 'Search all Lean modules and declarations' });
  await expect(search).toHaveValue('Console.externalRead');
  await page.locator('.results a').first().click();
  await expect(page.locator('pre .block:target')).toContainText('private def externalRead');
  await page.locator('pre .block:target').getByRole('link', { name: 'PPU.cpuRead' }).click();
  await expect(page.locator('pre .block:target')).toContainText('def cpuRead');
  await expect(page.getByRole('heading', { name: 'PPURegisters.lean' })).toBeVisible();
  await page.goBack();
  const outline = page.locator('.outline');
  if (!await outline.evaluate(node => node.hasAttribute('open'))) await outline.locator(':scope > summary').first().click();
  await page.getByLabel('Find a declaration').fill('runFrameOrJam');
  await page.getByLabel('Find a declaration').press('Enter');
  await expect(page.locator('pre .block:target')).toContainText('def runFrameOrJam');
  await expect(page.locator('main header a[href="/nes/"]')).toHaveText('NES');
});

test('the source index preserves Dash bookmarks and finds a named proof', async ({ page }) => {
  await page.goto('/docs/lean/#withoutIRQ');
  await expect(page).toHaveURL(/\/docs\/lean\/dash\/#withoutIRQ$/);
  await expect(page.locator('#withoutIRQ')).toBeInViewport();
  await page.goto('/docs/lean/');
  const query = page.getByRole('searchbox', { name: 'Search all Lean modules and declarations' });
  await query.fill('theorem odd_render_frame_length');
  await page.locator('.results a').first().click();
  await expect(page.locator('pre .block:target')).toContainText('theorem odd_render_frame_length');
  await page.goBack();
  await expect(query).toHaveValue('theorem odd_render_frame_length');
  await query.fill('impossible-example-that-does-not-exist');
  await expect(page.locator('.query [role=status]')).toContainText('No matches');
  await query.clear();
  await expect(page.locator('.example')).toBeVisible();
});

test('every indexed source file and declaration is available without scripts', async ({ browser, isMobile }) => {
  test.skip(isMobile, 'Check the complete text once per build');
  test.setTimeout(90000);
  const page = await browser.newPage({javaScriptEnabled:false, viewport:{width:320,height:700}});
  const {modules} = JSON.parse(readFileSync('src/lib/lean-index.json','utf8')) as {
    modules: { path:string; declarations:{name:string}[] }[];
  };
  await page.goto('/docs/lean/');
  await expect(page.locator('[data-path]')).toHaveCount(modules.length);
  for (const file of modules) {
    const route = '/docs/lean/' + file.path.slice(0,-5) + '/';
    const response = await page.goto(route, {waitUntil:'domcontentloaded'});
    expect(response?.status(), file.path).toBe(200);
    const code = page.locator('pre code');
    expect(await code.textContent(), file.path).toBe(readFileSync('../'+file.path,'utf8').replaceAll('\r\n','\n'));
    expect(await code.locator('.block[id]').evaluateAll(elements => elements.map(e=>e.id)),file.path)
      .toEqual(file.declarations.map(d=>d.name));
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth),file.path).toBeLessThanOrEqual(1);
  }
  await page.close();
});

test('Enter selects an exact Lean declaration before a longer name', async ({page}) => {
  const name = 'Lemurs.NES.Console.runFrame';
  await page.goto('/docs/lean/');
  const query = page.getByRole('searchbox', { name: 'Search all Lean modules and declarations' });
  for (const text of [name, 'Console.runFrame', 'console.runframe']) {
    await query.fill(text);
    await expect(page.locator('.results a').first()).toHaveText(name);
    await expect(page.locator('.results a')).toHaveCount(2);
  }
  await query.press('Enter');
  await expect(page.locator('pre .block:target')).toHaveAttribute('id', name);
  await page.goto('/docs/lean/Lemurs/NES/Console/');
  const outline = page.locator('.outline');
  if (!await outline.evaluate(node => node.hasAttribute('open'))) await outline.locator(':scope > summary').click();
  const local = page.getByLabel('Find a declaration');
  await local.fill('runFrame');
  const hits = outline.locator('ol li[data-decl]:not([hidden])');
  await expect(hits.first()).toHaveAttribute('data-decl', name);
  await local.fill('runFrameOr');
  await expect(hits.first()).toHaveAttribute('data-decl', name+'OrJam');
  await local.clear();
  await expect(hits.first()).toHaveAttribute('data-decl', 'Lemurs.NES.Console.Devices');
  await local.fill('runFrame');
  await local.press('Enter');
  await expect(page.locator('pre .block:target')).toHaveAttribute('id', name);
});
