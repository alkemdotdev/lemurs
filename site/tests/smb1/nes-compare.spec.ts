import { expect, test, type Page } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { cartridge } from '../movie-cartridge';
import { initialMovie, partner } from '../../src/scripts/nes/movie-pair';

const path = '/nes/games/smb1/replay/compare/';
const header = `version 3
emuVersion 20700
romFilename synthetic
romChecksum base64:AAAAAAAAAAAAAAAAAAAAAA==
guid 00000000-0000-4000-8000-000000000001
port0 1
port1 1
port2 0
`;
const idle = '|0|........|........||\n';
const pulse = '|0|.......A|.......A||\n';
const one = header + idle.repeat(130);
const two = header + idle.repeat(60) + pulse + idle.repeat(35) + pulse + idle.repeat(33);
const hash = (input: string | Uint8Array) => createHash('sha256').update(input).digest('hex');
const rom = cartridge();
const source = 'https://fixtures.invalid/';
const movies = [one, two].map((text, i) => ({
  id: i ? 'right' : 'left',
  title: i ? 'Second run' : 'First run',
  metric: 'synthetic',
  score: 88 + i,
  start: 10 + i,
  victory: 97 + i * 2,
  rows: 130,
  sha: hash(text),
  url: source + i + '.fm2',
}));

// Supply a small homebrew cartridge and reviewed FM2 fixtures to the production
// reader without changing the checksum policy or adding a test route to the site.
async function visit(page: Page, query = '', localOnly = false) {
  const catalog = localOnly ? [] : movies;
  await page.route(source + '*', (r) =>
    r.fulfill({
      body: r.request().url().endsWith('0.fm2') ? one : two,
      headers: { 'Access-Control-Allow-Origin': '*' },
    }),
  );
  await page.route('**/replay/compare/**', async (route) => {
    const res = await route.fetch();
    const options =
      '<option value="" disabled hidden>Local FM2</option>' +
      catalog.map((r) => '<option value="' + r.id + '">' + r.title + '</option>').join('');
    const body = (await res.text())
      .replace(
        /data-compare-movies="[^"]*"/,
        'data-compare-movies="' + JSON.stringify(catalog).replaceAll('"', '&quot;') + '"',
      )
      .replace(/data-initial="[^"]*"/, 'data-initial="left"')
      .replace(/data-image="[^"]*"/, 'data-image="' + hash(rom) + '"')
      .replace(/data-checksum="[^"]*"/, 'data-checksum="' + '0'.repeat(32) + '"')
      .replace(/(<select aria-label="Recording [AB]"[^>]*>).*?<\/select>/gs, '$1' + options + '</select>');
    await route.fulfill({ response: res, body });
  });
  await page.goto(path + query);
}

async function download(page: Page, selector: string) {
  const [file] = await Promise.all([page.waitForEvent('download'), page.locator(selector).click()]);
  return readFile(await file.path());
}

function upload(name: string, data: string) {
  return { name, mimeType: 'application/octet-stream', buffer: Buffer.from(data) };
}

test('public selection falls back to a usable recording, never an unavailable leader', () => {
  expect(initialMovie(movies, ['private', 'right'])).toBe('right');
  expect(initialMovie(movies, ['private'])).toBe('left');
  expect(initialMovie([], ['private'])).toBeUndefined();
  expect(partner(movies, movies[0])).toEqual(movies[1]);
  expect(partner([movies[0]], movies[0])).toBeUndefined();
});

test('compare two recordings on one clock and keep event alignment when sharing', async ({ page }) => {
  await visit(page);
  const rows = page.locator('[data-row]');
  await expect(rows).toHaveText(['Frame 61', 'Frame 61']);
  await expect(page.locator('[data-held]')).toHaveText(['No buttons held', 'No buttons held', 'A', 'A']);
  await expect(page.locator('[data-count]')).toContainText('2 of 130');
  await page.locator('[data-later]').click();
  await expect(rows).toHaveText(['Frame 97', 'Frame 97']);
  await page.locator('[data-earlier]').click();
  await expect(rows).toHaveText(['Frame 61', 'Frame 61']);
  await page.locator('[data-prev]').click();
  await expect(page.locator('.pad-group .held')).toHaveCount(0);
  await page.locator('[data-first]').click();
  await page.locator('[data-port]').selectOption('1');
  await expect(page.locator('[data-chart]')).toHaveAttribute('aria-label', /Controller 2/);
  await page.locator('[data-window]').selectOption('15');
  const chart = page.locator('[data-chart]');
  const w = await chart.evaluate((c) => c.clientWidth);
  await chart.click({ position: { x: 56 + ((w - 56) * 8.5) / 15, y: 70 } });
  await expect(rows).toHaveText(['Frame 62', 'Frame 62']);
  await page.getByLabel('Align by').selectOption('victory');
  await expect(rows).toHaveText(['Frame 62', 'Frame 64']);
  await page.getByRole('button', { name: 'Victory A' }).click();
  await expect(rows).toHaveText(['Frame 97', 'Frame 99']);
  await page.getByRole('button', { name: 'Copy frame link' }).click();
  const url = page.url();
  expect(new URL(url).searchParams.get('align')).toBe('victory');
  await page.reload();
  await expect(rows).toHaveText(['Frame 97', 'Frame 99']);
  await page.locator('[data-swap]').click();
  await expect(rows).toHaveText(['Frame 99', 'Frame 97']);
  await page.getByLabel('Align by').selectOption('manual');
  const shift = page.getByLabel('B offset in frames');
  await shift.fill('500');
  await shift.blur();
  await expect(page.locator('[data-error]')).toContainText('no overlapping');
  await expect(rows).toHaveText(['Frame 99', 'Frame 97']);
  await shift.fill('-3');
  await shift.blur();
  await expect(rows).toHaveText(['Frame 99', 'Frame 96']);
  await page.getByRole('slider').press('Home');
  await expect(rows).toHaveText(['Frame 4', 'Frame 1']);
  await page.getByRole('slider').press('End');
  await expect(rows).toHaveText(['Frame 130', 'Frame 127']);
  await page.getByLabel('Playback speed').selectOption('-1');
  await page.locator('[data-play]').click();
  await expect
    .poll(async () => Number(await page.getByLabel('Go to frame in A').inputValue()))
    .toBeLessThan(130);
  await page.locator('[data-play]').click();
  await expect(page.locator('[data-play]')).toHaveAttribute('aria-label', 'Play');
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(1);
});

test('local FM2s survive JSON export, import and failed replacement without any uploads', async ({ page }) => {
  await visit(page, '', true);
  await expect(page.locator('[data-score]')).toContainText('Open a local FM2');
  const network: string[] = [];
  page.on('request', (r) => {
    if (r.method() !== 'GET' || !new URL(r.url()).pathname.startsWith('/_astro/')) network.push(r.url());
  });
  const files = page.locator('.choice input[type=file]');
  await files.nth(0).setInputFiles(upload('never-share-left.fm2', one));
  await files.nth(1).setInputFiles(upload('private-right.fm2', two));
  await expect(page.locator('[data-row]')).toHaveText(['Frame 61', 'Frame 61']);
  await expect(page.locator('[data-share]')).toBeDisabled();
  await expect(page.locator('[data-score]')).toContainText('No reviewed time');
  await expect(page.locator('[data-victory]')).toBeHidden();
  expect(new URL(page.url()).search).toBe('');
  const csv = (await download(page, '[data-csv]')).toString();
  expect(csv.trim().split('\n')).toHaveLength(131);
  expect(csv.split('\n')[61]).toBe('61,61,0,0,1,1,1,1,1,1,1,1');
  expect((await download(page, '[data-download-a]')).toString()).toBe(one);
  const session = (await download(page, '[data-save]')).toString();
  expect(session).not.toMatch(/never-share|private-right|\.nes"|\.fm2"|memory|screen/);
  expect(Object.keys(JSON.parse(session)).sort()).toEqual(['a', 'b', 'schema', 'view']);
  await page.locator('[data-next]').click();
  await page.locator('[data-session]').setInputFiles(upload('local.json', session));
  await expect(page.locator('[data-row]')).toHaveText(['Frame 61', 'Frame 61']);
  await files.nth(1).setInputFiles(upload('bad.fm2', header + 'corrupt'));
  await expect(page.locator('[data-error]')).toBeVisible();
  await page.locator('[data-next]').click();
  await expect(page.locator('[data-row]')).toHaveText(['Frame 62', 'Frame 62']);
  expect(network).toEqual([]);
});

test('compare emulated video and RAM at the same boundary, then rewind', async ({ page }) => {
  await visit(page, '?a=left&b=right&frame=60&watch=0001,0000');
  await expect(page.locator('[data-row]')).toHaveText(['Frame 60', 'Frame 60']);
  await page.locator('.nes-picker input[type=file]').setInputFiles({
    name: 'private.nes',
    mimeType: 'application/octet-stream',
    buffer: Buffer.from(rom),
  });
  const table = page.getByRole('table', { name: 'Watched addresses' });
  await expect(table).toContainText('$0001');
  await expect(page.locator('[data-scan-address]')).toHaveValue('1');
  await page.getByRole('button', { name: 'Remove $0000' }).click();
  await expect(page.locator('[data-ram-count]')).toHaveText('0 of 2,048 bytes differ');
  await page.locator('[data-first-ram]').click();
  await expect(page.locator('[data-ram-result]')).toContainText('A frame 61 and B frame 61');
  await expect(page.locator('[data-row]')).toHaveText(['Frame 61', 'Frame 61']);
  await expect(table.locator('tbody tr td').nth(2)).toHaveText('$01');
  await expect(page.locator('[data-ram-count]')).toHaveText('2 of 2,048 bytes differ');
  await expect(page.locator('[data-status]')).toContainText('61,440 different pixels');
  await page.locator('[data-memory-prev]').click();
  await expect(page.locator('[data-ram-count]')).toHaveText('0 of 2,048 bytes differ');
  await page.locator('[data-first-watch]').click();
  await expect(page.locator('[data-ram-count]')).toHaveText('2 of 2,048 bytes differ');
  await page.locator('[data-memory-next]').click();
  await expect(page.locator('[data-memory-rows]')).toHaveText('A 62 · B 62');
  await expect(page.locator('[data-status]')).toContainText('0 different pixels');
  const address = page.getByLabel('Watch address', { exact: true });
  await address.fill('0800');
  await address.press('Enter');
  await expect(page.locator('[data-watch-error]')).toBeVisible();
  await address.fill('0000');
  await address.press('Enter');
  await expect(table).toContainText('$0000');
  await page.locator('[data-decimal]').check();
  await page.getByRole('button', { name: 'Remove $0000' }).click();
  await expect(table).not.toContainText('$0000');
  const session = (await download(page, '[data-save]')).toString();
  expect(session).not.toContain(Buffer.from(rom).toString('base64'));
  expect(session).not.toMatch(/private\.nes|"(ram|screen|rom|fm2)"/i);
  expect(JSON.parse(session).view.watches).toEqual([1]);
  await page.locator('[data-full-ram] summary').click();
  await page.locator('[data-diff-only]').uncheck();
  await page.locator('[data-page-next]').click();
  await expect(page.locator('[data-page]')).toContainText('17–32');
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(1);
});

test('opening a new local recording supersedes both pending session loads', async ({ page }) => {
  await visit(page);
  await expect(page.locator('[data-row]')).toHaveText(['Frame 61', 'Frame 61']);
  const session = (await download(page, '[data-save]')).toString();
  let release!: () => void;
  const pending = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route(source + '*', async (route) => {
    await pending;
    await route.abort();
  });
  const loading = page.waitForRequest(source + '*');
  await page.locator('[data-session]').setInputFiles(upload('saved.json', session));
  await loading;
  try {
    await page
      .locator('.choice input[type=file]')
      .first()
      .setInputFiles(upload('replacement.fm2', header + idle.repeat(100)));
    await expect(page.locator('[data-play]')).toBeEnabled();
    await expect(page.locator('[data-share]')).toBeDisabled();
    await expect(page.locator('[data-count]')).toContainText('2 of 100');
    await expect(page.locator('[data-victory]')).toBeHidden();
  } finally {
    release();
  }
  await page.locator('[data-next]').click();
  await expect(page.locator('[data-row]')).toHaveText(['Frame 62', 'Frame 62']);
  await expect(page.locator('.duel [data-error]')).toBeHidden();
});

test('an invalid session discards a staged local replacement before exporting', async ({ page }) => {
  await visit(page);
  await expect(page.locator('[data-row]')).toHaveText(['Frame 61', 'Frame 61']);
  const original = page.url();
  let release!: () => void;
  const pending = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route(source + '0.fm2', async (route) => {
    await pending;
    await route.abort();
  });
  try {
    const loading = page.waitForRequest(source + '0.fm2');
    await page.getByLabel('Recording B', { exact: true }).selectOption('left');
    await loading;
    await page
      .locator('.choice input[type=file]')
      .first()
      .setInputFiles(upload('private.fm2', header + idle.repeat(120)));
    await expect(page.locator('[data-notice]')).toContainText('Waiting for run B');
    await page.locator('[data-session]').setInputFiles(upload('invalid.json', '{}'));
    await expect(page.locator('[data-error]')).toContainText('Unknown NES comparison');
    expect(page.url()).toBe(original);
    await expect(page.locator('[data-share]')).toBeEnabled();
    expect((await download(page, '[data-download-a]')).toString()).toBe(one);
    expect((await download(page, '[data-download-b]')).toString()).toBe(two);
    const saved = JSON.parse((await download(page, '[data-save]')).toString());
    expect(saved.a).toEqual({ id: 'left', sha256: hash(one) });
    expect(saved.b).toEqual({ id: 'right', sha256: hash(two) });
  } finally {
    release();
  }
});
